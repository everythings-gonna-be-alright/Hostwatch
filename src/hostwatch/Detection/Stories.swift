import AppKit
import Darwin
import Combine
import Foundation

// Stories: suspicious steps from one process tree (plus files it hands to other trees),
// scored together. Each step alone is often "normal"; the chain is what matters, e.g.
// Chrome writes ~/Downloads/x → xattr -d quarantine x → x runs → writes a LaunchAgent → connects out.

// MARK: - Model

struct StoryStep: Codable, Identifiable {
    var id = UUID()
    var date: Date
    /// When this step's process started (exec event or kernel); tells process instances apart.
    var processStart: Date?
    var stage: StoryStage
    var note: String              // one-line explanation
    var routine: Bool?            // everyday on this Mac: shown, not counted (ADR 0023)
    /// A threat-list match the list has since withdrawn: when Hostwatch noticed. Shown, no longer proof or a sign.
    var delisted: Date?
    // Event snapshot, for display and Ask Claude.
    var kind: EventKind
    var time: String
    var pid: Int
    var ppid: Int
    var name: String
    var proc: String
    var target: String
    var extra: String
    var parent: String
    var host: String
    var args: String

    init(_ e: ActivityEvent, stage: StoryStage, note: String, date: Date = Date()) {
        self.date = date; self.stage = stage; self.note = note
        kind = e.kind; time = e.time; pid = e.pid; ppid = e.ppid; name = e.name; proc = e.proc
        target = e.target; extra = e.extra; parent = e.parent; host = e.host; args = e.args
    }

    var event: ActivityEvent {
        ActivityEvent(kind: kind, time: time, pid: pid, ppid: ppid, name: name, proc: proc, target: target,
                      extra: extra, parent: parent, host: host, hostSource: host.isEmpty ? "" : "dns", args: args)
    }

    var detail: String {
        switch kind {
        case .exec: return args.isEmpty ? target : args
        case .net: return "\(extra) \(host.isEmpty ? target : "\(host) [\(target)]")"
        case .file: return "\(extra) \(target)"
        }
    }
}

enum StoryOrigin: String, Codable {
    case developer   // started from a terminal/IDE: your own commands
    case app         // a GUI app (Slack, Office, a browser…)
    case background  // launchd job or unknown parent
}

struct Story: Codable, Identifiable {
    var id = UUID()
    var rootPid: Int
    var originName: String        // "Slack", "iTerm2", "launchd"
    var originPath: String
    var origin: StoryOrigin
    var steps: [StoryStep] = []
    var firstSeen = Date()
    var lastSeen = Date()
    var fired = false
    var severity: SignatureStatus = .suspicious
    var dismissed = false
    /// The coding-agent session it happened in ("Claude · ProcessHUD"), if any.
    var session: String?

    var stages: [StoryStage] { Array(Set(steps.map(\.stage))).sorted() }

    /// Distinct stages count once; a file handed from one tree to another adds a bonus.
    var score: Int {
        Set(steps.filter(StoryEvidence.counts).map(\.stage)).reduce(0) { $0 + $1.weight } + (steps.contains { $0.note.hasPrefix("ran a file") } ? 1 : 0)
    }

    /// "Slack → sh → curl"
    var title: String {
        var names: [String] = []
        for s in steps where !names.contains(s.name) { names.append(s.name) }
        if !names.contains(originName) { names.insert(originName, at: 0) }
        return (session.map { "\($0): " } ?? "") + names.prefix(6).joined(separator: " → ")
    }

    /// Ignore key: same origin program + same set of stages.
    var signature: String { originPath + "|" + stages.map(\.rawValue).joined(separator: ",") }

    var summary: String { stages.map(\.title).joined(separator: " · ") }
}

// MARK: - Engine

@MainActor
final class StoryEngine: ObservableObject {
    /// Touch ID before Not a Threat, when you turned it on (ADR 0047).
    var presence = PresenceGate.live
    /// Fired stories, newest first.
    @Published private(set) var stories: [Story] = []
    @Published private(set) var revision = 0

    private struct Proc { var ppid: Int; var path: String; var seen: Date; var start: Date?; var args = "" }
    private var procs: [Int: Proc] = [:]
    private var working: [UUID: Story] = [:]                 // story id -> story (fired or not)
    /// Recent steps and the story each belongs to: what new steps can link to.
    private var linkable: [(step: StoryStep, story: UUID)] = []

    // Causal-link windows (see `related`).
    static let sameProcessWindow: TimeInterval = 120
    static let processStartWindow: TimeInterval = 10 * 60
    static let lineageWindow: TimeInterval = 10 * 60
    static let scriptWindow: TimeInterval = 3 * 60
    /// Unsigned / ad-hoc programs, or ones run from Downloads or temp: every run is one story.
    static let untrustedProgramWindow: TimeInterval = 60 * 60
    /// Different programs reaching the same new domain or raw IP.
    static let destinationWindow: TimeInterval = 30 * 60
    /// Login items: the plist's writer and the program it starts, even days later (after a reboot).
    static let loginItemMemory: TimeInterval = 30 * 24 * 3600

    struct LoginItemLink: Codable {
        var plist: String
        var step: StoryStep
        var story: UUID
    }
    private var loginItems: [LoginItemLink] = []
    private var plistPrograms: [String: [String]] = [:]       // plist -> programs it starts
    /// Reads a login-item plist (tests supply their own).
    var readPlist: (String) -> Data? = { FileManager.default.contents(atPath: $0) }
    private var files: [String: (date: Date, step: StoryStep)] = [:]  // recent writes in drop zones
    private var unquarantines: [StoryStep] = []              // recent xattr -d quarantine runs
    private var ignored: Set<String>

    private let window: TimeInterval = 15 * 60
    private let fileMemory: TimeInterval = 30 * 60
    private let fileURL: URL
    private var dirty = false
    private var timer: Timer?
    /// Time of the event being processed (wall clock live, recorded time in replay).
    private var clock = Date()
    /// Off in replay: old pids from a history file may belong to other processes now.
    var liveLookups = true
    /// Off in replay: no sound, no saved stories, no ignore list.
    let persistent: Bool
    /// Who signed what: the shared cache in the app, a scratch one in tests.
    let signing: SigningCache
    /// Signed by the maker of an agent Hostwatch knows (tests have no signed copy).
    lazy var signedAgent: (String) -> Bool = { [signing] path in VerifiedAgent.proven(path, signing: signing) }

    init(persistent: Bool = true, signing: SigningCache = .shared) {
        self.signing = signing
        self.persistent = persistent
        let dir = AppPaths.support
        fileURL = dir.appendingPathComponent("stories.json")
        let sealed = persistent ? SealedPreferences.shared.values : SealedPreferences.Values()
        ignored = Set(sealed.ignoredStories ?? [])
        exceptions = Set(sealed.storyExceptions ?? [])
        guard persistent else { return }
        load()
        loadLoginItems()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.maintain() }
        }
    }

    var activeCount: Int { stories.filter { !$0.dismissed }.count }
    /// Known-bad matches in open stories seen since `date`: what the menu bar's "known-bad matches" line counts, so
    /// dismissing or deleting those stories clears it (the matches themselves stay in the threat log).
    func openKnownBadMatches(since date: Date) -> Int {
        stories.filter { !$0.dismissed && $0.lastSeen >= date }
            .reduce(0) { $0 + $1.steps.filter { $0.stage == .knownBad }.count }
    }

    /// Undismissed stories that changed recently, for the HUD.
    func recent(within seconds: TimeInterval = 30 * 60) -> [Story] {
        stories.filter { !$0.dismissed && Date().timeIntervalSince($0.lastSeen) < seconds }
    }

    /// Every open chain, fired or not (tests and replay).
    var openChains: [Story] { Array(working.values) }

    // MARK: Ingest

    /// A story that just fired (its steps' patterns are reopened if they were decided Safe).
    var onFired: ((Story) -> Void)?

    /// Adds the event to its story; returns the stages it added (with notes), for the process hold.
    @discardableResult
    /// `extra`: stages found outside the event itself (a launched process that later runs heavy); the
    /// event was seen before, so its process isn't registered again.
    /// `routine`: the event's pattern is everyday on this Mac (`SignatureStore.isRoutine`): its weaker signs are shown
    /// but don't count (ADR 0023).
    func ingest(_ e: ActivityEvent, decidedSafe: Bool, at date: Date = Date(),
                extra: [(StoryStage, String)] = [], session: String? = nil, routine: Bool = false) -> [(StoryStage, String)] {
        clock = date
        if e.kind == .exec, e.pid > 0, extra.isEmpty {
            procs[e.pid] = Proc(ppid: e.ppid, path: e.target, seen: date, start: date, args: e.args)
            // Replay: a parent that started before the recording is still known by its path.
            if !liveLookups, e.ppid > 1, procs[e.ppid] == nil, !e.parent.isEmpty {
                procs[e.ppid] = Proc(ppid: 0, path: e.parent, seen: date, start: nil)
            }
        }
        // A pattern you marked Safe never builds a story; neither does Hostwatch's own evidence
        // gathering (codesign, spctl, lsof… started by this app).
        // (On a threat list it counts even if you marked the pattern Safe.)
        guard !decidedSafe || !e.knownBad.isEmpty && !e.listedOnly || !extra.isEmpty, !Self.isOwn(e.parent), !Self.isOwn(e.proc) else { return [] }

        if e.kind == .file, e.extra.contains("w") { rememberWrite(e) }
        var found = extra.isEmpty ? stages(for: e) : extra
        // Signs you said are not a threat, for this program and this destination, file or command.
        if !exceptions.isEmpty {
            found.removeAll { exceptions.contains(StoryEvidence.exceptionKey(StoryStep(e, stage: $0.0, note: $0.1, date: clock))) }
        }
        guard !found.isEmpty else { return [] }
        if let q = found.first(where: { $0.0 == .unquarantine }) {
            unquarantines.append(StoryStep(e, stage: .unquarantine, note: q.1, date: clock))
            if unquarantines.count > 200 { unquarantines.removeFirst(100) }
        }
        let linked = linkedWrite(for: e)
        let linkedQuarantine = linkedUnquarantine(for: e)
        if linked != nil { found.removeAll { $0.0 == .runFromDrop } }   // the linked step says it better

        let now = clock
        let start = node(e.pid)?.start
        let candidate = found.map { f in
            var step = StoryStep(e, stage: f.0, note: f.1, date: now)
            if routine, f.0.discountable { step.routine = true }
            return step
        }

        // Steps this event is linked to: by cause (see `related`), by a file it runs, or by the login
        // item that started it.
        linkable.removeAll { now.timeIntervalSince($0.step.date) > Self.untrustedProgramWindow }
        if linkable.count > 5000 { linkable.removeFirst(linkable.count - 5000) }
        let link = LinkContext(pid: e.pid, start: start, ancestors: ancestry(of: e.pid),
                               program: Self.program(e), untrusted: isUntrustedProgram(Self.program(e)),
                               destinations: Set(candidate.compactMap(Self.rareDestination)), now: now)
        var hits = linkable.filter { related($0.step, link) }
        for extra in [linked, linkedQuarantine].compactMap({ $0 }) {
            if let owner = linkable.first(where: { $0.step.id == extra.id }) { hits.append(owner) }
        }
        hits += loginItemLinks(for: link.program, args: e.args)
        var story = resolve(hits)
        if hits.isEmpty {
            let root = rootOf(e.pid)
            story = Story(rootPid: root.pid, originName: root.originName, originPath: root.originPath, origin: root.origin)
            story.firstSeen = now
        }
        if story.session == nil, let session { story.session = session }

        for var step in candidate {
            step.processStart = start
            // One directory walk or a burst of connections is one step, not sixty.
            let key = Self.dedupeKey(step)
            // Same tool run again (new pid each time) or same process touching the same place.
            if story.steps.contains(where: { $0.stage == step.stage && Self.dedupeKey($0) == key
                                             && ($0.pid == step.pid || step.kind == .exec) }) {
                continue
            }
            if story.steps.filter({ $0.stage == step.stage }).count >= 8 { continue }
            story.steps.append(step)
            linkable.append((step, story.id))
            if step.stage == .persistence, step.target.hasSuffix(".plist") { rememberLoginItem(step, story: story.id) }
        }
        // Running a file another tree wrote (or un-quarantined) pulls those steps into this story.
        if let linked, !story.steps.contains(where: { $0.id == linked.id }) {
            story.steps.append(linked)
            var ran = StoryStep(e, stage: .runFromDrop,
                                note: "ran a file \(linked.name) wrote \(Self.ago(linked.date, now: now))", date: now)
            ran.processStart = start
            story.steps.append(ran)
            linkable.append((ran, story.id))
        }
        if let q = linkedQuarantine, !story.steps.contains(where: { $0.id == q.id }) {
            story.steps.append(q)
        }
        guard !story.steps.isEmpty else { return found }
        story.steps.sort { $0.date < $1.date }
        if story.steps.count > 60 { story.steps.removeFirst(story.steps.count - 60) }
        story.lastSeen = now
        evaluate(&story)
        working[story.id] = story
        if let linked { found.append((.runFromDrop, "runs a file \(linked.name) just wrote")) }
        return found
    }

    // MARK: Causal links

    /// The new event, as far as linking is concerned.
    private struct LinkContext {
        var pid: Int
        var start: Date?
        var ancestors: [Int]
        var program: String
        var untrusted: Bool
        var destinations: Set<String>
        var now: Date
    }

    /// Is the new event caused by, or part of the same activity as, `step`? Only concrete links
    /// count: sharing a long-lived ancestor (an app, your terminal) does not.
    private func related(_ step: StoryStep, _ c: LinkContext) -> Bool {
        let age = c.now.timeIntervalSince(step.date)
        guard age >= -1 else { return false }
        // Evidence links, regardless of the process tree:
        // the same untrusted program (unsigned, ad-hoc, or from Downloads/temp), any run…
        if c.untrusted, Self.program(of: step) == c.program, age <= Self.untrustedProgramWindow { return true }
        // …or the same new domain / raw IP reached again, by any program.
        if !c.destinations.isEmpty, let d = Self.rareDestination(step), c.destinations.contains(d),
           age <= Self.destinationWindow { return true }
        return causal(step, age: age, pid: c.pid, start: c.start, ancestors: c.ancestors)
    }

    /// Process-tree links: same process, parent -> child, same script.
    private func causal(_ step: StoryStep, age: TimeInterval, pid: Int, start: Date?, ancestors: [Int]) -> Bool {
        // 1. Same process instance: close in time, or its own start (a dropped binary launching).
        if step.pid == pid, sameInstance(step.processStart, start) {
            if age <= Self.sameProcessWindow { return true }
            if step.kind == .exec, age <= Self.processStartWindow { return true }
            return false
        }
        // 2. Parent -> child: the step happened in an ancestor before this process was started.
        // Not for long-lived hosts (apps, terminals, agents): they start children all day, so timing
        // alone means nothing there. A real hand-off (download, then run) is linked by the file.
        if let i = ancestors.firstIndex(of: step.pid) {
            guard let start, start.timeIntervalSince(step.date) >= -2 else { return false }
            if isHost(step.pid, parent: i + 1 < ancestors.count ? ancestors[i + 1] : 0) { return false }
            return age <= Self.lineageWindow
        }
        // 3. Same script: both under the same short-lived parent (not an app or an interactive shell).
        if age <= Self.scriptWindow {
            let theirs = ancestry(of: step.pid)
            if let common = ancestors.first(where: theirs.contains), common > 1 {
                let parentOfCommon = node(common)?.ppid ?? 0
                if !isHost(common, parent: parentOfCommon) { return true }
            }
        }
        return false
    }

    /// Same process instance unless both start times are known and differ (pid reuse).
    private func sameInstance(_ a: Date?, _ b: Date?) -> Bool {
        guard let a, let b else { return true }
        return abs(a.timeIntervalSince(b)) < 1
    }

    /// Ancestor pids, parent first (stops at launchd or an unknown process).
    private func ancestry(of pid: Int) -> [Int] {
        var out: [Int] = []
        var current = pid
        for _ in 0..<16 {
            guard let p = node(current), p.ppid > 0, !out.contains(p.ppid) else { break }
            out.append(p.ppid)
            if p.ppid == 1 { break }
            current = p.ppid
        }
        return out
    }

    /// Long-lived hosts whose descendants are independent of each other: launchd, a GUI app's main
    /// binary, a session starter (login/sshd/tmux/terminal) or an interactive shell.
    private func isHost(_ pid: Int, parent: Int) -> Bool {
        guard pid > 1, let p = node(pid) else { return true }
        if p.path.contains(".app/Contents/MacOS/") || isSessionStarter(p.path) { return true }
        if Self.isShell(p.path) {
            // Interactive only under a terminal, IDE or login: a shell an app (Slack…) starts runs a script, and its
            // steps belong together.
            return isInteractive(p, under: node(parent)?.path ?? "")
        }
        return false
    }

    /// A shell you type into, rather than one started to run a command. An agent starts one shell per command
    /// (`zsh -c '…'`), so what that command does belongs together.
    private func isInteractive(_ shell: Proc, under parent: String) -> Bool {
        if isAgent(parent), ShellEvidence.script(in: shell.args) != nil { return false }
        return parent.isEmpty || isSessionStarter(parent)
    }

    /// A coding agent runs commands for you, like a terminal. Known by its install path, or by its name and its
    /// maker's signature: the Claude app keeps its own copy of Claude Code, and any program can be called "claude".
    func isAgent(_ path: String) -> Bool {
        if SignatureBuilder.agentHosts.contains(where: path.contains) { return true }
        return CodingAgent.of(path) == .claude && signedAgent(path)
    }

    /// The program that started this launch, when its signature is genuine (Swift's own tools). `sandbox-exec` doesn't
    /// start what it boxes, it becomes it: one process, and its parent is the program that asked for the box.
    private func launcher(of e: ActivityEvent) -> String {
        guard let path = node(e.ppid)?.path, ProcessSafety.isGenuinelySigned(path) else { return "" }
        return path
    }

    /// The story for a set of linked steps: their stories merged (fired ones revived if they went
    /// quiet). Steps whose story is gone are carried into the result. Empty if nothing links.
    private func resolve(_ hits: [(step: StoryStep, story: UUID)]) -> Story {
        let ids = Set(hits.map(\.story))
        for id in ids where working[id] == nil {
            if let fired = stories.first(where: { $0.id == id }) { working[id] = fired }
        }
        let alive = ids.filter { working[$0] != nil }
        var story = alive.isEmpty ? Story(rootPid: 0, originName: "", originPath: "", origin: .background, steps: [])
                                  : merge(Array(alive))
        for h in hits where working[h.story] == nil && !story.steps.contains(where: { $0.id == h.step.id }) {
            story.steps.append(h.step)
        }
        if alive.isEmpty, let first = story.steps.min(by: { $0.date < $1.date }) {
            // A story rebuilt around old evidence: origin from where that evidence came from.
            let root = rootOf(first.pid)
            story.rootPid = root.pid; story.originName = root.originName
            story.originPath = root.originPath; story.origin = root.origin
            story.firstSeen = first.date
        }
        return story
    }

    // MARK: Evidence links

    static func program(_ e: ActivityEvent) -> String { e.kind == .exec ? e.target : e.proc }
    static func program(of s: StoryStep) -> String { s.kind == .exec ? s.target : s.proc }

    /// A new domain or a raw IP: rare enough that two programs reaching it are related.
    static func rareDestination(_ s: StoryStep) -> String? {
        switch s.stage {
        case .newDomain: return s.event.registrableDomain ?? (s.host.isEmpty ? nil : s.host)
        case .rawIP: return s.event.remoteHost
        default: return nil
        }
    }

    /// Unsigned or ad-hoc code, or anything run from Downloads, temp or a mounted volume.
    func isUntrustedProgram(_ path: String) -> Bool {
        guard path.hasPrefix("/"), !SignatureBuilder.isSealedSystem(path), !Self.isOwn(path) else { return false }
        if Self.inZone(path, Self.dropZones) { return true }
        return signing.cached(path)?.untrustedCode ?? false
    }

    private func rememberLoginItem(_ step: StoryStep, story: UUID) {
        loginItems.removeAll { $0.plist == step.target || clock.timeIntervalSince($0.step.date) > Self.loginItemMemory }
        loginItems.append(LoginItemLink(plist: step.target, step: step, story: story))
        if loginItems.count > 50 { loginItems.removeFirst(loginItems.count - 50) }
        plistPrograms[step.target] = nil
        saveLoginItems()
    }

    /// Persistence steps whose plist starts this program (or runs this script).
    private func loginItemLinks(for program: String, args: String) -> [(step: StoryStep, story: UUID)] {
        guard !program.isEmpty, !loginItems.isEmpty else { return [] }
        return loginItems.filter { item in
            guard clock.timeIntervalSince(item.step.date) >= 0 else { return false }
            let programs = programs(startedBy: item.plist)
            return programs.contains(program) || programs.contains { args.contains($0) }
        }.map { ($0.step, $0.story) }
    }

    /// Program and script paths a launchd plist starts (read once it has content).
    private func programs(startedBy plist: String) -> [String] {
        if let known = plistPrograms[plist] { return known }
        guard let data = readPlist(plist), !data.isEmpty,
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return [] }
        var paths = (dict["ProgramArguments"] as? [String]) ?? []
        if let program = dict["Program"] as? String { paths.insert(program, at: 0) }
        let home = AppPaths.userHome
        let found = paths.map { $0.hasPrefix("~/") ? home + $0.dropFirst() : $0 }
            .filter { $0.hasPrefix("/") && !SignatureBuilder.isSealedSystem($0) }
        plistPrograms[plist] = found
        return found
    }

    private func saveLoginItems() {
        guard persistent, let data = try? JSONEncoder().encode(loginItems) else { return }
        UserDefaults.sealed.set(data, forKey: "storyLoginItems")
    }

    private func loadLoginItems() {
        guard let data = UserDefaults.sealed.data(forKey: "storyLoginItems"),
              let items = try? JSONDecoder().decode([LoginItemLink].self, from: data) else { return }
        loginItems = items.filter { Date().timeIntervalSince($0.step.date) < Self.loginItemMemory }
    }

    /// Other open stories within 30 minutes of this one: shown as "possibly related", never merged.
    func possiblyRelated(to story: Story) -> [Story] {
        stories.filter { other in
            other.id != story.id && !other.dismissed
                && other.firstSeen.timeIntervalSince(story.lastSeen) < 30 * 60
                && story.firstSeen.timeIntervalSince(other.lastSeen) < 30 * 60
        }
    }

    /// Joins linked stories into the oldest one (each step, once).
    private func merge(_ ids: [UUID]) -> Story {
        let parts = ids.compactMap { working[$0] }.sorted { $0.firstSeen < $1.firstSeen }
        guard var base = parts.first else {
            let root = Root(pid: 0, originName: "?", originPath: "", origin: .background)
            return Story(rootPid: root.pid, originName: root.originName, originPath: root.originPath, origin: root.origin)
        }
        for other in parts.dropFirst() {
            for step in other.steps where !base.steps.contains(where: { $0.id == step.id }) { base.steps.append(step) }
            base.firstSeen = min(base.firstSeen, other.firstSeen)
            base.fired = base.fired || other.fired
            working[other.id] = nil
            stories.removeAll { $0.id == other.id }
            for i in linkable.indices where linkable[i].story == other.id { linkable[i].story = base.id }
        }
        return base
    }

    private static func dedupeKey(_ s: StoryStep) -> String {
        switch s.kind {
        case .file: return (s.target as NSString).deletingLastPathComponent
        case .net: return s.host.isEmpty ? (s.target.split(separator: ":").dropLast().joined(separator: ":")) : s.host
        case .exec: return s.stage == .encodedCommand ? StoryEvidence.commandKey(s.args) : s.target
        }
    }

    /// Fires on several stages that add up, and only with a strong stage (or an app spawning a
    /// shell). Downloading+running an app, or an app reading its credentials and going online,
    /// is everyday behaviour on its own. Your own terminal/IDE needs even more.
    /// Whether a story's steps make it fire, and how bad it is: nil when they don't.
    nonisolated static func verdict(_ story: Story) -> SignatureStatus? {
        let stages = Set(story.steps.filter(StoryEvidence.counts).map(\.stage))
        // On a malware tracker's list: a story and Dangerous on its own, whoever started it. Otherwise two signs
        // from two events (StoryEvidence).
        let knownBad = StoryEvidence.standsAlone(story.steps)
        guard knownBad || StoryEvidence.independent(story.steps) else { return nil }
        let score = story.score
        let strict = knownBad || story.origin == .developer && !StoryEvidence.carriesSecretsOut(story.steps)
        let fires = strict
            ? score >= 6 && stages.contains(where: \.isStrong)
            : score >= 5 && (stages.contains(where: \.isStrong) || stages.contains(.appShell))
        guard fires else { return nil }
        let dangerous = knownBad || score >= 8
            || stages.isSuperset(of: [.persistence, .network])
            || stages.isSuperset(of: [.runFromDrop, .persistence])
            || stages.isSuperset(of: [.unquarantine, .runFromDrop])
        return dangerous ? .dangerous : .suspicious
    }

    private func evaluate(_ story: inout Story) {
        guard let severity = Self.verdict(story), !ignored.contains(story.signature) else { return }
        story.severity = severity
        let wasFired = story.fired
        story.fired = true
        if !stories.contains(where: { $0.id == story.id }), merge(story) { return }
        if let i = stories.firstIndex(where: { $0.id == story.id }) {
            stories[i] = story
            stories.sort { $0.lastSeen > $1.lastSeen }
        } else {
            stories.insert(story, at: 0)
        }
        if !wasFired, persistent { AlertSound.play("Funk") }
        if !wasFired { onFired?(story) }
        dirty = true
        revision += 1
    }

    /// The same listing for the same program within a day joins the story already told, quietly: one Discord
    /// listing told the same story every 40 minutes.
    private func merge(_ story: Story) -> Bool {
        let keys = StoryEvidence.threatKeys(story)
        guard !keys.isEmpty, let i = stories.firstIndex(where: { clock.timeIntervalSince($0.lastSeen) < 86_400
                && !StoryEvidence.threatKeys($0).isDisjoint(with: keys) }) else { return false }
        let known = Set(stories[i].steps.map(\.id))
        stories[i].steps += story.steps.filter { !known.contains($0.id) }
        stories[i].steps.sort { $0.date < $1.date }
        if stories[i].steps.count > 60 { stories[i].steps.removeFirst(stories[i].steps.count - 60) }
        stories[i].lastSeen = max(stories[i].lastSeen, story.lastSeen)
        dirty = true
        revision += 1
        return true
    }

    // MARK: Stage detection

    private static let dropZones = ["/Downloads/", "/Users/Shared/", "/private/tmp/", "/tmp/", "/var/folders/",
                                    "/private/var/folders/", "/Volumes/"]                // "/Volumes/" only at the start (inZone)
    private static let userDropZones = ["/Downloads/", "/Users/Shared/"]
    /// Tools that matter by themselves in a chain. Shells/interpreters only count when an app
    /// spawns them or their command line looks encoded/piped (they run everywhere otherwise).
    private static var riskyTools: Set<String> { SignatureBuilder.watchedTools }
    private static let keychainDump = try! NSRegularExpression(
        pattern: #"\b(find-(generic|internet)-password|dump-keychain|export)\b"#)
    private static let downloadTemp: Set<String> = ["crdownload", "download", "part", "partial", "opdownload"]

    private static func inZone(_ path: String, _ zones: [String]) -> Bool {
        zones.contains { zone in
            zone == "/Volumes/" ? SignatureBuilder.onMountedVolume(path) : path.contains(zone) || path.hasPrefix(String(zone.dropLast()))
        }
    }

    private static func base(_ path: String) -> String { (path as NSString).lastPathComponent }

    /// This app's bundle; HOSTWATCH_OWN_BUNDLE lets replays recognise the installed app.
    nonisolated private static let ownBundle = (AppPaths.developerOverride("HOSTWATCH_OWN_BUNDLE")
                                    ?? Bundle.main.bundlePath) + "/"
    nonisolated static func isOwn(_ path: String) -> Bool { !path.isEmpty && path.hasPrefix(ownBundle) }

    private func stages(for e: ActivityEvent) -> [(StoryStage, String)] {
        var out: [(StoryStage, String)] = []
        if !e.knownBad.isEmpty { out.append((e.listedOnly ? .listed : .knownBad, e.knownBad)) }
        let sealedActor = SignatureBuilder.isSealedSystem(e.kind == .exec ? e.parent : e.proc)
        // Signing facts about the binary that runs (exec) or acts (file/net).
        let subject = e.kind == .exec ? e.target : e.proc
        let manifest = e.kind == .exec && StoryEvidence.isSwiftManifest(e.target, parent: e.parent, launcher: launcher(of: e))
        if let why = signing.swapReason(subject) {
            out.append((.swappedBinary, "\(Self.base(subject)) \(why)"))
        } else if e.kind == .exec, !manifest, let id = signing.cached(subject), id.untrustedCode,
                  id.quarantined || Self.inZone(subject, Self.dropZones) {
            out.append((.unsignedCode, "\(id.label.lowercased()) \(Self.base(subject)) ran"))
        }
        switch e.kind {
        case .exec:
            let name = Self.base(e.target).lowercased()
            if !manifest, Self.inZone(e.target, Self.dropZones), !SignatureBuilder.isSealedSystem(e.target) {
                out.append((.runFromDrop, "ran \(Self.base(e.target)) from a download/temp folder"))
            }
            if name == "xattr" {
                // Only deleting (-d … quarantine) or clearing (-c, as in `xattr -cr App.app`) removes
                // quarantine; -p/-l just read it.
                let flags = e.args.split(separator: " ").filter { $0.hasPrefix("-") && !$0.hasPrefix("--") }
                    .joined()
                if flags.contains("c") || flags.contains("d") && e.args.contains("quarantine") {
                    out.append((.unquarantine, "removed quarantine: \(e.args)"))
                }
            }
            let range = NSRange(e.args.startIndex..., in: e.args)
            if ShellEvidence.isEncoded(name: name, args: e.args) {
                out.append((.encodedCommand, "suspicious command line"))
            }
            // Reading keychain secrets counts, unless a trusted, validly signed program reads its own
            // items (e.g. Claude Code reading "Claude Code-credentials").
            if name == "security", Self.keychainDump.firstMatch(in: e.args, range: range) != nil,
               !(signing.identity(e.parent).map { signing.isTrusted($0) } ?? false),
               !Self.readsOwnKeychainItem(args: e.args, parent: e.parent) {
                out.append((.credential, "read keychain secrets: \(e.args)"))
            }
            // A real GUI app (not Python.app & co. inside a framework) starting a shell/interpreter/tool.
            let parentApp = e.parent.contains(".app/Contents/MacOS/") && !e.parent.contains(".framework/")
                && !SignatureBuilder.isSealedSystem(e.parent) && !SignatureBuilder.isLolbin(e.parent)
                && !SignatureBuilder.shellHosts.contains(where: { e.parent.contains($0) }) && !isAgent(e.parent)
            if parentApp, SignatureBuilder.isLolbin(e.target) {
                out.append((.appShell, "\(Self.base(e.parent)) started \(Self.base(e.target))"))
            } else if Self.riskyTools.contains(name), name != "xattr" || out.isEmpty {
                out.append((.lolbin, "ran \(name)"))
            }
        case .file:
            let writes = e.extra.contains("w")
            if writes, e.signaturePattern.hasSuffix("[persistence]") {
                out.append((.persistence, "wrote \(e.target)"))
            } else if e.signatureRisk == .high, e.signaturePattern.hasSuffix("]"), !sealedActor,
                      !(signing.identity(e.proc).map { signing.trusts(e.proc, $0) } ?? false) || StoryEvidence.runsScripts(e.proc),
                      !StoryEvidence.ownsCredential(program: e.proc, args: procs[e.pid]?.args ?? "", file: e.target,
                                                    home: NSHomeDirectory()) {
                // A trusted, validly signed program reading credential files (its own config, an
                // SDK's cache) is not theft; a swapped or modified binary is not trusted. An interpreter's signature
                // says nothing about its script: Apple's Python runs a stealer from Downloads too.
                out.append((.credential, "accessed \(e.target)"))
            } else if writes, !sealedActor, Self.inZone(e.target, Self.userDropZones) {
                out.append((.drop, "wrote \(Self.base(e.target))"))
            }
        case .net:
            // Inferred connections with an unknown destination ("?:?") are not evidence of anything public.
            guard !sealedActor || SignatureBuilder.isLolbin(e.proc), !e.target.hasPrefix("?") else { break }
            let host = e.remoteHost ?? e.target
            let bucket = SignatureBuilder.hostBucket(host)
            if !["loopback", "lan", "link-local", "multicast", "any", "cgnat"].contains(bucket) {
                out.append((.network, "connected to \(e.host.isEmpty ? e.target : "\(e.host):\(e.remotePort)")"))
            }
            if !e.newDomain.isEmpty, !StoryEvidence.isBrowser(e.proc) {
                out.append((.newDomain, "first contact with \(e.newDomain)"))
            }
            if !e.beacon.isEmpty {
                out.append((.beaconing, "contacts \(BeaconDetector.destination(e)) \(e.beacon)"))
            }
            if e.rawIP {
                out.append((.rawIP, "raw IP \(e.target) without a DNS lookup"))
            }
        }
        return out
    }

    // MARK: Files handed between trees

    private func rememberWrite(_ e: ActivityEvent) {
        guard Self.inZone(e.target, Self.dropZones), !SignatureBuilder.isSealedSystem(e.proc) else { return }
        files[e.target] = (clock, StoryStep(e, stage: .drop, note: "\(e.name) wrote \(Self.base(e.target))", date: clock))
        if files.count > 6000 {   // trim to the newest 4000 in one pass
            let keep = files.sorted { $0.value.date > $1.value.date }.prefix(4000)
            files = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
    }

    /// An earlier `xattr -d com.apple.quarantine X` (any tree) for the file/app this exec runs.
    private func linkedUnquarantine(for e: ActivityEvent) -> StoryStep? {
        guard e.kind == .exec, Self.inZone(e.target, Self.dropZones) else { return nil }
        let anchor = e.target.components(separatedBy: ".app/").first.map { $0 + ".app" } ?? e.target
        return unquarantines.last { clock.timeIntervalSince($0.date) < fileMemory
                                    && ($0.args.contains(anchor) || $0.args.contains(e.target)) }
    }

    /// The write behind this exec (or behind a path in its arguments, e.g. xattr/chmod on it).
    private func linkedWrite(for e: ActivityEvent) -> StoryStep? {
        guard e.kind == .exec else { return nil }
        let now = clock
        if let f = files[e.target], now.timeIntervalSince(f.date) < fileMemory { return f.step }
        // Browsers write "x.crdownload"/"x.download"/"x.part" and rename it, so the final file is
        // never opened for writing: link the newest such write in the same folder (or bundle's folder).
        let folder = ((e.target.components(separatedBy: ".app/").first.map { $0 + ".app" } ?? e.target)
                      as NSString).deletingLastPathComponent
        if Self.inZone(e.target, Self.userDropZones),
           let f = files.filter({ (k, v) in now.timeIntervalSince(v.date) < fileMemory
                                  && (k as NSString).deletingLastPathComponent == folder
                                  && Self.downloadTemp.contains((k as NSString).pathExtension.lowercased()) })
                        .max(by: { $0.value.date < $1.value.date }) {
            return f.value.step
        }
        guard !e.args.isEmpty else { return nil }
        for (path, f) in files where now.timeIntervalSince(f.date) < fileMemory {
            // App bundles: the file written may be inside "X.app/…" while args name "X.app".
            let anchor = path.components(separatedBy: ".app/").first.map { $0 + ".app" } ?? path
            let named = e.args.contains(path) ? path : anchor != path && e.args.contains(anchor) ? anchor : nil
            if let named, StoryEvidence.runs(named, name: Self.base(e.target).lowercased(), args: e.args) { return f.step }
        }
        return nil
    }

    // MARK: Process tree

    private struct Root { var pid: Int; var originName: String; var originPath: String; var origin: StoryOrigin }

    private func node(_ pid: Int) -> Proc? {
        if let p = procs[pid] { return p }
        guard liveLookups else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard pid > 0, proc_pidinfo(Int32(pid), PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        var buf = [CChar](repeating: 0, count: 4096)
        let n = proc_pidpath(Int32(pid), &buf, UInt32(buf.count))
        let p = Proc(ppid: Int(info.pbi_ppid), path: n > 0 ? String(cBuffer: buf) : "", seen: Date(),
                     start: Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec)))
        procs[pid] = p
        return p
    }

    /// A program reading its own keychain item (gh reading "gh:github.com", claude reading
    /// "Claude Code-credentials") is using its own login, not stealing one. Never for browser and
    /// app "Safe Storage" keys (what stealers want), dumps, or programs in Downloads/temp folders.
    static func readsOwnKeychainItem(args: String, parent: String) -> Bool {
        // Claude Code's binary is named after its version (…/claude/versions/2.1.316).
        let program = parent.contains("/claude/versions/") ? "claude" : base(parent).lowercased()
        let temp = parent.hasPrefix("/tmp/") || parent.hasPrefix("/private/tmp/") || parent.contains("/var/folders/")
        guard program.count >= 2, !temp, !inZone(parent, userDropZones),
              !args.contains("dump-keychain"), !args.lowercased().contains("safe storage") else { return false }
        let range = NSRange(args.startIndex..., in: args)
        let names = keychainItemName.matches(in: args, range: range).compactMap { m -> String? in
            (1...3).lazy.compactMap { Range(m.range(at: $0), in: args).map { String(args[$0]) } }.first
        }
        guard !names.isEmpty else { return false }
        return names.allSatisfy { name in
            name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { $0 == program }
        }
    }

    /// The item named by `-s` (service) or `-l` (label): quoted or a bare word.
    private static let keychainItemName = try! NSRegularExpression(
        pattern: #"(?:^|\s)-[sl]\s+(?:'([^']*)'|"([^"]*)"|([^\s'"]+))"#)

    private static func isShell(_ path: String) -> Bool {
        ["sh", "bash", "zsh", "dash", "ksh", "tcsh", "csh", "fish", "nu", "elvish"].contains(base(path))
    }

    private func isSessionStarter(_ path: String) -> Bool {
        ["login", "sshd", "sshd-session", "tmux", "screen", "launchd"].contains(Self.base(path)) || isAgent(path)
            || SignatureBuilder.shellHosts.contains { path.contains($0) }
    }

    /// Walks up until the parent is a long-lived host: launchd, a GUI app's main binary, or the
    /// interactive shell of a terminal. That child is the root, so each app action or each typed
    /// command forms its own tree, while an app's helpers and their children stay together.
    private func rootOf(_ pid: Int) -> Root {
        var current = pid
        var developer = false
        for _ in 0..<16 {
            guard let me = node(current) else { break }
            guard me.ppid > 1, let parent = node(me.ppid) else {
                let isApp = me.path.contains(".app/Contents/MacOS/")
                let name = isApp ? (me.path.components(separatedBy: ".app/").first.map { Self.base($0) } ?? "")
                                 : Self.base(me.path)
                return Root(pid: current, originName: name.isEmpty ? "launchd" : name, originPath: me.path,
                            origin: developer ? .developer : isApp ? .app : .background)
            }
            if isSessionStarter(parent.path) { developer = developer || !parent.path.hasSuffix("launchd") }
            let parentIsApp = parent.path.contains(".app/Contents/MacOS/")
            let parentIsInteractiveShell = Self.isShell(parent.path)
                && isInteractive(parent, under: node(parent.ppid)?.path ?? "")
            if parentIsApp || parentIsInteractiveShell || isSessionStarter(parent.path) {
                let dev = developer || parentIsInteractiveShell || isAgent(parent.path)
                    || SignatureBuilder.shellHosts.contains { parent.path.contains($0) }
                let name = parentIsApp
                    ? (parent.path.components(separatedBy: ".app/").first.map { Self.base($0) } ?? Self.base(parent.path))
                    : Self.base(parent.path)
                return Root(pid: current, originName: name, originPath: parent.path,
                            origin: dev ? .developer : parentIsApp ? .app : .background)
            }
            current = me.ppid
        }
        return Root(pid: current, originName: "?", originPath: "", origin: .background)
    }

    // MARK: Actions

    func dismiss(_ id: UUID) {
        update(id) { $0.dismissed = true }
    }

    /// Never alert again for this origin + set of stages.
    func ignoreAlways(_ id: UUID) {
        guard let s = stories.first(where: { $0.id == id }) else { return }
        ignored.insert(s.signature)
        if persistent { let list = ignored.sorted(); SealedPreferences.shared.update { $0.ignoredStories = list } }
        stories.removeAll { $0.id == id }
        working[id] = nil
        linkable.removeAll { $0.story == id }
        dirty = true; revision += 1
    }

    /// A story of one step that isn't a process tree's (the network map's): fired at once, unless you ignored the
    /// same one (same origin and stage) before.
    /// `kind` `.file`: a file's story (a malicious package in a lockfile), its origin a project rather than a device.
    /// False when you ignored the same one: nothing was raised.
    @discardableResult
    func raise(_ stage: StoryStage, origin: String, note: String, target: String, severity: SignatureStatus = .suspicious,
               kind: EventKind = .net, at date: Date = Date(), by doer: Doer = Doer()) -> Bool {
        let event = ActivityEvent(kind: kind, time: Agent.nowHMS(), pid: doer.pid, ppid: doer.ppid, name: origin, proc: doer.program,
                                  target: target, extra: kind == .net ? "TCP" : "", parent: "", host: "", hostSource: "", args: doer.args)
        var story = Story(rootPid: doer.pid, originName: origin, originPath: (kind == .net ? "network:" : "project:") + origin,
                          origin: .background,
                          steps: [StoryStep(event, stage: stage, note: note, date: date)], firstSeen: date, lastSeen: date)
        guard !ignored.contains(story.signature), !exceptions.contains(StoryEvidence.exceptionKey(story.steps[0])) else { return false }
        story.fired = true
        story.severity = severity
        if stage == .installScript, join(story) { return true }
        stories.insert(story, at: 0)
        if persistent { AlertSound.play("Funk") }
        onFired?(story)
        dirty = true; revision += 1
        return true
    }

    /// One package doing several things it may not (read two files, reach two servers) is one story, not one each. It
    /// alerts again only when it turns out worse than first told.
    private func join(_ story: Story) -> Bool {
        guard let i = stories.firstIndex(where: {
            !$0.dismissed && $0.originPath == story.originPath && $0.stages == story.stages
                && story.firstSeen.timeIntervalSince($0.lastSeen) < window
        }) else { return false }
        stories[i].steps = Array((stories[i].steps + story.steps).suffix(60))
        stories[i].lastSeen = max(stories[i].lastSeen, story.lastSeen)
        if story.severity == .dangerous, stories[i].severity != .dangerous {
            stories[i].severity = .dangerous
            if persistent { AlertSound.play("Funk") }
            onFired?(stories[i])
        }
        dirty = true; revision += 1
        return true
    }

    /// The process behind a raised story, when the collector named it: its launch chain is then in the story.
    /// The parent stays out of the step (it is part of what an exception matches).
    struct Doer {
        var pid = 0, ppid = 0
        var program = "", args = ""
    }

    /// The open story about a device on the network (a port scan, a new or untrusted device reaching this Mac), by
    /// any of its addresses: nil once you deleted or dismissed it, so nothing links to a story that isn't there.
    nonisolated static func networkStory(about ips: [String], in stories: [Story]) -> Story? {
        let ips = Set(ips.filter { !$0.isEmpty })
        guard !ips.isEmpty else { return nil }
        return stories.first { story in
            guard !story.dismissed, story.originPath.hasPrefix("network:") else { return false }
            return story.steps.contains { step in
                let target = step.event.target
                return ips.contains(target) || ips.contains { target.hasPrefix($0 + ":") }
            }
        }
    }

    /// Gone for good: the chain it was following is forgotten too, so its next step can't bring the story back.
    func delete(_ id: UUID) {
        stories.removeAll { $0.id == id }
        working[id] = nil
        linkable.removeAll { $0.story == id }
        dirty = true; revision += 1
    }

    /// Those chains alert again from now. The revision tells the window: without it the button stayed, unchanged.
    func clearIgnored() {
        ignored.removeAll()
        exceptions.removeAll()
        if persistent { SealedPreferences.shared.update { $0.ignoredStories = nil; $0.storyExceptions = nil } }
        revision += 1
    }

    /// Muted chains and signs marked Not a Threat.
    var ignoredCount: Int { ignored.count + exceptions.count }
    /// Exact signs you said are not a threat (`StoryEvidence.exceptionKey`).
    var exceptions: Set<String>

    private func update(_ id: UUID, _ change: (inout Story) -> Void) {
        guard let i = stories.firstIndex(where: { $0.id == id }) else { return }
        change(&stories[i])
        if working[id] != nil { change(&working[id]!) }
        dirty = true; revision += 1
    }

    // MARK: Upkeep and persistence

    /// `now`: the replay's clock (`--story-replay`), so its open chains are dropped as they would have been live.
    func maintain(now: Date = Date()) {
        working = working.filter { now.timeIntervalSince($0.value.lastSeen) < window }
        linkable.removeAll { now.timeIntervalSince($0.step.date) > Self.untrustedProgramWindow }
        files = files.filter { now.timeIntervalSince($0.value.date) < fileMemory }
        if procs.count > 20_000 { procs = procs.filter { now.timeIntervalSince($0.value.seen) < 3600 } }
        if stories.count > 300 { stories.removeLast(stories.count - 300) }
        save()
    }

    private func load() {
        guard let data = Vault.shared.read(fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let saved = (try? decoder.decode([Story].self, from: data)) ?? []
        stories = Self.withoutPlatformMatches(saved)
        if stories.count != saved.count || zip(stories, saved).contains(where: { $0.steps.count != $1.steps.count }) {
            dirty = true
            save()
        }
    }

    /// The lists were loaded: a threat-list step whose destination no list names any more is marked, once. The story
    /// keeps its severity (risk never goes down by itself): it says the list withdrew it, and you dismiss it. `listed`
    /// is nil when the lists aren't loaded, which says nothing.
    func markDelisted(now: Date = Date(), listed: (String) -> Bool?) {
        var changed = false
        for i in stories.indices {
            for j in stories[i].steps.indices {
                let s = stories[i].steps[j]
                guard s.stage == .knownBad || s.stage == .listed, s.delisted == nil, s.kind == .net else { continue }
                let dest = StoryEvidence.listedDestination(s)
                guard !dest.isEmpty, listed(dest) == false else { continue }
                stories[i].steps[j].delisted = now
                changed = true
            }
        }
        if changed { dirty = true; save() }
    }

    func save() {
        guard dirty, persistent else { return }
        dirty = false
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(stories) { try? Vault.shared.write(data, to: fileURL) }
    }

    /// "40s ago", "12 min ago", "5 h ago", "3 days ago": a list updated last week read as "10080 min ago".
    nonisolated static func ago(_ date: Date, now: Date = Date()) -> String {
        let s = max(0, Int(now.timeIntervalSince(date)))
        switch s {
        case ..<60: return "\(s)s ago"
        case ..<3600: return "\(s / 60) min ago"
        case ..<86400: return "\(s / 3600) h ago"
        default: return s < 2 * 86400 ? "1 day ago" : "\(s / 86400) days ago"
        }
    }
}
