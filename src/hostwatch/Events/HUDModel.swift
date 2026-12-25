import AppKit
import Combine
import Darwin
import Network
import SwiftUI

/// HUD background: three clearly different looks (like System Settings ▸ Appearance).
enum OverlayBackground: String, CaseIterable {
    case glass, clear, solid

    /// Earlier versions' "blur" (frosted) becomes Glass, "dark" becomes Solid.
    init?(stored: String) {
        switch stored {
        case "blur": self = .glass
        case "dark": self = .solid
        case "transparent": self = .clear              // None was removed: the most see-through left
        default: self.init(rawValue: stored)
        }
    }

    var title: String {
        switch self {
        case .glass: return "Glass"
        case .clear: return "Clear Glass"
        case .solid: return "Solid"
        }
    }

    var detail: String {
        switch self {
        case .glass: return "Liquid Glass that adapts to what's behind it."
        case .clear: return "More see-through Liquid Glass, for calm wallpapers."
        case .solid: return "A dense dark surface: the easiest to read on busy screens."
        }
    }
}

// MARK: - Model

/// What a batch of events changes. Kept apart from the model's settings so that only the views showing the
/// feed (the list, its counts, the overlay) re-render per batch, not the whole window.
@MainActor
final class LiveFeed: ObservableObject {
    @Published var history: [ActivityEvent] = []
    @Published var counts: [EventKind: Int] = [:]
    /// How many events were restored from history at launch (0 = none).
    @Published var restoredCount = 0
    /// Events that arrived live since launch: restored ones still listed are the rest of the list, at most.
    var arrived = 0
}

@MainActor
final class HUDModel: ObservableObject {
    let live = LiveFeed()
    var history: [ActivityEvent] { live.history }
    var counts: [EventKind: Int] { live.counts }
    var restoredCount: Int { live.restoredCount }
    @Published private(set) var connected = false
    /// Why the collector socket was refused (it exists but can't be trusted); nil when fine.
    @Published private(set) var socketWarning: String?
    /// The list is paused: it stops scrolling so you can read it. Detection never pauses with it (patterns, stories,
    /// threat lists, holds and protection go on), and what arrives meanwhile shows when the list resumes. Pausing
    /// detection by accident, from a button that looked like a display control, would leave the Mac unwatched.
    @Published var paused = false {
        didSet { if oldValue && !paused { flushUI() } }
    }
    @Published var searchText = ""
    /// "Show Only These" in the heavy-process strip: only events of these processes.
    @Published var onlyPids: Set<Int>?
    /// Set with `onlyPids` when a story is shown in Time Travel: its title, for the bar that clears the filter.
    @Published var onlyStory: String?
    @Published var windowTab = 0          // 0 events, 1 patterns, 2 stories, 3 domains, 4 rules
    @Published var eventSelection = Set<UUID>()
    /// Events table sort (click a column header); newest first by default.
    @Published var eventOrder: [KeyPathComparator<EventItem>] {
        didSet { SortMemory.save(eventOrder, key: "eventTableSort", columns: EventItem.sortColumns) }
    }
    private var nextSeq = 0
    /// Every event since launch, for events per second. Nil while nothing can arrive: silence isn't a quiet Mac.
    var eventsSeen: Int? { connected ? nextSeq : nil }

    /// Which patterns the overlay and event list show.
    @Published var signatureFilter: SignatureFilter {
        didSet { UserDefaults.sealed.set(signatureFilter.rawValue, forKey: "signatureFilter") }
    }
    let signatures: SignatureStore
    let stories: StoryEngine
    let domains: DomainRegistry
    /// Coding agents' sessions (Claude Code…): which one each event belongs to.
    let sessions: AgentSessions
    /// Only one agent session's events (its process tree), like `onlyPids` for heavy processes: the session and
    /// its pids (the window keeps them current while the session runs).
    @Published var onlySession: Int?
    @Published var onlySessionPids: Set<Int>?
    /// The Events list grouped by program or by coding-agent session (remembered).
    @Published var eventGrouping = EventGrouping(rawValue: UserDefaults.sealed.string(forKey: "eventGrouping") ?? "") ?? .none {
        didSet { UserDefaults.sealed.set(eventGrouping.rawValue, forKey: "eventGrouping") }
    }
    let beacons = BeaconDetector()
    weak var protection: ProtectionMonitor?
    /// Holds coding agents to their project's limits (ADR 0032).
    weak var agentLimits: AgentLimitGuard?
    /// Events ▸ details panel under the list (double-click opens it, it follows the selection).
    @Published var eventInfo = false
    /// Endpoint Security: the collector's questions, its state and what it stopped on its own.
    var onGuardAsk: (([String: Any]) -> Void)?
    var onGuardStatus: ((String, String) -> Void)?
    var onGuardBlock: (([String: Any]) -> Void)?
    /// The package guard's lines (ADR 0024): a listed package stopped, a contained script's try, an install by name.
    var onPackageLine: (([String: Any]) -> Void)?
    /// A held launch or open the collector let go because no quick answer came: (id, pid).
    var onGuardLate: ((Int, Int) -> Void)?
    /// What the collector decided while the app was away (`HoldAway`), sent when the app is back.
    var onGuardAway: (([String: Any]) -> Void)?
    /// The collector said who it is (`nil`: it said nothing, so it's from before 0.19): version, app path, Endpoint Security.
    var onCollectorHello: (([String: Any]?) -> Void)?
    /// Connected to the collector (at launch, and after each reconnect).
    var onConnected: (() -> Void)?
    private var helloTimer: Timer?
    /// Whether the collector watches launches and file opens (off: Full Disk Access missing, it retries by itself).
    var onSensor: ((SensorStatus) -> Void)?
    /// The collector is about to restart as a new version (`PlannedRestart`).
    var onPlannedRestart: (() -> Void)?
    /// Protection's settings for the collector, sent again on every connect.
    var guardConfig: [String: Any] = [:] { didSet { sendGuard() } }
    /// The package guard's mode and compact lists for the collector, sent again on every connect (about 2 MB).
    var packageConfig: [String: Any] = [:] { didSet { sendPackages() } }
    /// Threat lists: a connection to a listed domain or IP carries `knownBad` into stories and the rows.
    var intel: ThreatIntel?
    /// The collector's 5-second "top processes" samples (procs, disk read B/s, disk write B/s).
    var onTop: (([TopProcess], Double, Double) -> Void)?
    /// Every process above the collector's floor (CPU or memory), every 5 s.
    var onVitals: (([ProcessVitalSample]) -> Void)?
    /// Every event that arrives (launches feed `ProcessVitals`).
    var onEvent: ((ActivityEvent) -> Void)?
    /// The firewall asks about a new connection (key, the connection as a net event); answer with sendFirewallAnswer.
    var onFirewallAsk: ((String, ActivityEvent) -> Void)?
    /// The firewall's state in the collector ("on", "off", "failed") and why.
    var onFirewallStatus: ((String, String) -> Void)?
    /// Watch Closely: the collector's recording of one process (progress and result).
    var onWatch: ((WatchMessage) -> Void)?
    var onProcessList: (([RunningProcessInfo]) -> Void)?
    /// What the collector's firewall should do: "off", "ask" or "strict" (sent on every connect).
    var firewallMode = "off" { didSet { if firewallMode != oldValue { sendFirewall() } } }

    /// What isn't watched (Protection, ADR 0028): your lines and the apps' cards'. Its own object, so the Protection
    /// pages that edit it don't observe this model, which changes on every event.
    let notWatched = NotWatchedList()
    var exclusionText: String {
        get { notWatched.text }
        set { notWatched.text = newValue }
    }
    private var notWatchedChange: AnyCancellable?

    /// Which kinds the HUD and event list *show*. Display only: the collector, patterns,
    /// stories and recorded history always get every kind.
    @Published var visibleKinds: Set<EventKind> {
        didSet { UserDefaults.sealed.set(visibleKinds.map(\.rawValue), forKey: Keys.kinds) }
    }

    @Published var overlayClickThrough: Bool {
        didSet { UserDefaults.sealed.set(overlayClickThrough, forKey: Keys.clickThrough) }
    }

    /// HUD on/off; remembered across launches.
    @Published var overlayEnabled: Bool {
        didSet { UserDefaults.sealed.set(overlayEnabled, forKey: Keys.overlayEnabled) }
    }

    @Published var overlayBackground: OverlayBackground {
        didSet { UserDefaults.sealed.set(overlayBackground.rawValue, forKey: Keys.overlayBackground) }
    }

    /// Tint strength for the Blur and Dark backgrounds (0.1…1).
    @Published var overlayOpacity: Double {
        didSet { UserDefaults.sealed.set(overlayOpacity, forKey: Keys.overlayOpacity) }
    }

    /// HUD size, all remembered across launches.
    @Published var overlayRows: Int {
        didSet { UserDefaults.sealed.set(overlayRows, forKey: Keys.overlayRows) }
    }
    @Published var overlayWidth: CGFloat {
        didSet { UserDefaults.sealed.set(Double(overlayWidth), forKey: Keys.overlayWidth) }
    }
    @Published var overlayScale: CGFloat {
        didSet { UserDefaults.sealed.set(Double(overlayScale), forKey: Keys.overlayScale) }
    }
    /// Height of the HUD's fixed parts (title, resource line, padding), at text scale `s`.
    func overlayChrome(_ s: CGFloat) -> CGFloat { (54 + (overlayShowResources ? 15 : 0)) * s }

    /// A compact CPU / memory / network / disk line under the HUD's title.
    @Published var overlayShowResources: Bool =
        UserDefaults.sealed.object(forKey: "overlayShowResources") as? Bool ?? true {
        didSet { UserDefaults.sealed.set(overlayShowResources, forKey: "overlayShowResources") }
    }

    static let rowRange = 3...200
    static let widthRange: ClosedRange<CGFloat> = 240...2400
    static let scaleOptions: [(String, CGFloat)] = [("Small", 0.85), ("Medium", 1.0), ("Large", 1.25), ("Extra Large", 1.5)]
    let historyLimit = 5000
    private var rules: ExclusionRules { notWatched.rules }
    private var connection: NWConnection?
    private var reconnectScheduled = false
    private let queue = DispatchQueue(label: "hostwatch.network")
    private var pending = Data()

    // UI batching: detection (patterns, stories, hold, domains) sees every event at once; the list,
    // counters and HUD get them in batches at most every `uiInterval`, and not at all while nothing
    // is on screen (they catch up when shown). Each batch re-lays out the whole window and diffs the
    // list's 5,000 rows, so the interval is most of the app's idle CPU: twice a second reads as live.
    static let uiInterval: TimeInterval = 0.5
    private var uiBuffer: [ActivityEvent] = []
    private var countBuffer: [EventKind: Int] = [:]
    private var flushScheduled = false
    /// How long events wait to be handled together (the app sets 0.25 s). 0: each read at once, as tests expect.
    var batchInterval: TimeInterval = 0
    private var batchScheduled = false
    /// Set by the app: the activity window or the HUD is visible on screen.
    var uiVisible = true {
        didSet { if uiVisible && !oldValue { flushUI() } }
    }
    /// The activity window is on screen (not minimized, hidden or covered). Off, its pages hold what they last drew.
    @Published var windowShown = true
    /// The HUD's card and rows between redraws (HUDView).
    let hudMemo = HUDMemo()
    private let decoder = JSONDecoder()

    private enum Keys {
        static let kinds = "visibleKinds"
        static let clickThrough = "overlayClickThrough"
        static let overlayEnabled = "overlayEnabled"
        static let overlayBackground = "overlayBackground"
        static let overlayOpacity = "overlayOpacity"
        static let overlayRows = "overlayRows"
        static let overlayWidth = "overlayWidth"
        static let overlayScale = "overlayScale"
    }

    init(signatures: SignatureStore, stories: StoryEngine, domains: DomainRegistry,
         sessions: AgentSessions = AgentSessions(fileURL: nil)) {
        self.signatures = signatures
        self.stories = stories
        self.domains = domains
        self.sessions = sessions
        eventOrder = SortMemory.load(key: "eventTableSort", columns: EventItem.sortColumns,
                                     fallback: KeyPathComparator(\.seq, order: .reverse))
        signatureFilter = UserDefaults.sealed.string(forKey: "signatureFilter")
            .flatMap(SignatureFilter.init(stored:)) ?? .all
        let defaults = UserDefaults.sealed
        if let stored = defaults.stringArray(forKey: Keys.kinds) {
            visibleKinds = Set(stored.compactMap(EventKind.init(rawValue:)))
        } else {
            visibleKinds = Set(EventKind.allCases)
        }
        // Click-through is off by default: the HUD can be moved, resized and double-clicked.
        // Installs that only had the old default (on) are switched off once.
        if !defaults.bool(forKey: "clickThroughDefaultOff") {
            defaults.set(true, forKey: "clickThroughDefaultOff")
            defaults.removeObject(forKey: Keys.clickThrough)
        }
        overlayClickThrough = defaults.object(forKey: Keys.clickThrough) as? Bool ?? false
        overlayEnabled = defaults.object(forKey: Keys.overlayEnabled) as? Bool ?? false     // off until you turn it on: the window and the menu bar icon come first
        overlayBackground = defaults.string(forKey: Keys.overlayBackground)
            .flatMap(OverlayBackground.init(stored:)) ?? .glass
        // One-time switch to the Liquid Glass look for existing installs.
        if !defaults.bool(forKey: "designGlassAdopted") {
            defaults.set(true, forKey: "designGlassAdopted")
            overlayBackground = .glass
        }
        overlayOpacity = defaults.object(forKey: Keys.overlayOpacity) as? Double ?? 0.45
        overlayRows = defaults.object(forKey: Keys.overlayRows) as? Int ?? 24
        overlayWidth = CGFloat(defaults.object(forKey: Keys.overlayWidth) as? Double ?? 360)
        overlayScale = CGFloat(defaults.object(forKey: Keys.overlayScale) as? Double ?? 1.0)
        // A line or a card changed: the list drops what's no longer watched and the collector gets the new lines.
        // After the change (objectWillChange comes before it).
        notWatchedChange = notWatched.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in
            self?.objectWillChange.send()
            self?.applyFilters()
        }
    }

    private func passesSignatureFilter(_ e: ActivityEvent) -> Bool { passes(e, signatureFilter) }

    func passes(_ e: ActivityEvent, _ filter: SignatureFilter) -> Bool {
        if filter == .all { return true }
        // New domains, beacons, raw-IP connections and known-bad matches count as new and important on their own.
        if e.networkSignal || !e.knownBad.isEmpty { return true }
        let (status, reviewed) = statusAndReviewed(e)
        return filter.admits(status, risk: e.signatureRisk, reviewed: reviewed)
    }

    private var statusMemo: [UUID: (status: SignatureStatus, reviewed: Bool)] = [:]
    private var statusMemoRevision = -1

    /// A pattern lookup hashes a long key: the list and its counts ask for every event's status after each
    /// batch, so the answers are kept until a pattern changes.
    func statusAndReviewed(_ e: ActivityEvent) -> (status: SignatureStatus, reviewed: Bool) {
        if statusMemoRevision != signatures.revision {
            statusMemo.removeAll(keepingCapacity: true)
            statusMemoRevision = signatures.revision
        }
        if let known = statusMemo[e.id] { return known }
        let value = (signatures.status(for: e), signatures.reviewedByYou(e.signatureKey))
        if statusMemo.count > 20_000 { statusMemo.removeAll(keepingCapacity: true) }
        statusMemo[e.id] = value
        return value
    }

    /// How many of these events each Show choice would list (with the other filters as they are).
    /// One pass: the pattern lookups are per event, not per event and choice (the window's filter bar asks
    /// for these after every batch, and the lookups hash long pattern keys).
    func showCounts(_ events: [ActivityEvent], applyExclusions: Bool = false) -> [SignatureFilter: Int] {
        let choices = SignatureFilter.allCases.filter { $0 != .all }
        var out = Dictionary(uniqueKeysWithValues: choices.map { ($0, 0) })
        for e in filtered(events, applyExclusions: applyExclusions, show: .all) {
            if e.networkSignal || !e.knownBad.isEmpty {
                for f in choices { out[f]! += 1 }
                continue
            }
            let (status, reviewed) = statusAndReviewed(e)
            for f in choices where f.admits(status, risk: e.signatureRisk, reviewed: reviewed) { out[f]! += 1 }
        }
        return out
    }

    var overlayEvents: [ActivityEvent] { overlayItems(rows: overlayRows).map(\.event) }

    /// The overlay's rows, repeats folded (HUDFold): enough recent events are read to fill `rows` folded rows.
    func overlayItems(rows: Int, flag: (ActivityEvent) -> Bool = { _ in false }) -> [HUDFold.Item] {
        var recent: [ActivityEvent] = []
        for e in history where visibleKinds.contains(e.kind) && passesSignatureFilter(e) {
            recent.append(e)
            if recent.count == rows * 12 { break }
        }
        return HUDFold.fold(recent, limit: rows) { e in
            let marked = flag(e) || e.isFirst || !e.newDomain.isEmpty || !e.beacon.isEmpty || e.rawIP
                || !e.knownBad.isEmpty || e.protection != .none
            return marked ? nil : "\(e.kind.rawValue)|\(e.proc)|\(statusAndReviewed(e).status.rawValue)"
        }
    }

    var searchResults: [ActivityEvent] { filtered(history) }

    /// The Show filter, kind toggles, exclusions and search, applied to any list (live or history).
    func filtered(_ events: [ActivityEvent], applyExclusions: Bool = false, show: SignatureFilter? = nil) -> [ActivityEvent] {
        let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        let only = onlyPids
        let sessionPids = onlySessionPids
        let filter = show ?? signatureFilter
        let visible = events.filter { e in
            visibleKinds.contains(e.kind) && passes(e, filter) && !(applyExclusions && rules.hides(e))
                && (only?.contains(e.pid) ?? true) && (sessionPids?.contains(e.pid) ?? true)
        }
        guard !q.isEmpty else { return visible }
        return visible.filter { $0.matches(q) }
    }

    // MARK: Exclusions

    /// Not watched stops recording and judging: it waits for Touch ID when you turned it on (ADR 0047).
    func addExclusion(_ pattern: String, confirmed: Bool = false) {
        guard !rules.lines.contains(pattern) else { return }
        if PresenceGate.live.waits("stop watching \(pattern)", confirmed: confirmed,
                                   then: { [weak self] in self?.addExclusion(pattern, confirmed: true) }) { return }
        var text = exclusionText
        if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
        exclusionText = text + pattern + "\n"
    }

    func toggle(_ kind: EventKind) {
        if visibleKinds.contains(kind) { visibleKinds.remove(kind) } else { visibleKinds.insert(kind) }
    }

    func clear() {
        uiBuffer.removeAll()
        countBuffer.removeAll()
        live.history.removeAll()
        live.counts = [:]
    }

    private func applyFilters() {
        live.history.removeAll { rules.hides($0) }
        sendConfig()
    }

    // MARK: Networking

    #if DEMO
    /// Demo mode: shown as live, with no collector behind it.
    func demoConnect() { connected = true }
    #endif

    func connect() {
        reconnectScheduled = false
        pending.removeAll()
        // Only connect to a socket that can only have been made by the root collector.
        switch CollectorSocket.check() {
        case .ok:
            socketWarning = nil
        case .missing:
            socketWarning = nil
            dropConnection()
            return
        case .unsafe(let why):
            if socketWarning != why { print("refusing collector socket: \(why)") }
            socketWarning = why
            dropConnection()
            return
        }
        let conn = NWConnection(to: CollectorSocket.endpoint, using: .tcp)
        connection = conn

        conn.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self, conn === self.connection else { return }
                switch state {
                case .ready:
                    self.connected = true
                    self.sendConfig()
                    self.receiveNext(conn)
                    self.onConnected?()
                    // A collector from 0.19 on says hello at once: none within a few seconds is an older one.
                    self.helloTimer?.invalidate()
                    self.helloTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
                        MainActor.assumeIsolated { if self?.connected == true { self?.onCollectorHello?(nil) } }
                    }
                case .waiting, .failed, .cancelled:
                    self.dropConnection()
                default:
                    break
                }
            }
        }
        conn.start(queue: queue)
    }

    private func dropConnection() {
        connected = false
        connection?.cancel()
        connection = nil
        guard !reconnectScheduled else { return }
        reconnectScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.connect()
        }
    }

    private func send(_ object: [String: Any], completion: (@MainActor @Sendable () -> Void)? = nil) {   // called back on main
        guard let connection, connected,
              var data = try? JSONSerialization.data(withJSONObject: object)
        else { completion?(); return }
        data.append(0x0A)
        connection.send(content: data, completion: .contentProcessed { _ in
            DispatchQueue.main.async { completion?() }
        })
    }

    /// The agent filters per client too, so exclusions also cut collector traffic.
    private func sendConfig() {
        send(["exclude": rules.lines, "kinds": EventKind.allCases.map(\.rawValue), "top": true])
        sendFirewall()
        sendGuard()
        sendPackages()
        sendBlocks()
    }

    func sendFirewall(flush: Bool = false) {
        send(["firewall": ["mode": firewallMode, "flush": flush]])
    }

    /// The answer to a firewall question, remembered by the collector for `ttl` seconds.
    /// Starts or stops a watch; false when the collector isn't connected.
    func sendWatch(_ watch: [String: Any]) -> Bool {
        guard connected else { return false }
        send(["watch": watch])
        return true
    }

    /// Asks for every running process (Events ▸ Running Now); false when the collector isn't connected.
    func requestProcesses() -> Bool {
        guard connected else { return false }
        send(["processes": true])
        return true
    }

    /// What you blocked on the network map: addresses (both ways) and ports (incoming). Sent again on every connect.
    var blocks: (addresses: [String], ports: [Int]) = ([], []) { didSet { sendBlocks() } }
    func sendBlocks() { send(["block": ["addresses": blocks.addresses, "ports": blocks.ports]]) }

    func sendPackages() {
        guard !packageConfig.isEmpty else { return }
        send(["packages": packageConfig])
    }

    func sendGuard() {
        guard !guardConfig.isEmpty else { return }
        send(["guard": guardConfig])
    }

    /// The answer to a held launch or file access; the collector may reuse it for `ttl` seconds.
    func sendGuardAnswer(id: Int, allow: Bool, ttl: TimeInterval) {
        send(["guard_answer": ["id": id, "allow": allow, "ttl": ttl]])
    }

    /// You quit Hostwatch: the collector ends the holds with this connection instead of keeping them (ADR 0029).
    /// `completion` runs once the line is sent, or at once without a connection.
    func sendGuardBye(completion: @escaping @MainActor @Sendable () -> Void) {
        send(["guard_bye": true], completion: completion)
    }

    /// You're being asked about a held launch or open: the collector keeps holding it until your answer.
    func sendGuardWait(id: Int) {
        send(["guard_wait": ["id": id]])
    }

    /// You're answering the questions before it: it goes on now, paused the old way (ADR 0049).
    func sendGuardDefer(id: Int) { send(["guard_defer": ["id": id]]) }

    /// Asks the root collector to hold a program while you're asked (invisible to your shell where macOS allows).
    func sendHold(pid: Int) { send(["hold": ["pid": pid]]) }
    func sendRelease(pid: Int, stop: Bool) { send(["release": ["pid": pid, "stop": stop]]) }

    /// `ttl` 0 is a Once answer: the collector releases the waiting connections and remembers nothing (an older
    /// collector that doesn't know `once` keeps it for a second).
    func sendFirewallAnswer(key: String, pass: Bool, ttl: TimeInterval) {
        send(["fw_answer": ttl > 0 ? ["key": key, "pass": pass, "ttl": ttl] as [String: Any]
                                   : ["key": key, "pass": pass, "ttl": 1, "once": true]])
    }

    /// Full Disk Access was just granted: the collector tries its source now instead of at the next minute.
    func askSensorRetry() { send(["cmd": "sensor_retry"]) }

    /// Asks the collector to exit; it only obeys a client that knows its token.
    /// Returns false when there is no connection to send it on.
    @discardableResult
    func sendShutdown(token: String, completion: (@MainActor @Sendable () -> Void)? = nil) -> Bool {
        guard connected else { completion?(); return false }
        send(["cmd": "shutdown", "token": token], completion: completion)
        return true
    }

    private func receiveNext(_ conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            Task { @MainActor in
                guard let self, conn === self.connection else { return }
                if let data, !data.isEmpty {
                    self.receive(data)
                }
                if error != nil || isComplete {
                    self.dropConnection()
                } else {
                    self.receiveNext(conn)
                }
            }
        }
    }

    /// What every collector line starts with. The kind is read there once: a search through the whole line for each
    /// kind of message cost a scan per kind per event.
    nonisolated private static let kindPrefix = Data(#"{"kind":""#.utf8)
    /// The watch report is encoded by JSONEncoder, which may put another key first.
    private static let watchMarker = Data(#""kind":"watch""#.utf8)
    /// Answered while something waits (a connection, a launch, a held program, a list asked for): never batched.
    nonisolated static let urgentKinds: Set<String> = ["fw_ask", "hold_result", "proc_list"]
    /// The network map's report: listeners, neighbours, routes and incoming tries.
    var onNetMap: ((NetMapMessage) -> Void)?
    /// The collector held a program (or couldn't): "task" (invisible), "signal" (SIGSTOP) or "none".
    var onHoldResult: ((Int, String) -> Void)?
    private struct TopMessage: Decodable {
        var procs: [TopProcess]
        var disk_read: Double?
        var disk_write: Double?
        var vitals: [ProcessVitalSample]?
    }

    /// Collector output (JSON lines, possibly partial) into the model. Events wait for the next batch, at most
    /// `batchInterval`, so the stores they touch publish a few times a second, not once per read. A question that
    /// waits for an answer takes the batch with it at once, in order.
    func receive(_ data: Data) {
        let from = pending.endIndex
        pending.append(data)
        if batchInterval <= 0 || Self.hasUrgentLine(pending, after: from) { consumeLines(); return }
        guard !batchScheduled else { return }
        batchScheduled = true
        // A run-loop timer in the common modes: it also fires while a list scrolls or a menu is open.
        let drain = Timer(timeInterval: batchInterval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.drainBatch() }
        }
        RunLoop.main.add(drain, forMode: .common)
    }

    /// The events waiting for their batch, handled now.
    func drainBatch() {
        batchScheduled = false
        consumeLines()
    }

    /// The kind a collector line names first, nil when it starts some other way.
    nonisolated static func kind(of line: Data) -> Substring? {
        guard line.starts(with: kindPrefix) else { return nil }
        let rest = line.dropFirst(kindPrefix.count)
        guard let end = rest.prefix(32).firstIndex(of: 0x22) else { return nil }
        return Substring(decoding: rest[..<end], as: UTF8.self)
    }

    /// Whether a line the new bytes add to waits for an answer. A line cut in two is looked at from its start, which
    /// came with the bytes before.
    nonisolated static func hasUrgentLine(_ buffer: Data, after from: Data.Index) -> Bool {
        var start = lastNewline(in: buffer, before: from).map { buffer.index(after: $0) } ?? buffer.startIndex
        while start < buffer.endIndex {
            if let k = kind(of: buffer[start...].prefix(48)), k.hasPrefix("guard_") || urgentKinds.contains(String(k)) { return true }
            guard let nl = newline(in: buffer, from: start) else { return false }
            start = buffer.index(after: nl)
        }
        return false
    }

    /// The next newline at or after `start`. memchr: `firstIndex` steps through a slice byte by byte, and over the
    /// collector's stream that was half the cost of receiving it.
    nonisolated static func newline(in data: Data, from start: Data.Index) -> Data.Index? {
        guard start < data.endIndex else { return nil }
        return data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return nil }
            let offset = start - data.startIndex
            return memchr(base + offset, 0x0A, raw.count - offset).map { data.startIndex + (UnsafeRawPointer($0) - base) }
        }
    }

    /// The last newline before `end`.
    nonisolated static func lastNewline(in data: Data, before end: Data.Index) -> Data.Index? {
        guard end > data.startIndex else { return nil }
        return data.withUnsafeBytes { raw in
            var i = min(end - data.startIndex, raw.count) - 1
            while i >= 0 { if raw[i] == 0x0A { return data.startIndex + i }; i -= 1 }
            return nil
        }
    }

    private func consumeLines() {
        var fresh: [ActivityEvent] = []
        var start = pending.startIndex
        // The buffer is read by moving forward and trimmed once: cutting each line off its front copied the rest.
        while let newline = Self.newline(in: pending, from: start) {
            let line = pending[start..<newline]
            start = pending.index(after: newline)
            switch Self.kind(of: line).map(String.init) {
            case "top":
                if let top = try? decoder.decode(TopMessage.self, from: Data(line)) {
                    onTop?(top.procs, top.disk_read ?? 0, top.disk_write ?? 0)
                    if let vitals = top.vitals { onVitals?(vitals) }
                }
            // Firewall questions are answered even while paused: a connection is waiting.
            case "fw_ask":
                if let obj = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any], let key = obj["key"] as? String,
                   let netLine = String(decoding: line, as: UTF8.self).replacingOccurrences(of: #""kind":"fw_ask""#, with: #""kind":"net""#)
                       .data(using: .utf8),
                   let event = try? decoder.decode(ActivityEvent.self, from: netLine) {
                    onFirewallAsk?(key, event)
                }
            // Protection's questions are answered even while paused: a launch or file access is waiting.
            case let k? where k.hasPrefix("guard_"):
                if let obj = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] {
                    switch k {
                    case "guard_ask": onGuardAsk?(obj)
                    case "guard_status": onGuardStatus?(obj["state"] as? String ?? "", obj["detail"] as? String ?? "")
                    case "guard_block": onGuardBlock?(obj)
                    case "guard_package", "guard_contain", "guard_install": onPackageLine?(obj)
                    case "guard_hello": helloTimer?.invalidate(); onCollectorHello?(obj)
                    case "guard_away": onGuardAway?(obj)
                    case "guard_late": onGuardLate?((obj["id"] as? NSNumber)?.intValue ?? 0, (obj["pid"] as? NSNumber)?.intValue ?? 0)
                    default: break
                    }
                }
            case "restarting":
                onPlannedRestart?()
            case SensorStatus.kind:
                if let obj = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
                   let status = SensorStatus.parse(obj) { onSensor?(status) }
            case "hold_result":
                if let obj = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any], let pid = obj["pid"] as? Int {
                    onHoldResult?(pid, obj["method"] as? String ?? "none")
                }
            case "netmap":
                if let m = try? decoder.decode(NetMapMessage.self, from: Data(line)) { onNetMap?(m) }
            // Asked for, so answered even while paused.
            case "proc_list":
                if let m = try? decoder.decode(ProcessListMessage.self, from: Data(line)) { onProcessList?(m.list) }
            case "fw_status":
                if let obj = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] {
                    onFirewallStatus?(obj["state"] as? String ?? "", obj["detail"] as? String ?? "")
                }
            // A watch is reported even while paused: you asked for it.
            case let k where k == "watch" || (k == nil && line.range(of: Self.watchMarker) != nil):
                if let m = try? WatchMessage.decoder.decode(WatchMessage.self, from: Data(line)) { onWatch?(m) }
            default:
                if let event = ingest(line) { fresh.append(event) }
            }
        }
        pending.removeSubrange(..<start)
        publish(fresh)
    }

    /// One event through detection: patterns, sessions, domains, threat lists, stories, protection. Nil when it isn't
    /// watched or doesn't parse.
    private func ingest(_ line: Data.SubSequence) -> ActivityEvent? {
        guard var event = ActivityEvent.parse(Data(line)),
              !rules.excludes(event)
        else { return nil }
        // An app's connections you don't watch, unless a threat list knows where it went.
        if rules.mutesConnection(event), intel?.check(event) == nil { return nil }
        event.isFirst = signatures.observe(event)
        nextSeq += 1
        event.seq = nextSeq
        event.session = sessions.observe(event) ?? 0
        if event.kind == .net {
            if let domain = domains.observe(event) { event.newDomain = domain }
            if let beacon = beacons.observe(event) { event.beacon = beacon }
            event.rawIP = NetSignals.isRawIP(event)
            if let hit = intel?.check(event) { event.knownBad = hit.summary; event.listedOnly = !hit.confident(for: event.proc) }
        } else if event.kind == .exec {
            intel?.checkLaunch(event)       // untrusted programs: SHA-256 against the file lists
        }
        let safeByYou = signatures.markedSafeByYou(event)
        stories.ingest(event, decidedSafe: safeByYou,
                                     session: event.session > 0 ? sessions.session(event.session)?.name : nil,
                     routine: signatures.isRoutine(event))
        let status = signatures.status(for: event)
        // A limit on the project's agents comes before every other rule: it is the narrowest thing you said.
        if event.session == 0 || agentLimits?.enforce(&event) != true { protection?.consider(&event, status: status) }
        if event.session > 0 {
            // After protection and the threat lists: what they said is part of what needs a look.
            if safeByYou { event.quiet = .safe }
            event.chain = sessions.chain(event)
            sessions.look(event)
        }
        onEvent?(event)
        countBuffer[event.kind, default: 0] += 1
        return event
    }

    /// A batch's events to the list, counters and HUD, at most every `uiInterval` and only while they can be seen.
    private func publish(_ fresh: [ActivityEvent]) {
        guard !fresh.isEmpty else { return }
        uiBuffer.append(contentsOf: fresh)
        // While hidden, keep only what the list could show anyway.
        if uiBuffer.count > historyLimit { uiBuffer.removeFirst(uiBuffer.count - historyLimit) }
        guard uiVisible, !paused, !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.uiInterval) { [weak self] in
            MainActor.assumeIsolated { self?.flushUI() }
        }
    }

    /// After a restart: the newest recorded events (up to the list's limit) fill the list, so it isn't
    /// empty. Display only: detection handled them in the previous session. They sort below live events.
    func restoreRecent(from directory: URL, completion: (() -> Void)? = nil) {
        let limit = historyLimit, rules = self.rules
        Task {
            let restored = await Task.detached(priority: .utility) { () -> [ActivityEvent] in
                let archive = HistoryArchive(directory: directory)
                let segments = archive.segments()
                guard let last = segments.map(\.end).max() else { return [] }
                // Newest first; ~600 bytes per event keeps the read small even for busy history.
                let events = archive.events(segments, from: .distantPast, to: last.addingTimeInterval(1),
                                            maxBytes: Int64(limit) * 600).events
                return Array(events.filter { !rules.hides($0) }.prefix(limit))
            }.value
            guard !restored.isEmpty else { completion?(); return }
            var older = restored
            for i in older.indices { older[i].seq = -(i + 1) }        // below every live event
            var updated = history
            updated.append(contentsOf: older.prefix(max(0, limit - updated.count)))
            live.history = updated
            live.restoredCount = min(restored.count, limit)
            completion?()
        }
    }

    /// Hands buffered events to the list, counters and HUD in one update.
    func flushUI() {
        flushScheduled = false
        guard !paused else { return }           // held for when the list resumes
        guard !uiBuffer.isEmpty || !countBuffer.isEmpty else { return }
        if !uiBuffer.isEmpty {
            var updated = history
            updated.insert(contentsOf: uiBuffer.reversed(), at: 0)
            if updated.count > historyLimit { updated.removeLast(updated.count - historyLimit) }
            live.arrived += uiBuffer.count
            live.history = updated
            uiBuffer.removeAll(keepingCapacity: true)
        }
        if !countBuffer.isEmpty {
            var c = counts
            for (kind, n) in countBuffer { c[kind, default: 0] += n }
            live.counts = c
            countBuffer.removeAll()
        }
    }
}
