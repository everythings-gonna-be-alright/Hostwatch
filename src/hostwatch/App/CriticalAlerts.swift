import AppKit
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
    /// Which notifications you get (Settings ▸ Notifications). Only about notifications: stories, the red dot and the
    /// window's banner don't depend on them.
    @Published var choices: NotificationChoices {
        didSet {
            guard choices != oldValue else { return }
            choices.save(defaults)
            if choices.allowed, !choices.on.isEmpty { requestPermission() }
            if oldValue.sends(.protection), !choices.sends(.protection) { CriticalProblem.allCases.forEach(remove) }
        }
    }
    /// macOS itself refuses Hostwatch's notifications (System Settings ▸ Notifications): the switches do nothing then.
    @Published private(set) var refusedByMacOS = false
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
    /// A click on an agent's notification: its session.
    var onOpenAgent: (Int) -> Void = { _ in }
    nonisolated static let agentPrefix = "hostwatch.agent."
    /// A click on "an agent finished": what it changed.
    var onOpenAgentRun: (Int) -> Void = { _ in }
    nonisolated static let agentRunPrefix = "hostwatch.agent-run."
    /// A click on a list's failed update: Stories, where its story is.
    var onOpenStories: () -> Void = {}
    nonisolated static let listPrefix = "hostwatch.list."
    /// A click on a new story's notification: that story.
    var onOpenStory: (UUID) -> Void = { _ in }
    nonisolated static let storyPrefix = "hostwatch.story."
    /// A click on a newly opened port: the network map, which lists what listens.
    var onOpenNetwork: () -> Void = {}
    nonisolated static let portPrefix = "hostwatch.port."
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
        choices = NotificationChoices(defaults)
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
        if choices.allowed, !choices.on.isEmpty { requestPermission() }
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
    /// dot (nothing about protection is wrong).
    func packageAlert(id: String, title: String, body: String) {
        guard choices.sends(.packages) else { return }
        requestPermission()
        postAny(Self.packagePrefix + id, title, body)
    }

    /// An agent was paused or a command of its stopped by a project's limits: one per session, the latest replaces it.
    func agentAlert(id: String, title: String, body: String) {
        requestPermission()
        postAny(Self.agentPrefix + id, title, body)
    }

    /// An agent finished what you asked: one per session, the latest replaces it.
    func agentFinished(session: Int, title: String, body: String) {
        requestPermission()
        postAny(Self.agentRunPrefix + "\(session)", title, body)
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
        guard choices.sends(.stories), let text = StoryAlert.text(story) else { return }
        requestPermission()
        postSilent(Self.storyPrefix + story.id.uuidString, text.title, text.body)
    }

    /// A story from the network map (a scan of this Mac, an upload), said in its own words. Silent like any story.
    func networkAlert(_ notice: NetworkNotice.Notice, story: UUID) {
        guard choices.sends(notice.kind) else { return }
        requestPermission()
        postSilent(Self.storyPrefix + story.uuidString, notice.title, notice.body)
    }

    /// Programs that started listening to your network: one notification each, with a sound since no story plays one.
    func portsOpened(_ listeners: [NetListener]) {
        guard choices.sends(.ports) else { return }
        for (id, notice) in NetworkNotice.opened(listeners) {
            requestPermission()
            postAny(Self.portPrefix + id, notice.title, notice.body)
        }
    }

    /// Delivery without a sound, replaceable in tests.
    var postSilent: (String, String, String) -> Void = { id, title, body in
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        CriticalAlerts.center?.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// A list that couldn't be updated (`ListFailure`): one notification per list, no red dot (detection goes on with
    /// the last copy).
    func listAlert(id: String, title: String, body: String) {
        guard choices.sends(.lists) else { return }
        requestPermission()
        postAny(Self.listPrefix + id, title, body)
    }

    /// Hostwatch was ended without you quitting it (ADR 0029), said when it is back: it couldn't say so while gone.
    /// No red dot, since nothing is wrong any more.
    func appEnded(title: String, body: String) {
        guard choices.sends(.protection) else { return }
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
        guard choices.sends(.protection) else { return }
        post(problem, title, body)
    }

    private func withdraw(_ problem: CriticalProblem) {
        since[problem] = nil
        active.remove(problem)
    }

    private func requestPermission() {
        Self.center?.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Asked each time Settings shows: you may have changed it in System Settings.
    func checkPermission() {
        Self.center?.getNotificationSettings { settings in
            let refused = settings.authorizationStatus == .denied
            DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in self?.refusedByMacOS = refused } }
        }
    }

    static func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: UNUserNotificationCenterDelegate

    /// Shown even while Hostwatch is in front: the window may be on another Space, or showing another tab.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions { [.banner, .sound, .list] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier
        if id.hasPrefix(Self.packagePrefix) { await MainActor.run { onOpenPackages() }; return }
        if id.hasPrefix(Self.portPrefix) { await MainActor.run { onOpenNetwork() }; return }
        if id.hasPrefix(Self.agentPrefix) {
            if let session = Int(id.dropFirst(Self.agentPrefix.count)) { await MainActor.run { onOpenAgent(session) } }
            return
        }
        if id.hasPrefix(Self.agentRunPrefix) {
            if let session = Int(id.dropFirst(Self.agentRunPrefix.count)) { await MainActor.run { onOpenAgentRun(session) } }
            return
        }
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
