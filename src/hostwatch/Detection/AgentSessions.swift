import Combine
import Darwin
import Foundation

// CodingAgent sessions: one Claude Code (or Cursor agent, Codex, Gemini CLI) process and everything its process tree
// does. An event gets its session by lineage when it arrives (a child that daemonizes and is reparented to launchd
// keeps its session), so the Events list can show one session's activity, the Patterns tab the patterns it
// produced, and the MCP server can list sessions for Claude to audit its own footprint.

/// A coding agent Hostwatch recognises by its executable.
enum CodingAgent: String, Codable, CaseIterable {
    case claude, cursor, codex, gemini

    var title: String {
        switch self {
        case .claude: "Claude Code"
        case .cursor: "Cursor agent"
        case .codex: "Codex"
        case .gemini: "Gemini CLI"
        }
    }

    var short: String {
        switch self {
        case .claude: "Claude"
        case .cursor: "Cursor"
        case .codex: "Codex"
        case .gemini: "Gemini"
        }
    }

    /// An agent's helper process (Claude Code's pty host and spare daemons): not a session of its own.
    static func isHelper(args: String) -> Bool {
        ["bg-pty-host", "bg-spare", "--bg-daemon", "--chrome-native-host", "bridge-spawn", "--daemon"].contains { args.contains($0) }
    }

    /// The project a working directory names: its folder, unless it's the home folder itself (an agent started
    /// from a daemon, not from a project).
    static func project(ofCwd cwd: String) -> String {
        cwd.isEmpty || cwd == AppPaths.userHome ? "" : (cwd as NSString).lastPathComponent
    }

    /// The agent an executable is, or nil.
    static func of(_ path: String) -> CodingAgent? {
        if path.contains("/.local/share/claude/versions/") || path.contains("/@anthropic-ai/claude-code/") { return .claude }
        if path.contains("/cursor-agent/versions/") { return .cursor }
        switch (path as NSString).lastPathComponent {
        case "claude": return .claude
        case "cursor-agent": return .cursor
        case "codex": return .codex
        case "gemini": return .gemini
        default: return nil
        }
    }
}

/// One session: the agent's process and its tree.
struct AgentSession: Identifiable, Codable, Equatable {
    var id: Int                     // the agent process's pid
    var agent: CodingAgent
    var started: Date
    var ended: Date?
    var lastSeen: Date
    /// The project: the working directory's name ("ProcessHUD"), or "" until known.
    var project = ""
    var cwd = ""
    /// Claude Code's own session id (from the guard hook), when known.
    var sessionID = ""
    /// The session's topic, as Claude Code titles it ("Pattern classifier noise reduction"), when known.
    var title = ""
    /// The first prompt (what `claude --resume` shows when there's no title yet) and the git branch, when known.
    var firstPrompt = ""
    var branch = ""
    var events = 0
    var launches = 0
    var files = 0
    var connections = 0
    /// Patterns first seen in this session.
    var newPatterns = 0
    var pids: Set<Int>
    /// Every pattern key seen in it (the Patterns tab's scope).
    var keys: Set<String> = []
    /// Domains (or hosts) its tree connected to (the Network tab's tag).
    var destinations: Set<String> = []
    /// What needs a look, each thing once (`AgentFindings`), and the open stories its processes are in. Optional: older
    /// saved lists lack them.
    var findings: [AgentFinding]?
    var storyIDs: [UUID]?
    /// The count on the switch, the sidebar and the overview: what the session's list shows.
    var warnings: Int { (findings?.count ?? 0) + (storyIDs?.count ?? 0) }
    /// Earlier processes of the same conversation (a front end restarts `claude --resume <id>`): their events are this
    /// session's. Optional, as are the fields below: older saved lists lack them.
    var formerIDs: [Int]?
    /// A one-off run (`claude -p`): shown only once it runs something.
    var oneShot: Bool?
    /// The repository the folder is in, when its name differs from the folder's (a worktree, a subfolder).
    var repo: String?
    /// That repository's main folder, shared by its worktrees, as first seen: the agent could rewrite `.git` to name
    /// another, so it never changes while the session runs.
    var root: String?
    /// What you asked last: what the session is about now.
    var lastPrompt: String?
    /// When it last did work: started a process or touched a file. Connections don't count: an idle agent keeps its
    /// connection to its server alive.
    var lastWork: Date?

    var isLive: Bool { ended == nil }
    /// The project folder, for what is kept per project (what is fine, the limits): worktrees share it.
    var projectRoot: String { root ?? cwd }
    /// Where it works: "ProcessHUD › brant" for a worktree, else the folder ("ProcessHUD").
    var place: String {
        guard let repo, !repo.isEmpty, repo != project else { return project }
        return project.isEmpty ? repo : "\(repo) › \(project)"
    }
    /// Working: did something in the last `idleAfter` seconds. Idle: running, waiting (for you, most often).
    enum Activity: Equatable { case working, idle(since: Date), ended }
    static let idleAfter: TimeInterval = 20

    func activity(now: Date = Date()) -> Activity {
        guard isLive else { return .ended }
        let last = lastWork ?? started
        return now.timeIntervalSince(last) < Self.idleAfter ? .working : .idle(since: last)
    }

    /// Whether an event with this session id is this session's (its own, or an earlier process of it).
    func owns(_ id: Int) -> Bool { id == self.id || formerIDs?.contains(id) == true }
    /// The topic, as `claude --resume` lists it: the title, else the first prompt, else the project, else where and
    /// when it started ("Claude in ~, 16:24").
    var topic: String {
        if !title.isEmpty { return title }
        if !firstPrompt.isEmpty { return firstPrompt }
        if !place.isEmpty { return place }
        let where_ = cwd.isEmpty ? "pid \(id)" : cwd == AppPaths.userHome ? "in ~" : "in \((cwd as NSString).lastPathComponent)"
        return "\(agent.short) \(where_), \(started.formatted(date: .omitted, time: .shortened))"
    }

    /// "Claude · ProcessHUD · Pattern classifier noise reduction".
    var name: String {
        (place.isEmpty ? "\(agent.short) · pid \(id)" : "\(agent.short) · \(place)") + (title.isEmpty && firstPrompt.isEmpty ? "" : " · \(topic)")
    }
    var duration: TimeInterval { (ended ?? lastSeen).timeIntervalSince(started) }
}

@MainActor
final class AgentSessions: ObservableObject {
    /// Live sessions, and ended ones for a while (newest first): what views see. A snapshot of `store`, taken at
    /// once when a session starts, ends or is named, and at most once a second for the counts every event moves
    /// (publishing those as they came re-rendered the window per event).
    @Published private(set) var sessions: [AgentSession] = []
    /// The first look is done: the process list read and each agent's transcript looked up. Until then an empty strip
    /// means "still looking", not "none running" (agents already running when Hostwatch starts come with that list).
    @Published private(set) var looked = false
    private var sawProcessList = false
    private(set) var store: [AgentSession] = []
    private var publishScheduled = false
    /// Ended sessions stay listed this long.
    static let keepEnded: TimeInterval = 30 * 60

    private var parentOf: [Int: Int] = [:]          // pid -> ppid, from process starts and process lists
    private var sessionOf: [Int: Int] = [:]         // pid -> session id (the agent's pid)
    private var index: [Int: Int] = [:]             // session id -> position in `sessions`
    /// When each process of a running session started: with the pid, which process it is (Pause and Stop).
    private var startOf: [Int: Double] = [:]
    /// Each session's written files since Hostwatch saw it: longer than the events list remembers.
    private(set) var writes: [Int: [String: AgentWrite]] = [:]
    /// What each session's commands did so far, to judge the next one by (`AgentSessions+Findings`).
    var chains: [Int: AgentChain] = [:]
    private let fileURL: URL?
    private var saveScheduled = false
    /// Whether a process is alive (tests pretend).
    var isAlive: (Int) -> Bool = { pid in kill(pid_t(pid), 0) == 0 || errno == EPERM }
    /// A live process's working directory (tests pretend).
    var workingDirectory: (Int) -> String? = AgentSessions.cwd(of:)
    var now: () -> Date = { Date() }

    /// `fileURL`: where the list is saved for the MCP server (nil: not saved, e.g. tests).
    nonisolated init(fileURL: URL? = AppPaths.support.appendingPathComponent("agent-sessions.json")) {
        self.fileURL = fileURL
        fineURL = fileURL?.deletingLastPathComponent().appendingPathComponent(AgentSessions.fineFile)
        fine = Self.readFine(fineURL)
    }
    /// What you called fine, per project (`AgentSessions+Findings`).
    var fine: AgentFineList
    let fineURL: URL?
    private var timer: Timer?
    private var lookingUp = false
    /// Session id -> the transcript it reads its topic from. A file belongs to one session: two Claude sessions in
    /// one folder used to pick the same file by start time and show the same topic.
    private var transcriptOf: [Int: String] = [:]
    /// A transcript's modification time when last read: read again only when it changes.
    private var readStamp: [Int: Date] = [:]
    /// Each Claude Code session's latest turn, from its transcript: working, or done and waiting for you.
    private(set) var turns: [Int: AgentBrief.Turn] = [:]
    /// An earlier process's session id -> the session that continues it, for lookups by an event's session id.
    private var successor: [Int: Int] = [:]
    /// A one-off shorter than this that started nothing leaves no session when it ends: a front end naming a chat.
    static let blip: TimeInterval = 30

    /// Every 10 s once there is something to follow: sessions whose agent exited end.
    private func startTimerIfNeeded() {
        guard timer == nil, fileURL != nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkEnded() }
        }
    }

    func session(_ id: Int) -> AgentSession? { index[successor[id] ?? id].map { store[$0] } }
    func session(forPid pid: Int) -> AgentSession? { sessionOf[pid].flatMap { session($0) } }
    /// The session a call belongs to before its event was recorded: by its process, else its parent's.
    func session(of e: ActivityEvent) -> AgentSession? { (root(of: e.pid) ?? root(of: e.ppid)).flatMap { session($0) } }

    /// The processes a session started, with their start times: those that left its tree are found by them.
    func started(by id: Int) -> [Int32: Double] {
        guard let s = session(id) else { return [:] }
        return Dictionary(uniqueKeysWithValues: s.pids.compactMap { pid in startOf[pid].map { (Int32(clamping: pid), $0) } })
    }

    /// Changes one session; views hear of it with the next batch.
    func edit(_ id: Int, _ change: (inout AgentSession) -> Void) {
        guard let i = index[successor[id] ?? id] else { return }
        var s = store[i]
        change(&s)
        guard s != store[i] else { return }
        store[i] = s
        publishSoon()
        scheduleSave()
    }

    /// The project folder became known: what was called fine there goes from the list.
    private func dropFine(_ i: Int) {
        let project = store[i].projectRoot
        store[i].findings?.removeAll { fine.has($0.id, project: project) }
    }
    var live: [AgentSession] { store.filter(\.isLive) }
    /// What the Agents strip shows: running sessions that are a conversation or did something.
    var shown: [AgentSession] { store.filter(isShown) }

    /// A running agent shows once it ran something or, for Claude Code, holds a transcript of its own. A Claude Code
    /// process that is neither is one of its helpers: a chip named after the folder came for a moment and went, next
    /// to the real session in that folder. A one-off (`claude -p`) shows only once it ran something.
    private func isShown(_ s: AgentSession) -> Bool {
        guard s.isLive else { return false }
        if s.pids.count > 1 { return true }
        if s.oneShot == true { return false }
        return s.agent != .claude || transcriptOf[s.id] != nil
    }

    /// The transcript a Claude Code session is following, or the one found for it (Events ▸ Agents ▸ Trace reads it).
    func transcriptPath(of s: AgentSession) -> String? {
        guard s.agent == .claude else { return nil }
        return transcriptOf[s.id] ?? Self.transcriptPath(cwd: s.cwd, started: s.started, sessionID: s.sessionID,
                                                         taken: Set(transcriptOf.filter { $0.key != s.id }.values))
    }

    /// Records an event; returns the session it belongs to, if any.
    @discardableResult
    func observe(_ e: ActivityEvent) -> Int? {
        let at = e.ts > 0 ? Date(timeIntervalSince1970: e.ts) : now()
        var id: Int?
        if e.kind == .exec {
            parentOf[e.pid] = e.ppid
            if let agent = CodingAgent.of(e.target), root(of: e.ppid) == nil, !CodingAgent.isHelper(args: e.args) {
                // A new agent, unless one agent runs another (a sub-agent): then it's part of the outer session.
                add(Self.make(pid: e.pid, agent: agent, started: at, lastSeen: at, cwd: workingDirectory(e.pid) ?? "", args: e.args))
                id = e.pid
            } else {
                id = root(of: e.ppid)
                if let id {
                    sessionOf[e.pid] = id
                    startOf[e.pid] = e.pstart > 0 ? e.pstart : e.ts
                }
            }
        } else {
            // A shell opens `> file` in a fork that has started nothing yet: its parent is all that is known of it.
            if parentOf[e.pid] == nil, e.ppid > 1 { parentOf[e.pid] = e.ppid }
            id = root(of: e.pid)
        }
        guard let id, let i = index[id] else { return nil }
        var s = store[i]
        s.lastSeen = max(s.lastSeen, at)
        s.events += 1
        switch e.kind {
        case .exec: s.launches += 1; s.pids.insert(e.pid); s.lastWork = max(s.lastWork ?? at, at)
        case .file:
            s.files += 1; s.lastWork = max(s.lastWork ?? at, at)
            AgentWrite.add(e, to: &writes[id, default: [:]])
        case .net:
            s.connections += 1
            let host = e.host.isEmpty ? String(e.target.split(separator: ":").first ?? "") : e.host
            if let d = DomainRegistry.registrable(host) ?? (host.isEmpty ? nil : host.lowercased()) { s.destinations.insert(d) }
        }
        if !e.signatureKey.isEmpty { s.keys.insert(e.signatureKey) }
        if e.isFirst { s.newPatterns += 1 }
        store[i] = s
        publishSoon()
        scheduleSave()
        return id
    }

    /// The process list (once a minute, or every few seconds while Running Now is open): lineage for processes whose
    /// start Hostwatch didn't see, and agents that were already running when it started.
    func learn(_ list: [RunningProcessInfo]) {
        for p in list where parentOf[p.pid] == nil { parentOf[p.pid] = p.ppid }
        for p in list where CodingAgent.of(p.path) != nil && sessionOf[p.pid] == nil && root(of: p.ppid) == nil
                && !CodingAgent.isHelper(args: p.args) {
            let at = p.start > 0 ? Date(timeIntervalSince1970: p.start) : now()
            add(Self.make(pid: p.pid, agent: CodingAgent.of(p.path)!, started: at, lastSeen: now(),
                          cwd: workingDirectory(p.pid) ?? "", args: p.args))
        }
        sawProcessList = true
        checkEnded()
        if !lookingUp { doneLooking() }                     // nothing to look up: done now, else when it ends
    }

    /// The first look is over (or given up on: no process list came).
    func doneLooking() {
        if !looked { looked = true }
    }

    /// The guard hook saw a tool call: the agent's pid (found by the hook), Claude Code's session id and the
    /// working directory name the session.
    func learn(hookAgentPid pid: Int, sessionID: String, cwd: String, transcript: String = "") {
        guard pid > 0 else { return }
        if index[pid] == nil, isAlive(pid) {
            add(AgentSession(id: pid, agent: .claude, started: now(), lastSeen: now(), pids: [pid]))
        }
        guard let at = index[pid] else { return }
        if !sessionID.isEmpty { store[at].sessionID = sessionID }
        if !cwd.isEmpty { store[at].cwd = cwd; store[at].project = CodingAgent.project(ofCwd: cwd) }
        foldEarlier(into: pid)                      // the id may show this is an earlier session's next process
        guard let i = index[pid] else { return }
        var s = store[i]
        // The hook names the transcript itself: it replaces a guess, this session's or another's.
        if !transcript.isEmpty, transcriptOf[pid] != transcript, claim(transcript, for: pid, sure: true) { s = store[i] }
        // The title appears after a few turns: read at once while it's missing, the 10 s look-up follows it after.
        if s.title.isEmpty, !transcript.isEmpty, let facts = Self.facts(inTranscript: transcript) { Self.apply(facts, to: &s) }
        s.lastSeen = now()
        store[i] = s
        publish()
        scheduleSave()
    }

    /// Every 10 s (the app's timer): sessions whose agent process is gone end, one-offs that did nothing go, old ended
    /// ones drop off, and running ones read their transcript and checkout again.
    func checkEnded() {
        lookUpTranscripts()
        var changed = false
        for i in store.indices where store[i].ended == nil && !isAlive(store[i].id) {
            store[i].ended = now(); changed = true
            for pid in store[i].pids { sessionOf[pid] = nil; startOf[pid] = nil }
        }
        // A one-off that started nothing (a front end naming a chat) leaves nothing behind: kept, it was a chip that
        // came and went and a session in the MCP list.
        let blips = Set(store.filter { s in
            s.oneShot == true && s.pids.count <= 1 && s.ended.map { $0.timeIntervalSince(s.started) < Self.blip } == true
        }.map(\.id))
        if !blips.isEmpty {
            store.removeAll { blips.contains($0.id) }
            for id in blips { transcriptOf[id] = nil; readStamp[id] = nil; turns[id] = nil }
            changed = true
        }
        let cutoff = now().addingTimeInterval(-Self.keepEnded)
        if store.contains(where: { ($0.ended ?? .distantFuture) < cutoff }) {
            store.removeAll { ($0.ended ?? .distantFuture) < cutoff }
            let kept = Set(store.map(\.id))
            transcriptOf = transcriptOf.filter { kept.contains($0.key) }
            readStamp = readStamp.filter { kept.contains($0.key) }
            turns = turns.filter { kept.contains($0.key) }
            successor = successor.filter { kept.contains($0.value) }
            writes = writes.filter { kept.contains($0.key) }
            chains = chains.filter { kept.contains($0.key) }
            changed = true
        }
        if changed { reindex(); publish(); scheduleSave() }
    }

    /// Every 10 s, in the background, for each running session: its git checkout (repository and branch), and for
    /// Claude Code its transcript, read again only when the file changed. The title and last prompt move as a session
    /// goes on: read once, a long session kept the name of its first task. A folder listing and a file per session
    /// every 10 s took up to 100 ms of the main thread (a recorded trace), hence off it.
    private func lookUpTranscripts() {
        // Sessions whose id is known go first (their file is certain), then oldest first: an older session's file
        // was created earlier, so it takes that one and the newer session the next. A one-off guesses no file.
        let wanted = store.filter { $0.ended == nil && !($0.oneShot == true && $0.sessionID.isEmpty) }
            .sorted { ($0.sessionID.isEmpty ? 1 : 0, $0.started) < ($1.sessionID.isEmpty ? 1 : 0, $1.started) }
            .map { Want(id: $0.id, claude: $0.agent == .claude, cwd: $0.cwd, started: $0.started, sessionID: $0.sessionID,
                        known: transcriptOf[$0.id], stamp: readStamp[$0.id]) }
        guard !wanted.isEmpty, !lookingUp else { return }
        lookingUp = true
        let claimed = Set(transcriptOf.values)
        Task {
            let found = await Task.detached(priority: .utility) {
                var taken = claimed
                return wanted.map { w -> Found in
                    var f = Found(id: w.id, checkout: Self.checkout(of: w.cwd))
                    guard w.claude, let path = w.known ?? Self.transcriptPath(cwd: w.cwd, started: w.started,
                                                                              sessionID: w.sessionID, taken: taken)
                    else { return f }
                    taken.insert(path)
                    f.path = path
                    f.sure = Self.isOwn(path, sessionID: w.sessionID)
                    let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
                    if modified == nil || modified != w.stamp || w.known != path {
                        f.facts = Self.facts(inTranscript: path)
                        f.stamp = modified
                    }
                    return f
                }
            }.value
            lookingUp = false
            defer { if sawProcessList { doneLooking() } }
            var changed = false
            for f in found {
                guard let i = index[f.id] else { continue }
                let before = store[i]
                if let path = f.path, transcriptOf[f.id] != path, !claim(path, for: f.id, sure: f.sure) {
                    // Another session holds it: nothing read there is this one's.
                } else if let facts = f.facts {
                    Self.apply(facts, to: &store[i])
                    readStamp[f.id] = f.stamp
                    if let turn = facts.turn, learn(turn, of: store[i]) { changed = true }
                }
                if let c = f.checkout {
                    store[i].repo = c.repo == store[i].project ? nil : c.repo
                    if store[i].root == nil { store[i].root = c.root; dropFine(i) }
                    if let b = c.branch { store[i].branch = b }
                }
                if store[i] != before { changed = true }
            }
            if changed { publish(); scheduleSave() }
        }
    }

    /// Keeps a session's turn. A long one's prompt may lie before the part that is read: known from before, it stands.
    @discardableResult
    func learn(_ turn: AgentBrief.Turn, of s: AgentSession) -> Bool {
        let was = turns[s.id]
        var turn = turn
        if turn.start == nil, let was, was.end == nil || was.end == turn.end { turn.start = was.start }
        guard turn != was else { return false }
        turns[s.id] = turn
        return true
    }

    private struct Want: Sendable {
        var id: Int; var claude: Bool; var cwd: String; var started: Date; var sessionID: String
        var known: String?; var stamp: Date?
    }

    private struct Found: Sendable {
        var id: Int
        var checkout: Checkout?
        var path: String?
        var sure = false
        var facts: TranscriptFacts?
        var stamp: Date?
    }

    /// What a transcript says, onto the session: its latest title and last prompt replace the old ones, the first
    /// prompt and branch fill in only what is missing (the checkout's branch is fresher).
    static func apply(_ f: TranscriptFacts, to s: inout AgentSession) {
        if let t = f.title { s.title = t }
        if s.firstPrompt.isEmpty, let p = f.firstPrompt { s.firstPrompt = p }
        if s.branch.isEmpty, let b = f.branch { s.branch = b }
        if let l = f.lastPrompt { s.lastPrompt = l }
    }

    /// A new session from what the process says: its folder and, for Claude Code, the session id on its command line.
    static func make(pid: Int, agent: CodingAgent, started: Date, lastSeen: Date, cwd: String, args: String) -> AgentSession {
        var s = AgentSession(id: pid, agent: agent, started: started, lastSeen: lastSeen,
                             project: CodingAgent.project(ofCwd: cwd), cwd: cwd, pids: [pid])
        if agent == .claude, let id = sessionID(inArgs: args) { s.sessionID = id }
        if isOneShot(args: args) { s.oneShot = true }
        return s
    }

    /// A conversation is one session however many processes it takes: a front end (Orca, an IDE) starts a new
    /// `claude --resume <id>` for the same chat, and each was a session of its own, so the strip lost the one you
    /// were reading, showed it twice while the old process exited, and named the new one from scratch. Earlier
    /// sessions with this one's Claude session id fold into it: their counts, processes, names and events (by
    /// `formerIDs`), and lookups by their ids land here.
    @discardableResult
    private func foldEarlier(into id: Int) -> Bool {
        guard let i = index[id], !store[i].sessionID.isEmpty else { return false }
        let earlier = store.filter { $0.id != id && $0.sessionID == store[i].sessionID && $0.agent == store[i].agent }
        guard !earlier.isEmpty else { return false }
        var s = store[i]
        for o in earlier {
            s.started = min(s.started, o.started)
            s.lastSeen = max(s.lastSeen, o.lastSeen)
            if let w = o.lastWork { s.lastWork = max(s.lastWork ?? w, w) }
            s.events += o.events; s.launches += o.launches; s.files += o.files; s.connections += o.connections
            s.newPatterns += o.newPatterns
            for f in o.findings ?? [] { AgentFindings.add(f, to: &s.findings.orEmpty) }
            if let ids = o.storyIDs { s.storyIDs = Array(Set((s.storyIDs ?? []) + ids)) }
            if s.root == nil { s.root = o.root }
            s.pids.formUnion(o.pids); s.keys.formUnion(o.keys); s.destinations.formUnion(o.destinations)
            s.formerIDs = Array(Set((s.formerIDs ?? []) + [o.id] + (o.formerIDs ?? []))).sorted()
            if s.cwd.isEmpty { s.cwd = o.cwd; s.project = o.project }
            if s.title.isEmpty { s.title = o.title }
            if s.firstPrompt.isEmpty { s.firstPrompt = o.firstPrompt }
            if s.branch.isEmpty { s.branch = o.branch }
            if s.repo == nil { s.repo = o.repo }
            if s.lastPrompt == nil { s.lastPrompt = o.lastPrompt }
            if o.oneShot != true { s.oneShot = nil }
            successor[o.id] = id
            for (k, v) in successor where v == o.id { successor[k] = id }
            for (pid, v) in sessionOf where v == o.id { sessionOf[pid] = id }
            if transcriptOf[id] == nil { transcriptOf[id] = transcriptOf[o.id] }
            if turns[id] == nil { turns[id] = turns[o.id] }
            transcriptOf[o.id] = nil; readStamp[o.id] = nil; turns[o.id] = nil
            if var c = chains.removeValue(forKey: o.id) { c.join(id); chains[id] = c }
            if let old = writes.removeValue(forKey: o.id) { writes[id, default: [:]].merge(old) { new, _ in new } }
        }
        let gone = Set(earlier.map(\.id))
        store.removeAll { gone.contains($0.id) }
        reindex()
        store[index[id]!] = s
        return true
    }

    /// Gives `path` to session `id`. A guess takes only a file no other session holds. A sure claim (the hook named
    /// the file, or it is named after the session's id) takes it from a session that guessed it, and that session
    /// forgets the topic it read there and looks again. Either way, a session that had another file forgets its topic.
    @discardableResult
    private func claim(_ path: String, for id: Int, sure: Bool) -> Bool {
        let holders = transcriptOf.filter { $0.value == path && $0.key != id }.map(\.key)
        if !holders.isEmpty && !sure { return false }
        for other in holders { transcriptOf[other] = nil; forgetTopic(of: other) }
        if let old = transcriptOf[id], old != path { forgetTopic(of: id) }
        transcriptOf[id] = path
        return true
    }

    private func forgetTopic(of id: Int) {
        readStamp[id] = nil
        turns[id] = nil
        guard let i = index[id] else { return }
        store[i].title = ""; store[i].firstPrompt = ""; store[i].branch = ""; store[i].lastPrompt = nil
    }

    /// The session (if any) a destination belongs to: live ones first, then recent.
    func session(forDestination d: String) -> AgentSession? {
        store.first { $0.destinations.contains(d) }
    }

    /// Sessions in recorded events (Time Travel): replayed in time order, so lineage works as it did live. Ended at
    /// their last event; named from the saved list when the pid and start match, else by pid.
    nonisolated static func replay(_ events: [ActivityEvent], named: [AgentSession] = [], fine: AgentFineList = .init()) -> [AgentSession] {
        let engine = AgentSessions(fileURL: nil)
        return MainActor.assumeIsolated {
            engine.isAlive = { _ in true }
            engine.workingDirectory = { _ in nil }
            engine.fine = fine
            let sorted = events.sorted { $0.ts < $1.ts }
            for e in sorted {
                guard let id = engine.observe(e), let i = engine.index[id], engine.store[i].cwd.isEmpty,
                      let known = named.first(where: { $0.id == id && abs($0.started.timeIntervalSince(engine.store[i].started)) < 120 })
                else { var e = e; e.chain = engine.chain(e); engine.look(e); continue }
                engine.store[i].cwd = known.cwd; engine.store[i].root = known.root    // what is outside it needs the folder
                var marked = e
                marked.chain = engine.chain(e)
                engine.look(marked)
            }
            return engine.store.map { s in
                var c = s
                c.ended = s.lastSeen
                if let known = named.first(where: { $0.id == s.id && abs($0.started.timeIntervalSince(s.started)) < 120 }) {
                    c.project = known.project; c.cwd = known.cwd; c.sessionID = known.sessionID; c.title = known.title
                    c.firstPrompt = known.firstPrompt; c.branch = known.branch
                }
                return c
            }
        }
    }

    /// The session a pid belongs to, by lineage (its ancestors' sessions count too: a process started before
    /// Hostwatch saw it is still inside the tree).
    private func root(of pid: Int) -> Int? {
        var p = pid, hops = 0
        while p > 1, hops < 64 {
            if let id = sessionOf[p], let i = index[id], store[i].isLive { return id }
            if let i = index[p], store[i].isLive { return p }              // an ended one's pid may be reused
            guard let parent = parentOf[p] else { return nil }
            p = parent; hops += 1
        }
        return nil
    }

    private func add(_ s: AgentSession) {
        startTimerIfNeeded()
        // An id is a pid, and pids come back: a session that ended long ago (kept for the MCP server) can hold the
        // pid a new agent now has, and the process list can report an agent before its launch event does. Either
        // way there is one session per id: a live one stays as it is, an ended one gives way to the new one.
        if let old = index[s.id] {
            if store[old].isLive && store[old].agent == s.agent { sessionOf[s.id] = s.id; return }
            store.remove(at: old)
            writes[s.id] = nil
            chains[s.id] = nil
            transcriptOf[s.id] = nil
        }
        store.insert(s, at: 0)
        sessionOf[s.id] = s.id
        successor[s.id] = nil                       // a pid an earlier process had is this session's now
        reindex()
        foldEarlier(into: s.id)
        if s.agent == .claude, transcriptOf[s.id] == nil, !(s.oneShot == true && s.sessionID.isEmpty),
           let path = Self.transcriptPath(cwd: s.cwd, started: s.started, sessionID: s.sessionID, taken: Set(transcriptOf.values)),
           claim(path, for: s.id, sure: Self.isOwn(path, sessionID: s.sessionID)), let facts = Self.facts(inTranscript: path),
           let i = index[s.id] {
            Self.apply(facts, to: &store[i])
        }
        publish()
        scheduleSave()
    }

    private func reindex() {
        // Never trap on a duplicate (a saved file from an older version may hold one): the newest, first, wins.
        index = Dictionary(store.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func publish() { sessions = store }

    private func publishSoon() {
        guard !publishScheduled else { return }
        publishScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated { self?.publishScheduled = false; self?.publish() }
        }
    }

    // MARK: Saving (for the MCP server)

    private func scheduleSave() {
        guard fileURL != nil, !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            MainActor.assumeIsolated { self?.saveScheduled = false; self?.save() }
        }
    }

    func save(sync: Bool = false) {
        guard let fileURL else { return }
        let sessions = store
        DiskWriter.write(sync: sync) {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            if let data = try? encoder.encode(sessions) { try? Vault.shared.write(data, to: fileURL) }
        }
    }

    /// The saved list (the MCP server reads it while the app runs).
    nonisolated static func readSaved(from directory: URL) -> [AgentSession] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = Vault.shared.read(directory.appendingPathComponent("agent-sessions.json")) else { return [] }
        return (try? decoder.decode([AgentSession].self, from: data)) ?? []
    }
}

/// The Agents sidebar's sections: who needs you on top, then who works, then who waits, then (Time Travel) who ended.
/// Newest first in each, so a session holds its place until its state changes.
enum AgentSidebarSection: Int, CaseIterable, Sendable {
    case needsYou, working, waiting, ended

    var title: String {
        switch self {
        case .needsYou: "Needs You"
        case .working: "Working"
        case .waiting: "Waiting"
        case .ended: "Ended"
        }
    }

    static func of(_ s: AgentSession, working: (AgentSession) -> Bool) -> Self {
        s.warnings > 0 ? .needsYou : !s.isLive ? .ended : working(s) ? .working : .waiting
    }

    /// Only the sections that hold a session, in order.
    static func group(_ sessions: [AgentSession], working: (AgentSession) -> Bool) -> [(section: Self, sessions: [AgentSession])] {
        let newest = AgentSessionOrder.newest.sorted(sessions)
        let by = Dictionary(grouping: newest) { of($0, working: working) }
        return allCases.compactMap { c in by[c].map { (c, $0) } }
    }
}

/// An order for a list of sessions: the menu bar's agents go newest first, a session holds its place.
enum AgentSessionOrder: String, CaseIterable, Sendable {
    case newest, oldest, live, name

    var title: String {
        switch self {
        case .newest: "Newest First"
        case .oldest: "Oldest First"
        case .live: "Working First"
        case .name: "By Name"
        }
    }

    /// Ties go by process id: the order never flickers between two redraws.
    /// `working`: the sidebar lists only running agents, so what tells them apart is who works and who waits.
    func sorted(_ sessions: [AgentSession], working: (AgentSession) -> Bool = { $0.activity() == .working }) -> [AgentSession] {
        switch self {
        case .newest: sessions.sorted { ($0.started, $0.id) > ($1.started, $1.id) }
        case .oldest: sessions.sorted { ($0.started, $0.id) < ($1.started, $1.id) }
        case .live:
            sessions.map { (rank: !$0.isLive ? 0 : working($0) ? 2 : 1, s: $0) }
                .sorted { ($0.rank, $0.s.started, $0.s.id) > ($1.rank, $1.s.started, $1.s.id) }.map(\.s)
        case .name:
            sessions.sorted { a, b in
                let c = a.topic.localizedStandardCompare(b.topic)
                return c == .orderedSame ? a.id < b.id : c == .orderedAscending
            }
        }
    }
}
