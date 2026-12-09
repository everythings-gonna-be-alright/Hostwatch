import Foundation
import UserNotifications

/// The problems worth interrupting you for: protection silently stopped. Compromised packages notify too
/// (`packageAlert`), each on its own, without the red dot.
enum CriticalProblem: String, CaseIterable, Sendable {
    case collectorDown = "hostwatch.collector-down"
    case filterStopped = "hostwatch.filter-stopped"
    /// The collector runs but can't watch launches and file opens (Full Disk Access missing): only connections arrive.
    case sensorBlind = "hostwatch.sensor-blind"
}

/// When the collector being unreachable counts: at once once it has been connected (a stop you didn't ask for is
/// worth knowing about even if launchd starts it again seconds later: the alert goes when it is back), and after a
/// while at launch, when the service may still be coming up. Pure, so it is testable without a clock.
struct OutageClock: Equatable {
    enum Change: Equatable { case none, alert, recovered }

    static let grace: TimeInterval = 0
    static let launchGrace: TimeInterval = 30
    /// The collector said it restarts as a new version: it is back in about a second. Not back by then, it is an
    /// outage from when it went away. Every rebuild and update used to say "Hostwatch isn't watching".
    static let restartGrace: TimeInterval = 20

    /// Until when a drop is the restart the collector announced. Kept until the drop is over, not past it: a stop
    /// right after the new version connected is news at once.
    private(set) var restartUntil: Date?

    private(set) var downSince: Date?
    private(set) var alerted = false
    private(set) var connectedOnce = false

    init(launch: Date) { downSince = launch }

    /// `down`: expected to run and not connected.
    mutating func update(down: Bool, now: Date) -> Change {
        guard down else {
            connectedOnce = true
            if downSince != nil { restartUntil = nil }          // the announced restart is over
            downSince = nil
            defer { alerted = false }
            return alerted ? .recovered : .none
        }
        let since = downSince ?? now
        downSince = since
        if let until = restartUntil, now < until { return .none }
        guard !alerted, now.timeIntervalSince(since) >= (connectedOnce ? Self.grace : Self.launchGrace) else { return .none }
        alerted = true
        return .alert
    }

    /// The collector's word that it is about to restart as a new version.
    mutating func expectRestart(now: Date, for seconds: TimeInterval = restartGrace) {
        restartUntil = now.addingTimeInterval(seconds)
    }
}

/// Posts the critical notifications and keeps the red dot. One notification per problem, a second outage replaces
/// the first. A recovery clears the dot but leaves the notification: launchd may start a stopped collector again
/// within seconds, and a notice gone before you read it says nothing.
@MainActor
final class CriticalAlerts: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published var enabled: Bool {
        didSet {
            defaults.set(enabled, forKey: "criticalNotifications")
            if enabled { requestPermission() } else { CriticalProblem.allCases.forEach(remove) }
        }
    }
    /// The problems going on now, notified or not (the switch is about notifications): the menu bar's red dot.
    @Published private(set) var active: Set<CriticalProblem> = []
    /// When each of them started: the window's banner says it.
    private(set) var since: [CriticalProblem: Date] = [:]
    /// Why launches and file opens aren't watched, while `sensorBlind` is active.
    @Published private(set) var sensorWhy: SensorStatus.Why?
    /// Notified once per outage: a reconnect repeats the collector's state, not the news.
    private var notifiedBlind: SensorStatus.Why?
    /// What a click on a notification opens.
    var onOpen: (CriticalProblem) -> Void = { _ in }
    /// A click on a package notification: Protection ▸ Packages.
    var onOpenPackages: () -> Void = {}
    nonisolated static let packagePrefix = "hostwatch.package."
    /// A click on a list's failed update: Stories, where its story is.
    var onOpenStories: () -> Void = {}
    nonisolated static let listPrefix = "hostwatch.list."
    /// A click on a new story's notification: that story.
    var onOpenStory: (UUID) -> Void = { _ in }
    nonisolated static let storyPrefix = "hostwatch.story."
    /// New stories notify too, with their own switch (Settings ▸ Detection).
    @Published var storiesEnabled: Bool {
        didSet {
            defaults.set(storiesEnabled, forKey: "storyNotifications")
            if storiesEnabled { requestPermission() }
        }
    }
    /// Delivery, replaceable in tests.
    var post: (CriticalProblem, String, String) -> Void
    var remove: (CriticalProblem) -> Void

    private let defaults: UserDefaults
    private var clock = OutageClock(launch: Date())
    private var timer: Timer?

    /// Notification Center needs an app bundle: the bare debug binary (command-line modes) and the test runner
    /// have none, and it traps there.
    private static var center: UNUserNotificationCenter? {
        Bundle.main.bundleURL.pathExtension == "app" ? UNUserNotificationCenter.current() : nil
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: "criticalNotifications") as? Bool ?? true
        storiesEnabled = defaults.object(forKey: "storyNotifications") as? Bool ?? true
        post = { problem, title, body in
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            // The plain sound and level: critical and time-sensitive need entitlements, and a new entitlement
            // changes the signature the data key is bound to (see the vault notes).
            content.sound = .default
            Self.center?.add(UNNotificationRequest(identifier: problem.rawValue, content: content, trigger: nil))
        }
        remove = { problem in
            Self.center?.removeDeliveredNotifications(withIdentifiers: [problem.rawValue])
            Self.center?.removePendingNotificationRequests(withIdentifiers: [problem.rawValue])
        }
        super.init()
    }

    /// Starts watching the collector: `expected` says whether it should run, `connected` whether it does.
    /// The 5 s timer covers launch; `connectionChanged()` reacts to a drop at once.
    func start(expected: @escaping @MainActor () -> Bool, connected: @escaping @MainActor () -> Bool) {
        Self.center?.delegate = self
        if enabled || storiesEnabled { requestPermission() }
        isDown = { expected() && !connected() }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.connectionChanged() }
        }
    }

    /// The collector connected or went away: checked now, not at the next tick.
    func connectionChanged() { check(down: isDown(), now: Date()) }
    private var isDown: @MainActor () -> Bool = { false }

    /// The collector said it restarts as a new version (an update or a rebuild), or this copy takes it over: its drop
    /// isn't news unless it lasts.
    func plannedRestart(for seconds: TimeInterval = OutageClock.restartGrace, now: Date = Date()) {
        clock.expectRestart(now: now, for: seconds)
    }

    func check(down: Bool, now: Date) {
        switch clock.update(down: down, now: now) {
        case .alert:
            let at = clock.connectedOnce ? clock.downSince ?? now : now
            notify(.collectorDown, "Hostwatch isn't watching",
                   "The collector stopped at \(at.formatted(date: .omitted, time: .standard)). Nothing is recorded or "
                   + "protected while it is down. Click to check it.", at: at)
        case .recovered: withdraw(.collectorDown)
        case .none: break
        }
    }

    /// A compromised package (PackageGuard): one notification each, so a second doesn't replace the first, and no red
    /// dot (nothing about protection is wrong). Its own switch is on the Packages page, so `enabled` isn't asked.
    func packageAlert(id: String, title: String, body: String) {
        requestPermission()
        postAny(Self.packagePrefix + id, title, body)
    }

    /// Delivery for any identifier, replaceable in tests.
    var postAny: (String, String, String) -> Void = { id, title, body in
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        CriticalAlerts.center?.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// A new story: one notification each, no red dot. Silent, since the story already plays its own sound.
    func storyAlert(_ story: Story) {
        guard storiesEnabled, let text = StoryAlert.text(story) else { return }
        requestPermission()
        postSilent(Self.storyPrefix + story.id.uuidString, text.title, text.body)
    }

    /// Delivery without a sound, replaceable in tests.
    var postSilent: (String, String, String) -> Void = { id, title, body in
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        CriticalAlerts.center?.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// A list that couldn't be updated (`ListFailure`): one notification per list, no red dot (detection goes on with
    /// the last copy). Follows the switch for problem notifications.
    func listAlert(id: String, title: String, body: String) {
        guard enabled else { return }
        requestPermission()
        postAny(Self.listPrefix + id, title, body)
    }

    /// Hostwatch was ended without you quitting it (ADR 0029), said when it is back: it couldn't say so while gone.
    /// No red dot, since nothing is wrong any more.
    func appEnded(title: String, body: String) {
        guard enabled else { return }
        postAny("hostwatch.app-ended", title, body)
    }

    /// The network filter stopped by itself while it was stopping or asking about connections.
    func filterStopped(why: String) {
        notify(.filterStopped, "The network filter stopped",
               "Connections pass without being checked. " + (why.isEmpty ? "Click to see what happened." : why))
    }

    func filterRunning() { withdraw(.filterStopped) }

    /// The collector's word on launches and file opens (`SensorStatus`).
    func sensor(_ status: SensorStatus) {
        guard !status.watching, let why = status.why else {
            notifiedBlind = nil
            sensorWhy = nil
            withdraw(.sensorBlind)
            return
        }
        sensorWhy = why
        if notifiedBlind == why { since[.sensorBlind] = since[.sensorBlind] ?? Date(); active.insert(.sensorBlind); return }
        notifiedBlind = why
        notify(.sensorBlind, "Hostwatch can't see launches or file opens", Self.sensorDetail(why) + " Click to fix it.")
    }

    /// The collector went away: its word on the sensor no longer holds (the outage alert takes over).
    func sensorUnknown() {
        sensorWhy = nil
        withdraw(.sensorBlind)
    }

    nonisolated static func sensorDetail(_ why: SensorStatus.Why) -> String {
        switch why {
        case .fullDiskAccess:
            "macOS refuses it without Full Disk Access, so only connections are recorded. It tries again every minute."
        case .sourceEnded:
            "Its event source stopped right after it started, so only connections are recorded. It tries again every minute."
        }
    }

    private func notify(_ problem: CriticalProblem, _ title: String, _ body: String, at: Date? = nil) {
        if since[problem] == nil { since[problem] = at ?? Date() }
        active.insert(problem)
        guard enabled else { return }
        post(problem, title, body)
    }

    private func withdraw(_ problem: CriticalProblem) {
        since[problem] = nil
        active.remove(problem)
    }

    private func requestPermission() {
        Self.center?.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // MARK: UNUserNotificationCenterDelegate

    /// Shown even while Hostwatch is in front: the window may be on another Space, or showing another tab.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions { [.banner, .sound, .list] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier
        if id.hasPrefix(Self.packagePrefix) { await MainActor.run { onOpenPackages() }; return }
        if id.hasPrefix(Self.listPrefix) { await MainActor.run { onOpenStories() }; return }
        if id.hasPrefix(Self.storyPrefix) {
            guard let story = UUID(uuidString: String(id.dropFirst(Self.storyPrefix.count))) else { return }
            await MainActor.run { onOpenStory(story) }
            return
        }
        guard let problem = CriticalProblem(rawValue: id) else { return }
        await MainActor.run { onOpen(problem) }
    }
}
