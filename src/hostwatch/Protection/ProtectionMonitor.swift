import Foundation

/// On an event: whether protection would stop it (Watch) or did (Endpoint Security). Questions are counted on the
/// Protection page, not marked in Events: a busy machine has many, and the list must keep exceptions visible.
enum ProtectionMark: UInt8, Sendable { case none, wouldBlock, blocked }

/// Whether the collector can enforce: its Endpoint Security client, as macOS answered it.
enum EnforcerState: Equatable, Sendable {
    case unknown, available, notEntitled, notPermitted, unsupported, failed(String)

    init(state: String, detail: String) {
        switch state {
        case "available": self = .available
        case "not_entitled": self = .notEntitled
        case "not_permitted": self = .notPermitted
        case "unsupported": self = .unsupported
        case "unknown", "": self = .unknown
        default: self = .failed(detail.isEmpty ? state : detail)
        }
    }

    var canEnforce: Bool { self == .available }

    /// For the Protection page, in plain words.
    var text: String {
        switch self {
        case .unknown: "Ask and Strict act right after a program starts or opens a protected file, a few milliseconds "
            + "late: blocked ones are stopped, questions pause the program until you answer. Only your own programs. "
            + "Endpoint Security, once Apple approves it, will stop them before they run."
        case .available: "Endpoint Security is on: Ask and Strict stop things for real."
        case .notEntitled: "Endpoint Security approval is pending, so Ask and Strict act right after a program starts "
            + "or opens a protected file, a few milliseconds late. Only your own programs."
        case .notPermitted: "Endpoint Security needs Full Disk Access for the collector."
        case .unsupported: "This Mac's collector can't use Endpoint Security."
        case .failed(let why): "Endpoint Security didn't start: \(why)"
        }
    }
}

/// What protection would stop or ask about, folded by pattern: the rehearsal's findings.
struct ProtectionFinding: Codable, Identifiable, Equatable, Sendable {
    /// How long a finding stays when it doesn't happen again: a question a week, something that would be stopped a
    /// month (it matters more). Only the list entry goes: the pattern and your decisions stay, and it comes back if
    /// it happens again.
    static func keeps(_ verdict: ProtectionVerdict) -> TimeInterval { verdict == .block ? 30 * 86_400 : 7 * 86_400 }

    func isStale(now: Date) -> Bool { now.timeIntervalSince(lastSeen) > Self.keeps(verdict) }

    var id: String                                  // area|pattern key
    var area: ProtectionArea
    var patternKey: String
    var name: String
    var program: String
    var pattern: String
    var verdict: ProtectionVerdict
    var reason: String
    var group: String?
    var count: Int
    var firstSeen: Date
    var lastSeen: Date
    var enforced = false                            // stopped for real, not just in rehearsal
    /// Decided by one of your rules about this program (optional: findings saved before have none).
    var byYou: Bool? = nil
}

/// A question from the collector's Endpoint Security client: a launch or file access it holds for an answer.
struct ProtectionAsk: Identifiable, Sendable {
    var id: Int
    var event: ActivityEvent
    var area: ProtectionArea
    var reason: String
    var group: String?
    var deadline: Date
    /// Paused by Hostwatch itself (no Endpoint Security): the answer stops or resumes the process.
    var reactive = false
    /// The AI is looking at it: no question yet, a notice instead.
    var checking = false
    /// What the AI said, shown in the question when it didn't settle it.
    var aiNote: String? = nil
    /// The AI's verdict, for the question's conclusion card, and why it couldn't allow it alone.
    var aiVerdict: LocalVerdict? = nil
    var aiLimit: String? = nil
    /// What Hostwatch checked itself and showed the AI: the card's "Why".
    var aiWhy: LiveAICheck.AIWhy? = nil
    /// A link, copy, move or swap held by Endpoint Security: the other path, whether this file is its destination,
    /// and whether the file gets a name outside its protected place (HoldFileOps).
    var op: HoldOp = .open
    var other = ""
    var into = false
    var escapes = false
    /// You allowed its pattern once already this session: Allow Once reads Allow for This Session.
    var again = false
    /// Held again while this question waited: the same answer settles them (`ProtectionMonitor.join`).
    var repeats = 0
    /// The other files those holds were about: the card names them.
    var alsoFiles: [String] = []
    /// When it was first held: a clock that waits for you still ends `ReactiveEnforcer.longestPause` after it (+Pace).
    var asked = Date()
    /// Hostwatch asked the collector to let it go and pause it instead, as you were answering (+Pace).
    var deferring = false
    /// The place whose "Your projects' own tools" would have let it through, worked out when it was asked (ADR 0050).
    var projectsHere: String? = nil
}

@MainActor
final class ProtectionMonitor: ObservableObject {
    @Published var launchMode: ProtectionMode { didSet { defaults.set(launchMode.rawValue, forKey: Keys.launch); changed() } }
    /// What Ask does with each kind of new launch (ADR 0043). Every kind asks until you change it.
    @Published var launchKinds: LaunchKindChoices {
        didSet { defaults.set(try? JSONEncoder().encode(launchKinds), forKey: Keys.kinds); changed() }
    }
    /// Folders you made yours, or not, by hand: before their age and your commits (ADR 0043).
    @Published var launchFolders: LaunchFolders {
        didSet { defaults.set(try? JSONEncoder().encode(launchFolders), forKey: Keys.folders); changed() }
    }
    @Published var fileMode: ProtectionMode { didSet { defaults.set(fileMode.rawValue, forKey: Keys.file); changed() } }
    @Published var groups: [String: ProtectedGroupSetting] {
        didSet { defaults.set(try? JSONEncoder().encode(groups), forKey: Keys.groups); changed() }
    }
    /// Only the places you added are protected: the built-in cards (SSH keys, credentials, browsers…) count as off,
    /// their own switches kept for when you go back.
    @Published var onlyYourPlaces: Bool { didSet { defaults.set(onlyYourPlaces, forKey: Keys.onlyYours); changed() } }
    /// The built-in cards as they act now.
    var activeGroups: [String: ProtectedGroupSetting] {
        guard onlyYourPlaces else { return groups }
        return Dictionary(uniqueKeysWithValues: ProtectedGroup.all.map { g in
            var s = groups[g.id] ?? ProtectedGroupSetting()
            s.on = false
            return (g.id, s)
        })
    }
    /// Folders and files you protect yourself (Protection ▸ Protected Files and Folders).
    @Published var customPlaces: [CustomPlace] {
        didSet { defaults.set(try? JSONEncoder().encode(customPlaces), forKey: Keys.custom); changed() }
    }
    /// One card per app: its own places, before General's (Protection ▸ Protected Files and Folders ▸ Apps).
    @Published var appFiles: [AppFileRules] {
        didSet { defaults.set(try? JSONEncoder().encode(appFiles), forKey: Keys.appFiles); changed() }
    }
    /// Rules saved by the short-lived separate list: read once, moved into places and destinations, then empty.
    @Published var accessRules: [AccessRule] {
        didSet { defaults.set(try? JSONEncoder().encode(accessRules), forKey: Keys.rules); changed() }
    }
    /// Network destinations you decided (the firewall reads them through the app).
    @Published var destinations: [Destination] {
        didSet { defaults.set(try? JSONEncoder().encode(destinations), forKey: Keys.destinations); changed() }
    }
    /// The kill switch: nothing is stopped (or rehearsed) until then.
    @Published var pausedUntil: Date? { didSet { changed() } }
    /// What isn't watched, edited on the Overview and in Global rules (ADR 0028). Set by the app.
    var notWatched: NotWatchedList?
    @Published private(set) var enforcer: EnforcerState = .unknown
    /// Findings and counts changed (at most once a second: they change with events).
    @Published private(set) var revision = 0
    @Published var prompts: [ProtectionAsk] = []       // changed only here and in this engine's extensions (+Pace)
    /// Holds that repeat a waiting question, by its id: settled with it.
    var repeats: [Int: [ProtectionAsk]] = [:]
    /// A binary's code hash: identical copies of a program share a card (`cardProgram`). Tests give their own.
    var codeHash: (String) -> String? = { SigningCache.shared.identity($0)?.cdhash }

    private(set) var findings: [String: ProtectionFinding] = [:]
    /// When rehearsal started: "Watching for 3 days".
    private(set) var since: Date
    private(set) var today: [ProtectionArea: [ProtectionVerdict: Int]] = [:]
    /// Hour by hour, the last eight days: what was stopped (or would be) and asked about, for the Overview's charts.
    struct HourCount: Codable, Equatable, Sendable {
        var hour: Int                                   // hours since 1970
        var area: ProtectionArea
        var block = 0
        var ask = 0
    }
    private(set) var hourly: [HourCount] = []
    private let hourlyURL: URL
    private var todayKey = ""
    private var nextLocalAsk = 0

    /// The collector's configuration changed: send it.
    var onConfigChange: (() -> Void)?
    /// The programs the collector may settle itself, from your launch patterns (set by the app delegate).
    var launchPrograms: (@MainActor () -> HoldPrograms)?
    /// Answers a held launch or file access: (id, allow, seconds the collector may reuse the answer).
    var answer: ((Int, Bool, TimeInterval) -> Void)?
    /// Tells the collector a held launch or open is now your question (it waits for you, not for a quick answer).
    var waiting: ((Int) -> Void)?
    /// What the collector's recent questions were answered with, for one it had to let go before the answer came.
    private var collectorVerdicts: [Int: (verdict: ProtectionVerdict, path: String)] = [:]
    /// Your answer that should stick: the pattern marked Safe (Always Allow) or Dangerous (Block).
    var markPattern: ((ActivityEvent, SignatureStatus) -> Void)?
    var onPromptsChange: (() -> Void)?

    /// Acts on programs until Endpoint Security can: stops what's blocked, pauses what's asked about.
    let engine = ReactiveEnforcer()
    private let defaults: UserDefaults
    private let fileURL: URL
    private var dirty = false
    /// When old findings were last forgotten: at launch, then at most once an hour as findings come in.
    private var lastSweep = Date.distantPast
    private var publishScheduled = false
    static let findingLimit = 300

    private enum Keys {
        static let launch = "protectionLaunchMode", file = "protectionFileMode", groups = "protectionGroups"
        static let since = "protectionSince", custom = "protectionCustomPlaces", rules = "protectionAccessRules"
        static let destinations = "protectionDestinations", appFiles = "protectionAppFiles", onlyYours = "protectionOnlyYourPlaces"
        static let kinds = "protectionLaunchKinds", folders = "protectionLaunchFolders"
    }

    init(defaults: UserDefaults = .sealed,
         fileURL: URL = AppPaths.support.appendingPathComponent("protection-findings.json")) {
        self.defaults = defaults
        self.fileURL = fileURL
        hourlyURL = fileURL.deletingLastPathComponent().appendingPathComponent(
            fileURL.deletingPathExtension().lastPathComponent + "-hourly.json")
        // Watch by default: it stops nothing, and it is how you learn what Ask would do before turning it on.
        launchMode = defaults.string(forKey: Keys.launch).flatMap(ProtectionMode.init) ?? .watch
        fileMode = defaults.string(forKey: Keys.file).flatMap(ProtectionMode.init) ?? .watch
        launchKinds = defaults.data(forKey: Keys.kinds).flatMap { try? JSONDecoder().decode(LaunchKindChoices.self, from: $0) }
            ?? LaunchKindChoices()
        launchFolders = defaults.data(forKey: Keys.folders).flatMap { try? JSONDecoder().decode(LaunchFolders.self, from: $0) }
            ?? LaunchFolders()
        groups = defaults.data(forKey: Keys.groups).flatMap { try? JSONDecoder().decode([String: ProtectedGroupSetting].self, from: $0) } ?? [:]
        onlyYourPlaces = defaults.bool(forKey: Keys.onlyYours)
        customPlaces = defaults.data(forKey: Keys.custom).flatMap { try? JSONDecoder().decode([CustomPlace].self, from: $0) } ?? []
        accessRules = defaults.data(forKey: Keys.rules).flatMap { try? JSONDecoder().decode([AccessRule].self, from: $0) } ?? []
        destinations = defaults.data(forKey: Keys.destinations).flatMap { try? JSONDecoder().decode([Destination].self, from: $0) } ?? []
        appFiles = defaults.data(forKey: Keys.appFiles).flatMap { try? JSONDecoder().decode([AppFileRules].self, from: $0) } ?? []
        let started = defaults.object(forKey: Keys.since) as? Date ?? Date()
        since = started
        defaults.set(started, forKey: Keys.since)
        if let data = Vault.shared.read(fileURL), let saved = try? Self.decoder.decode([ProtectionFinding].self, from: data) {
            let now = Date()
            findings = Dictionary(saved.filter { !$0.isStale(now: now) }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            lastSweep = now
        }
        if let data = Vault.shared.read(hourlyURL), let saved = try? JSONDecoder().decode([HourCount].self, from: data) {
            hourly = saved
        }
        if accessRules.contains(where: { $0.kind == .files }) { moveFileRulesIntoPlaces() }
        if accessRules.contains(where: { $0.kind == .network }) { moveNetworkRulesIntoDestinations() }
        if groups.values.contains(where: { !$0.exceptions.isEmpty }) || customPlaces.contains(where: { !$0.exceptions.isEmpty }) {
            moveExceptionsIntoApps()
        }
    }

    /// Program chips on the places, from before cards existed, become places on the apps' cards (ADR 0021).
    func moveExceptionsIntoApps() {
        appFiles = AppFileRulesList.migrated(groups: groups, custom: customPlaces, into: appFiles)
        groups = groups.mapValues { var s = $0; s.exceptions = PlaceExceptions(); return s }
        customPlaces = customPlaces.map { var c = $0; c.exceptions = PlaceExceptions(); return c }
    }

    func mode(_ area: ProtectionArea) -> ProtectionMode { area == .launches ? launchMode : fileMode }

    func setMode(_ mode: ProtectionMode, for area: ProtectionArea) {
        if area == .launches { launchMode = mode } else { fileMode = mode }
    }

    var paused: Bool { (pausedUntil ?? .distantPast) > Date() }

    func pause(minutes: Double) { pausedUntil = Date().addingTimeInterval(minutes * 60) }
    func resume() { pausedUntil = nil }

    /// Hostwatch is quitting: every program it paused goes on (never left frozen).
    func releaseAll() {
        let hadReactive = prompts.contains(where: \.reactive)
        releaseRepeats()
        engine.releaseAll()
        prompts.removeAll(where: \.reactive)
        if hadReactive { onPromptsChange?() }
    }

    /// The program an event is about: what was launched, or what opened the file.
    static func subject(_ e: ActivityEvent) -> String { e.kind == .exec ? e.target : e.proc }

    /// Protection as a whole. The firewall is passed in: it counts too (Network on Ask is protecting).
    func state(network: FirewallMode) -> ProtectionState {
        ProtectionState(paused: paused, modes: ProtectionArea.allCases.map(mode), network: network)
    }

    func enforcerStatus(_ state: String, _ detail: String) {
        let new = EnforcerState(state: state, detail: detail)
        if new != enforcer { enforcer = new }
    }

    // MARK: The live feed (Watch)

    /// One live event: in Watch, marks what would be stopped and counts the rest. In Ask and Strict (without
    /// Endpoint Security) the reactive engine acts: a blocked program is stopped, a question pauses it.
    /// Asks the AI about a paused program (LiveAICheck): nil when no fast model is ready. Set by the app.
    var aiCheck: (@Sendable (ActivityEvent) async -> LiveAICheck.Outcome?)?   // run in a task group, off the main actor
    /// A launch question was answered (by you, the AI or the time limit): allowed or stopped. Set by the app, so the
    /// firewall's question about the same program comes after, or goes.
    var onLaunchAnswered: ((ActivityEvent, Bool) -> Void)?
    /// Why a coding agent's limits refuse this, nil when they don't. Set by the app.
    var agentLimit: ((ActivityEvent) -> String?)?
    /// A program the AI let go on, for the notice. Set by the app.
    var onAIAllowed: ((ProtectionAsk, String) -> Void)?
    /// Patterns the AI let go on this session: they pass again without another check, until you decide them.
    private(set) var aiAllowed: Set<String> = []
    /// Your Allow Once answers this session, and the patterns you then allowed for the session.
    private(set) var yours = SessionAllow()
    /// When you last answered a question: while you're answering, the others' clocks wait (+Pace, ADR 0049).
    var lastAnswer: Date?
    /// The programs you allowed into each folder this session, and the folders you then let your developer tools
    /// into until you quit (+Pace).
    var folderAllows: [String: Set<String>] = [:]
    var toolFolders: Set<String> = []
    /// What your projects' own tools are read from (ADR 0050): the disk, or a test's seams.
    var projectFacts: ProjectTools.Facts? = ProjectTools.Facts()
    /// Which programs count as your developer tools, worked out once each (+Pace).
    var developerTools: [String: Bool] = [:]
    /// Asks the collector to let a held question go now and report it late, to be paused the old way (+Pace).
    var deferHold: ((Int) -> Void)?

    /// Goes on without a question: let go this session by the AI, or by you.
    func goesOn(_ key: String) -> Bool { aiAllowed.contains(key) || yours.allows(key) }

    func consider(_ e: inout ActivityEvent, status: SignatureStatus) {
        guard !paused, let (area, decision) = decide(e, status: status) else { return }
        let mode = self.mode(area)
        // With Endpoint Security enforcing, what reaches the feed was allowed: the collector reports what it stopped.
        // macOS's own programs it lets through without asking (HoldConfig.systemProgram) are still judged here, so a
        // pattern you marked on one is stopped right after it starts, as before.
        if mode.enforces && enforcer.canEnforce && !HoldConfig.systemProgram(Self.subject(e)) { return }
        guard let verdict = ProtectionPolicy.effective(decision.verdict, mode: mode), verdict != .allow else { return }
        guard mode.enforces else {
            record(area: area, event: e, decision: decision, verdict: verdict, enforced: false)
            if verdict == .block { e.protection = .wouldBlock; e.protectionReason = decision.reason }
            return
        }
        let path = Self.subject(e)
        switch verdict {
        case .block:
            let stopped = engine.stop(pid: e.pid, path: path)
            record(area: area, event: e, decision: decision, verdict: .block, enforced: stopped)
            e.protection = stopped ? .blocked : .wouldBlock
            e.protectionReason = stopped ? decision.reason : decision.reason + " (couldn't be stopped: not yours, or protected)"
        case .ask:
            // Let go earlier this session, by the AI or by you: it isn't paused or checked again.
            if goesOn(e.signatureKey) || toolsGoOn(area, e) { return }
            guard engine.pause(pid: e.pid, path: path) else {
                record(area: area, event: e, decision: decision, verdict: .ask, enforced: false)
                return
            }
            nextLocalAsk += 1                              // negative ids: never the collector's
            let checking = aiCheck != nil && LiveAICheck.enabled(defaults)
            var ask = ProtectionAsk(id: -nextLocalAsk, event: e, area: area, reason: decision.reason, group: decision.group,
                                    deadline: Date().addingTimeInterval(ReactiveEnforcer.pauseTimeout), reactive: true,
                                    checking: checking, again: yours.offered(e.signatureKey))
            ask.projectsHere = projectsOffer(ask)            // before joining: a secret never rides on a tool's answer
            if let leader = question(repeatedBy: ask) { join(ask, to: leader); onPromptsChange?(); return }
            prompts.append(ask)
            onPromptsChange?()
            if checking { checkWithAI(-nextLocalAsk) }
        case .allow:
            break
        }
    }

    /// The policy's decision for an event, before the mode: nil for connections (the firewall's) and unprotected files.
    func decide(_ e: ActivityEvent, status: SignatureStatus, escapes: Bool = false) -> (ProtectionArea, ProtectionDecision)? {
        if Self.isOwnClaudeCall(e, own: Int(getpid())) { return nil }
        switch e.kind {
        case .exec:
            guard launchMode != .off else { return nil }
            let kinds = launchMode == .strict ? nil : launchKinds    // Strict: only what's allowed runs
            let folders = launchFolders
            return (.launches, ProtectionPolicy.decideLaunch(target: e.target, status: status, risk: e.signatureRisk,
                                                             riskReason: e.signatureReason, knownBad: e.knownBad) {
                guard let kinds else { return nil }
                let k = Self.launchKind(e, folders: folders)
                return (k, kinds[k])
            })
        case .file:
            guard fileMode != .off else { return nil }
            let writes = e.signaturePattern.split(separator: " ").first?.contains("w") == true || e.extra.contains("w")
            return ProtectionPolicy.decideFileAccess(path: e.target, actor: cardProgram(e.proc), pattern: e.signaturePattern, status: status,
                                                     risk: e.signatureRisk, writes: writes, settings: activeGroups,
                                                     places: customPlaces, apps: appFiles, escapes: escapes,
                                                     projects: projectFacts).map { (.files, $0) }
        case .net:
            return nil
        }
    }

    nonisolated static func launchKind(_ e: ActivityEvent, folders: LaunchFolders, signing: SigningCache = .shared) -> LaunchKind {
        var facts = LaunchKinds.Facts(identity: signing.identity(e.target), parentIsApple: signing.identity(e.parent)?.apple == true)
        facts.cwd = e.cwd
        facts.yours = { ScriptFolders.shared.yours($0, folders: folders) }
        return LaunchKinds.kind(target: e.target, args: e.args, parent: e.parent, facts: facts)
    }

    /// Hostwatch's own call to Claude (the AI check, Ask AI, suggestions): Claude Code started by Hostwatch itself.
    /// It runs without a question, which paused Hostwatch's own AI behind a countdown. Both must hold: Claude Code
    /// started by you or by any other program is checked as before, and so is anything else Hostwatch starts.
    nonisolated static func isOwnClaudeCall(_ e: ActivityEvent, own pid: Int) -> Bool {
        e.ppid == pid && (isClaudeInstall(e.proc) || isClaudeInstall(e.target))
    }

    /// Claude Code where its installers put it, not any program named "claude" (CodingAgent's looser test, fine for
    /// a label, is too loose to let something run unasked).
    nonisolated static func isClaudeInstall(_ path: String) -> Bool {
        if path.contains("/.local/share/claude/versions/") || path.contains("/node_modules/@anthropic-ai/claude-code/") {
            return true
        }
        return (path as NSString).lastPathComponent == "claude" && (path.hasPrefix("/opt/homebrew/") || path.hasPrefix("/usr/local/"))
    }

    func record(area: ProtectionArea, event e: ActivityEvent, decision: ProtectionDecision,
                        verdict: ProtectionVerdict, enforced: Bool) {
        let now = Date()
        let day = now.formatted(.iso8601.year().month().day())
        if day != todayKey { todayKey = day; today = [:] }
        today[area, default: [:]][verdict, default: 0] += 1
        let hour = Int(now.timeIntervalSince1970 / 3600)
        if let i = hourly.lastIndex(where: { $0.hour == hour && $0.area == area }) {
            if verdict == .block { hourly[i].block += 1 } else { hourly[i].ask += 1 }
        } else {
            hourly.append(HourCount(hour: hour, area: area, block: verdict == .block ? 1 : 0, ask: verdict == .block ? 0 : 1))
            hourly.removeAll { $0.hour < hour - ProtectionTimeline.keepHours }
        }
        let id = "\(area.rawValue)|\(e.signatureKey)"
        if var f = findings[id] {
            f.count += 1
            f.lastSeen = now
            f.verdict = verdict
            f.reason = decision.reason
            f.enforced = f.enforced || enforced
            f.byYou = decision.byYou                   // as it was decided this time: a rule you removed puts it back
            findings[id] = f
        } else {
            findings[id] = ProtectionFinding(id: id, area: area, patternKey: e.signatureKey, name: e.name,
                                             program: e.kind == .exec ? e.target : e.proc, pattern: e.signaturePattern,
                                             verdict: verdict, reason: decision.reason, group: decision.group, count: 1,
                                             firstSeen: now, lastSeen: now, enforced: enforced, byYou: decision.byYou)
            if findings.count > Self.findingLimit, let oldest = findings.values.min(by: { $0.lastSeen < $1.lastSeen }) {
                findings[oldest.id] = nil
            }
        }
        if now.timeIntervalSince(lastSweep) > 3600 {
            lastSweep = now
            findings = findings.filter { !$0.value.isStale(now: now) }
        }
        dirty = true
        publishSoon()
    }

    /// You decided these patterns (anywhere): their findings have done their job.
    func decided(patternKeys: [String]) {
        let keys = Set(patternKeys)
        let before = findings.count
        findings = findings.filter { !keys.contains($0.value.patternKey) }
        if findings.count != before { dirty = true; publishNow() }
    }

    /// File rules from the short-lived separate list become what they meant: a program's Allow or Block a place on its
    /// app's card, Block for every program a protected folder whose others are blocked. Allow for every program only
    /// overrode pattern statuses: dropped.
    func moveFileRulesIntoPlaces(home: String = NSHomeDirectory()) {
        for rule in accessRules where rule.kind == .files && rule.on {
            let path = rule.target
            guard let program = rule.program else {
                guard rule.action == .block else { continue }
                if let i = customPlaces.firstIndex(where: { $0.path == path }) { customPlaces[i].others = .block }
                else { customPlaces.append(CustomPlace(path: path, isFolder: true, others: .block)) }
                continue
            }
            // One program's rule is that app's own: its card names the folder, General needn't protect it.
            var apps = appFiles
            AppFileRulesList.add(program, place: path, isFolder: true, rule.action == .allow ? .allow : .block, to: &apps)
            appFiles = apps
        }
        accessRules.removeAll { $0.kind == .files }
    }

    /// Network rules from the separate list become destinations: a rule for any program the destination's choice,
    /// a rule for one program its exception.
    func moveNetworkRulesIntoDestinations() {
        for d in Destinations.from(accessRules) {
            if let i = destinations.firstIndex(where: { $0.target == d.target }) {
                destinations[i].exceptions.allowed += d.exceptions.allowed.filter { !destinations[i].exceptions.allowed.contains($0) }
                destinations[i].exceptions.blocked += d.exceptions.blocked.filter { !destinations[i].exceptions.blocked.contains($0) }
                if d.others != .firewall { destinations[i].others = d.others }
            } else {
                destinations.append(d)
            }
        }
        accessRules.removeAll { $0.kind == .network }
    }

    /// Your decision for a connection from your destinations, for the firewall: nil when you left it to the firewall.
    func networkDecision(host: String, ip: String, program: String) -> FirewallDecision? {
        Destinations.decide(destinations, host: host, ip: ip, program: program)
    }

    func forget(_ ids: [String]) {
        for id in ids { findings[id] = nil }
        dirty = true
        publishNow()
    }

    /// Found ▸ Forget: the entries that match leave the list. Decisions and patterns are untouched.
    func forget(where match: (ProtectionFinding) -> Bool) {
        forget(findings.values.filter(match).map(\.id))
    }

    func count(_ area: ProtectionArea, _ verdict: ProtectionVerdict) -> Int { today[area]?[verdict] ?? 0 }

    /// Adds folders and files to protect (already protected paths are skipped).
    func addPlaces(_ urls: [URL]) {
        var places = customPlaces
        for url in urls {
            let path = url.standardizedFileURL.resolvingSymlinksInPath().path
            guard !places.contains(where: { $0.path == path }) else { continue }
            places.append(CustomPlace(path: path, isFolder: url.hasDirectoryPath))
        }
        customPlaces = places
    }

    func removePlace(_ id: String) {
        let group = "custom:\(id)"
        customPlaces.removeAll { $0.id == id }
        findings = findings.filter { $0.value.group != group }
        dirty = true
        publishSoon()
    }

    // MARK: Apps' cards

    /// Changes one app's card, made when it has none. Saved and sent to the collector only when something changed.
    func editAppFiles(_ app: String, _ change: (inout AppFileRules) -> Void) {
        var apps = appFiles
        if let i = apps.firstIndex(where: { $0.app == app }) { change(&apps[i]) }
        else { var r = AppFileRules(app: app); change(&r); apps.append(r) }
        if apps != appFiles { appFiles = apps }
    }

    func addAppFiles(_ app: String) {
        guard !appFiles.contains(where: { $0.app == app }) else { return }
        appFiles.append(AppFileRules(app: app))
    }

    func removeAppFiles(_ app: String) { appFiles.removeAll { $0.app == app } }

    /// A card's or your place's name, for the question panel and the findings.
    func placeTitle(group: String) -> String? {
        ProtectedGroup.group(id: group)?.title ?? customPlaces.first { $0.groupID == group }?.name
    }

    /// Per protected-files card: what was (or would be) stopped there, in the findings kept.
    func findings(group: String) -> [ProtectionFinding] { findings.values.filter { $0.group == group } }

    /// Whether you decided a pattern yourself (set by the app: the pattern store knows).
    var decidedByYou: (String) -> Bool = { _ in false }

    /// What Found lists: what nobody decided yet. Left out is what your rule about the program decided, and what you
    /// decided on its pattern (an Always answer marks it): it's in the Decision Log, and the charts still count it.
    var toReview: [ProtectionFinding] {
        findings.values.filter { $0.byYou != true && !decidedByYou($0.patternKey) }
    }

    /// Your own change (Forget, Allow, Block): on screen at once. Batching is for what events change, many a second;
    /// a click waiting for the next batch looked like a button that didn't work.
    private func publishNow() {
        revision += 1
        publishSoon()
    }

    private func publishSoon() {
        guard !publishScheduled else { return }
        publishScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.publishScheduled = false
                UIPresence.shared.whenSeen(self) { [weak self] in self?.revision += 1 }   // findings' counts: views only
                self.save()
            }
        }
    }

    func save(sync: Bool = false) {
        guard dirty else { return }
        dirty = false
        let findings = Array(findings.values), hourly = hourly, fileURL = fileURL, hourlyURL = hourlyURL
        DiskWriter.write(sync: sync) {
            let encoder = JSONEncoder()                  // made here: JSONEncoder isn't for sharing across threads
            encoder.dateEncodingStrategy = .secondsSince1970
            if let data = try? encoder.encode(findings) { try? Vault.shared.write(data, to: fileURL) }
            if let hours = try? JSONEncoder().encode(hourly) { try? Vault.shared.write(hours, to: hourlyURL) }
        }
    }


    private func changed() {
        if paused || !launchMode.enforces || !fileMode.enforces {
            // A question about an area that no longer enforces (or everything paused) lets its program go.
            let stale = prompts.filter { $0.reactive && (paused || !mode($0.area).enforces) }
            for ask in stale { engine.release(pid: ask.event.pid, path: Self.subject(ask.event), stop: false) }
            releaseRepeats { id in stale.contains { $0.id == id } }
            if !stale.isEmpty { prompts.removeAll { p in stale.contains { $0.id == p.id } }; onPromptsChange?() }
        }
        onConfigChange?()
        revision += 1
    }

    // MARK: The collector (Endpoint Security)

    /// What the collector needs to decide on its own: modes, and each protected card's places, expected programs and
    /// choice for everyone else. Launches it can't settle quickly come back as questions.
    func collectorConfig(home: String = NSHomeDirectory()) -> [String: Any] {
        let cards = FileHoldCards.cards(groups: activeGroups, custom: customPlaces, apps: appFiles, home: home)
        let programs = !paused && launchMode.enforces ? (launchPrograms?() ?? HoldPrograms()) : HoldPrograms()
        return ["launches": paused ? "off" : launchMode.rawValue, "files": paused ? "off" : fileMode.rawValue,
                "groups": cards, "hostwatch": Bundle.main.executablePath ?? "", "programs": programs.config]
    }

    /// A launch or file access the collector holds: answered at once by the policy, or asked about in a panel.
    func handleAsk(_ ask: ProtectionAsk, status: SignatureStatus) {
        // An agent's limit (ADR 0032): this time only, as anything else may open the same file.
        if agentLimit?(ask.event) != nil { answer?(ask.id, false, 0); return }
        guard let (area, decision) = decide(ask.event, status: status, escapes: ask.escapes),
              let verdict = ProtectionPolicy.effective(decision.verdict, mode: mode(area)), !paused
        else { answer?(ask.id, true, 60); return }
        noteVerdict(ask.id, verdict, Self.subject(ask.event))
        switch verdict {
        case .allow:
            answer?(ask.id, true, 300)
        case .block:
            answer?(ask.id, false, 60)
            record(area: area, event: ask.event, decision: decision, verdict: .block, enforced: true)
        case .ask:
            // Let go earlier this session, by the AI or by you: not held or checked again.
            if goesOn(ask.event.signatureKey) || toolsGoOn(ask) { answer?(ask.id, true, 0); return }
            // Your test run started it: it went on at the time-out anyway, so it goes on now, watched (ADR 0042).
            if ask.area == .launches, TestRun.isRunner(ask.event.parent) {
                answer?(ask.id, true, 0)
                record(area: area, event: ask.event, decision: .init(verdict: .ask, reason: TestRun.reason, group: decision.group),
                       verdict: .ask, enforced: false)
                return
            }
            waiting?(ask.id)
            var held = ask
            held.projectsHere = projectsOffer(ask)
            if let leader = question(repeatedBy: held) { join(held, to: leader); onPromptsChange?(); return }
            held.again = yours.offered(ask.event.signatureKey)
            held.reason = decision.reason
            held.group = decision.group
            // A second name outside a protected place is yours to decide: the AI sees a macOS tool and calls it safe.
            held.checking = aiCheck != nil && LiveAICheck.enabled(defaults) && !ask.escapes
            prompts.append(held)
            onPromptsChange?()
            if held.checking { checkWithAI(ask.id) }
        }
    }

    func noteVerdict(_ id: Int, _ v: ProtectionVerdict, _ path: String) {
        collectorVerdicts[id] = (v, path)
        if collectorVerdicts.count > 200, let oldest = collectorVerdicts.keys.min() { collectorVerdicts[oldest] = nil }
    }

    /// The collector let a held launch or open go because no quick answer came (the app was busy). It's running now,
    /// so the old way takes over: a question pauses it, a block stops it.
    func collectorLate(id: Int, pid: Int) {
        if repeatLate(id: id, pid: pid) { return }
        if let i = prompts.firstIndex(where: { $0.id == id && !$0.reactive }) {
            let path = Self.subject(prompts[i].event)
            if engine.pause(pid: pid, path: path) {
                prompts[i].reactive = true
                prompts[i].deadline = Date().addingTimeInterval(ReactiveEnforcer.pauseTimeout)
            } else {
                let ask = prompts.remove(at: i)
                wentOn(ask)
                settleRepeats(of: ask.id, allow: true)                      // it went on: so do its repeats
            }
            onPromptsChange?()
        } else if let v = collectorVerdicts[id], v.verdict == .block {
            _ = engine.stop(pid: pid, path: v.path)
        }
    }

    /// The AI looks at a paused program, within LiveAICheck.timeLimit. Safe lets it go on this time; anything else,
    /// or no answer, turns it into your question with the AI's view in it.
    private func checkWithAI(_ id: Int) {
        guard let ask = prompts.first(where: { $0.id == id }), let check = aiCheck else { return }
        Task { @MainActor [weak self] in
            let outcome = await Self.withTimeLimit(LiveAICheck.timeLimit) { await check(ask.event) }
            guard let self, let i = self.prompts.firstIndex(where: { $0.id == id }) else { return }
            switch outcome {
            case .allow(let note)?:
                let done = self.prompts.remove(at: i)
                self.settleRepeats(of: done.id, allow: true)
                self.aiAllowed.insert(done.event.signatureKey)
                if done.reactive {
                    self.engine.release(pid: done.event.pid, path: Self.subject(done.event), stop: false)
                } else {
                    self.answer?(done.id, true, 0)
                }
                self.record(area: done.area, event: done.event,
                            decision: .init(verdict: .ask, reason: "allowed this time by AI: " + note, group: done.group),
                            verdict: .ask, enforced: false)
                self.onPromptsChange?()
                self.onAIAllowed?(done, note)
                if done.area == .launches { self.onLaunchAnswered?(done.event, true) }
            case .ask(let note, let verdict, let limit, let why)?:
                self.prompts[i].checking = false
                self.prompts[i].aiNote = note
                self.prompts[i].aiVerdict = verdict
                self.prompts[i].aiLimit = limit
                self.prompts[i].aiWhy = why
                self.onPromptsChange?()
            case nil:
                self.prompts[i].checking = false
                self.prompts[i].aiNote = "No fast AI model is ready (Settings ▸ Models), so you decide."
                self.onPromptsChange?()
            }
        }
    }

    /// The work's result, or nil when it takes longer than `seconds`.
    static func withTimeLimit<T: Sendable>(_ seconds: TimeInterval, _ work: @escaping @Sendable () async -> T?) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await work() }
            group.addTask { try? await Task.sleep(for: .seconds(seconds)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// Always Block and Always Allow decide the pattern. Block Once and Allow Once decide only this time, except a
    /// second Allow Once, offered as Allow for This Session (`ProtectionAsk.again`).
    /// Always Allow in Folder allows the program in that folder for good, on its card (ADR 0021).
    enum PromptAnswer: Equatable {
        case block, blockOnce, allowOnce, alwaysAllow, allowFolder(String)
        var allows: Bool { self != .block && self != .blockOnce }
        var isFolder: Bool { if case .allowFolder = self { true } else { false } }
    }
    /// You answered a question: the decision log.
    var onAnswered: ((ProtectionAsk, PromptAnswer) -> Void)?
    /// Touch ID before an answer that lets something through, when you turned it on (ADR 0047).
    var presence = PresenceGate.live
    /// A question ran out of time unanswered: the decision log, as decided without you.
    var onExpired: ((ProtectionAsk) -> Void)?

    /// Your answer in the panel. Block and Always Allow stick as pattern decisions, as in the firewall.
    /// `confirmed`: Touch ID was already asked for this answer (a batch asks once).
    func respond(_ id: Int, _ choice: PromptAnswer, confirmed: Bool = false) {
        guard let i = prompts.firstIndex(where: { $0.id == id }) else { return }
        lastAnswer = Date()
        if choice.allows, presence.waits("let \(prompts[i].event.name) go on", confirmed: confirmed,
                                         then: { [weak self] in self?.respond(id, choice, confirmed: true) }) { return }
        let ask = prompts.remove(at: i)
        // The collector may have let it go a moment before your Block: its late word then stops it (`collectorLate`).
        if !choice.allows {
            for held in [ask] + (repeats[id] ?? []) where !held.reactive { noteVerdict(held.id, .block, Self.subject(held.event)) }
        }
        settleRepeats(of: id, allow: choice.allows,
                      reuse: choice == .block ? 60 : choice == .alwaysAllow || choice.isFolder ? 300 : 0)
        onAnswered?(ask, choice)
        onPromptsChange?()
        if ask.reactive {
            engine.release(pid: ask.event.pid, path: Self.subject(ask.event), stop: choice == .block || choice == .blockOnce)
            if !choice.allows { stopped(pid: ask.event.pid) }
        }
        if ask.area == .launches { onLaunchAnswered?(ask.event, choice.allows) }
        switch choice {
        case .block, .blockOnce: yours.blocked(ask.event.signatureKey)
        case .allowOnce: yours.allowed(ask.event.signatureKey)
        case .alwaysAllow, .allowFolder: break
        }
        switch choice {
        case .block:
            if !ask.reactive { answer?(id, false, 60) }
            markPattern?(ask.event, .dangerous)
            record(area: ask.area, event: ask.event,
                   decision: .init(verdict: .block, reason: "you blocked it", group: ask.group), verdict: .block, enforced: true)
        case .blockOnce:
            // Stopped this time, nothing decided: the next run is asked about again.
            if !ask.reactive { answer?(id, false, 0) }
            record(area: ask.area, event: ask.event,
                   decision: .init(verdict: .block, reason: "you blocked it once", group: ask.group), verdict: .block, enforced: true)
        case .allowOnce:
            if !ask.reactive { answer?(id, true, 0) }
        case .alwaysAllow:
            if !ask.reactive { answer?(id, true, 300) }
            markPattern?(ask.event, .safe)
        case .allowFolder(let folder):
            if !ask.reactive { answer?(id, true, 300) }
            folderAllows[folder, default: []].insert(ask.event.proc)
            var apps = appFiles
            AppFileRulesList.allow(ask.event.proc, in: folder, apps: &apps)
            if apps != appFiles { appFiles = apps }
            // The same program's other questions in that folder are answered by it too.
            let covered = prompts.filter { $0.area == .files && !$0.escapes && $0.event.proc == ask.event.proc
                && AccessRules.covers(folder, $0.event.target) }.map(\.id)
            for other in covered { respond(other, choice, confirmed: true) }
        }
    }

    /// Always Allow in Folder for several at once, from the chat's card (ADR 0040). The way back puts the cards as they
    /// were, unless you changed them meanwhile: then only these folders come off.
    func allowInFolders(_ items: [NoisePlan.Item]) -> () -> Void {
        let before = appFiles
        var apps = appFiles
        for item in items { AppFileRulesList.allow(item.program, in: item.folder, apps: &apps) }
        let after = apps
        if apps != appFiles { appFiles = apps }
        return { [weak self] in
            guard let self else { return }
            if self.appFiles == after { self.appFiles = before; return }
            var now = self.appFiles
            for item in items {
                guard let key = AppFileRulesList.rules(for: item.program, in: now)?.app, let i = now.firstIndex(where: { $0.app == key }) else { continue }
                now[i].places.removeAll { $0.place == item.folder && $0.verdict == .allow }
            }
            self.appFiles = now
        }
    }

    /// The folders this question's Always Allow in Folder may name: none for a launch, or a copy or move that
    /// gives the file a name elsewhere.
    func folderChoices(_ ask: ProtectionAsk, home: String = NSHomeDirectory()) -> [String] {
        guard ask.area == .files, !ask.escapes, ask.event.target.hasPrefix("/") else { return [] }
        let roots = customPlaces.filter(\.on).map(\.path) + ProtectedGroup.all.flatMap { $0.prefixes(home: home) }
        return AppFileRulesList.folderChoices(file: ask.event.target, roots: roots, home: home)
    }

    /// No answer in time: the collector decides by the mode, and a program Hostwatch paused goes on (as Hold does).
    func expire(_ id: Int) {
        expireRepeats(of: id)
        if let ask = prompts.first(where: { $0.id == id }) { onExpired?(ask) }
        if let ask = prompts.first(where: { $0.id == id }), ask.reactive {
            engine.release(pid: ask.event.pid, path: Self.subject(ask.event), stop: false)
            record(area: ask.area, event: ask.event, decision: .init(verdict: .ask, reason: "no answer: it went on", group: ask.group),
                   verdict: .ask, enforced: false)
        }
        prompts.removeAll { $0.id == id }
        onPromptsChange?()
    }

    /// Something the collector stopped on its own (a reused answer, or Strict without the app).
    func collectorBlocked(_ event: ActivityEvent, area: ProtectionArea, reason: String) {
        record(area: area, event: event, decision: .init(verdict: .block, reason: reason), verdict: .block, enforced: true)
    }

    private static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970; return d }()
}
