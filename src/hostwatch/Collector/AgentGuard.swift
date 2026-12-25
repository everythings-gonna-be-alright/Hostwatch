import Foundation

// Protection with Endpoint Security (ADR 0011, 0018): launches and opens in protected places are held inside macOS
// before they happen, and allowed or denied. What the collector can settle alone (its own processes, other users',
// unprotected files, a place's expected programs and your blocks, programs you allowed or blocked, a reused answer)
// never waits for the app; the rest becomes a guard_ask the app answers from its rules or by asking you. Without the
// app, Strict blocks the rest and Ask lets it go on, noted for when the app is back (ADR 0029).

/// A held launch or file open, as the kernel reported it.
struct HoldRequest: Sendable {
    enum What: String, Sendable { case exec, open }
    var what: What
    var path: String            // the program: what is launched, or what opens the file
    var pid: Int
    var ppid: Int
    var parent = ""             // launches: the program that launched it
    var args = ""
    var cwd = ""                // launches of interpreters: the folder a relative script path is read against
    // Launches: the launching process exactly, by its audit token and its parent's. Its pid alone may still name an
    // earlier process in the lineage (a fork not learned yet), and who is behind it would be someone else's.
    var generation = 0
    var parentPid = 0, parentGeneration = 0
    var file = ""               // opens
    var mode = "r"
    var uid: uid_t
    var seconds: TimeInterval   // until macOS's deadline
    var installs: [InstallTarget] = []   // launches: the packages it installs or runs (read only while packages are guarded)
    var argv: [String] = []              // launches: the words, while packages are guarded (containment reads them)
    var managerPath = ""                 // launches: npm_execpath and NODE_OPTIONS, while packages are guarded
    var nodeOptions = ""
    var op: HoldOp = .open               // files: an open, or a link, clone, copy, move or swap (HoldFileOps)
    var other = ""                       // an operation's destination (a swap's second file)
    var otherMode = ""
    var asksOther = false                // the destination decides: the app is asked about it (HoldConfig.focused)
    var escapes = false                  // the file gets a name outside its protected place

    /// The same launch or open again: what an answer may be reused for (exact, so `curl a` never answers `curl b`).
    var key: String {
        what == .exec ? "x\0\(parent)\0\(path)\0\(args)" + (cwd.isEmpty ? "" : "\0\(cwd)")
            : "o\0\(path)\0\(file)\0\(mode)" + (op == .open ? "" : "\0\(op.rawValue)\0\(other)")
    }

    var fields: [(String, JValue)] {
        var f: [(String, JValue)] = [("what", .str(what.rawValue)), ("path", .str(path)), ("pid", .int(pid)),
                                     ("ppid", .int(ppid)), ("parent", .str(parent))]
        if what == .exec {
            f.append(("args", .str(args)))
            if !cwd.isEmpty { f.append(("cwd", .str(cwd))) }
            if generation > 0 { f.append(("gen", .int(generation))) }
            if parentPid > 0 { f += [("parent_pid", .int(parentPid)), ("parent_gen", .int(parentGeneration))] }
        } else { f += fileFields }
        return f
    }
}

/// A protected place as the app describes it (`ProtectionMonitor.collectorConfig`).
struct HoldPlace: Equatable, Sendable {
    var id: String
    var prefixes: [String]
    var owners: [String]        // program names (ssh) or paths (an app, a program you always allow)
    var blocked: [String]
    var writesOnly = false
    var names: [String] = []    // only these file names count (browser credential stores)
    /// Held only for the programs listed: a place one app's card names that General doesn't protect.
    var othersPass = false

    init(id: String, prefixes: [String], owners: [String] = [], blocked: [String] = [], writesOnly: Bool = false,
         names: [String] = [], othersPass: Bool = false) {
        self.id = id; self.prefixes = prefixes; self.owners = owners; self.blocked = blocked
        self.writesOnly = writesOnly; self.names = names; self.othersPass = othersPass
    }

    init?(_ d: [String: Any]) {
        guard let id = d["id"] as? String, let prefixes = d["prefixes"] as? [String], !prefixes.isEmpty else { return nil }
        self.init(id: id, prefixes: prefixes, owners: d["owners"] as? [String] ?? [], blocked: d["blocked"] as? [String] ?? [],
                  writesOnly: d["writesOnly"] as? Bool ?? false, names: d["names"] as? [String] ?? [],
                  othersPass: d["othersPass"] as? Bool ?? false)
    }

    /// How deep the place covers `path` (the length of the matching prefix), nil when it doesn't.
    func depth(_ path: String) -> Int? {
        prefixes.filter { path == $0 || path.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }.map(\.count).max()
    }

    /// A program named in `list`: a path (an app covers what's inside it, as `AccessRules.runs`), or the start of an
    /// executable's name (`SignatureBuilder.owners`: ssh covers ssh-agent).
    static func names(_ list: [String], _ program: String) -> Bool {
        let base = (program as NSString).lastPathComponent
        return list.contains { entry in
            entry.contains("/") ? program == entry || program.hasPrefix(entry.hasSuffix("/") ? entry : entry + "/")
                : !entry.isEmpty && base.hasPrefix(entry)
        }
    }
}

/// What the app asked the collector to enforce.
struct HoldConfig: Equatable, Sendable {
    var launches = false
    var files = false
    var places: [HoldPlace] = []
    var hostwatch = ""
    var strictLaunches = false
    var strictFiles = false
    /// Programs every launch pattern of yours allows or blocks, by path (`HoldPrograms`, compiled by the app).
    var allowPrograms: Set<String> = []
    var blockPrograms: Set<String> = []

    init(launches: Bool = false, files: Bool = false, places: [HoldPlace] = [], hostwatch: String = "",
         strictLaunches: Bool = false, strictFiles: Bool = false, allowPrograms: Set<String> = [], blockPrograms: Set<String> = []) {
        self.launches = launches; self.files = files; self.places = places; self.hostwatch = hostwatch
        self.strictLaunches = strictLaunches; self.strictFiles = strictFiles
        self.allowPrograms = allowPrograms; self.blockPrograms = blockPrograms
    }

    init(_ d: [String: Any]) {
        let enforces: (Any?) -> Bool = { ["ask", "strict"].contains($0 as? String ?? "") }
        let programs = d["programs"] as? [String: Any] ?? [:]
        self.init(launches: enforces(d["launches"]), files: enforces(d["files"]),
                  places: (d["groups"] as? [[String: Any]] ?? []).compactMap(HoldPlace.init),
                  hostwatch: d["hostwatch"] as? String ?? "",
                  strictLaunches: d["launches"] as? String == "strict", strictFiles: d["files"] as? String == "strict",
                  allowPrograms: Set(programs["allow"] as? [String] ?? []), blockPrograms: Set(programs["block"] as? [String] ?? []))
    }

    var prefixes: [String] { files ? Array(Set(places.flatMap(\.prefixes))).sorted() : [] }
    var enforces: Bool { launches || files }

    /// Settled without the app: allow, deny (with why), or nil to ask the app. Pure. `unchanged`: the program file is
    /// the one you allowed (`FileStamp`).
    func local(_ r: HoldRequest, userUID: uid_t?, ours: (Int) -> Bool,
               unchanged: (String) -> Bool = { _ in true }) -> (allow: Bool, reason: String)? {
        if ours(r.pid) || ours(r.ppid) { return (true, "") }                          // Hostwatch's own
        if let user = userUID, r.uid != user { return (true, "") }                 // only your own processes
        switch r.what {
        case .exec:
            if !launches || r.path == hostwatch || Self.systemProgram(r.path) { return (true, "") }
            if blockPrograms.contains(r.path) { return (false, "you blocked this program") }
            if allowPrograms.contains(r.path), unchanged(r.path) { return (true, "") }
            return nil
        case .open:
            if !files || r.path == hostwatch { return (true, "") }
            return localFileRequest(r)
        }
    }

    /// macOS's own programs, except the ones that run whatever they're told (shells, curl, python): the app allows
    /// them anyway unless you marked the pattern, and asking it would put every system tool a build or Mail runs
    /// through a round trip. A pattern you mark on one of them is enforced the old way, right after it starts.
    static func systemProgram(_ path: String) -> Bool {
        SignatureBuilder.isSealedSystem(path) && !SignatureBuilder.isLolbin(path)
    }
}

/// The holds: who decides, what waits, the answers to reuse, and the clock. Each request is answered exactly once:
/// by a local rule, a reused answer, the app, the app's silence (it goes on, and the app pauses it the old way, except
/// a protected file in Strict), macOS's deadline once you're being asked (blocked, your choice), or the mode while the
/// app is away (`HoldAway`).
final class AgentGuard: @unchecked Sendable {   // holds under `lock`, ES clients under `clientsLock`, hooks set at init
    /// The app answers what it can settle in a few milliseconds; silence this long means it's busy or gone, and the
    /// launch goes on rather than every program on the Mac waiting for Hostwatch.
    static let quickAnswer: TimeInterval = 0.15
    /// Answered this long before macOS's own deadline, which would end the client.
    static let margin: TimeInterval = 1.0

    struct Pending {
        let key: String
        let request: HoldRequest
        let respond: @Sendable (Bool) -> Void
        var waiting = false        // the app is asking you: no quick answer expected
        var answered = false       // let go after the app's silence: a later answer is only remembered
    }

    private let lock = NSLock()
    // The kernel clients, under their own lock (starting one takes a moment).
    let clientsLock = NSLock()
    var esState = "unknown", esDetail = ""
    var execClient: ESAuthClient?
    var openClient: ESAuthClient?
    var openPrefixes: [String] = []
    var reported = ("", "", "")
    private(set) var config = HoldConfig()
    let packages = PackageHold()
    private weak var decider: AgentClient?
    private var deciderUID: uid_t?
    private var pending: [Int: Pending] = [:]
    private var answers: [String: (allow: Bool, until: TimeInterval)] = [:]
    /// The app went away without quitting: the holds stay, decided by the mode, and noted here until it's back.
    private(set) var away: HoldAway?
    /// The deciding app said it is quitting: its going away ends the holds.
    private var leaving = false
    /// Allowed programs as they were when first allowed (by path).
    private var stamps: [String: FileStamp] = [:]
    private var nextID = 0
    private let queue = DispatchQueue(label: "hostwatch.guard")
    /// Sends one line to the deciding app (replaced in tests).
    var send: (AgentClient?, AgentEvent) -> Void = { client, ev in
        guard let client else { return }
        client.lock.lock(); _ = client.send(ev.jsonLine()); client.lock.unlock()
    }
    var ours: (Int) -> Bool = { _ in false }
    /// The quick-answer wait (tests lengthen it to drive the timers by hand).
    var quick = AgentGuard.quickAnswer
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var clock: () -> Date = { Date() }
    /// Whether a process still runs (the app's, when its connection closes).
    var alive: (Int) -> Bool = { pid in pid > 0 && (kill(pid_t(pid), 0) == 0 || errno == EPERM) }
    /// A program file as it is now (`FileStamp`), nil when it's missing: a different file at an allowed path is asked about.
    var stamp: (String) -> FileStamp? = { p in let s = FileStamp(p); return s.inode == 0 ? nil : s }
    /// Called when the config changes what must be held (the collector starts or stops its auth clients).
    var onConfig: ((HoldConfig, HoldConfig) -> Void)?

    /// {"guard": {...}} from the app's main connection. Answers reused so far may no longer hold: forgotten.
    func configure(_ d: [String: Any], from client: AgentClient?) {
        let new = HoldConfig(d)
        lock.lock()
        let known = Set(stamps.keys)
        lock.unlock()
        // Stamped once, when first allowed: a file swapped later never inherits the stamp from a config sent again.
        let fresh = new.allowPrograms.subtracting(known).compactMap { p in stamp(p).map { (p, $0) } }
        lock.lock()
        let old = config
        config = new
        decider = client
        deciderUID = client?.uid
        answers = [:]
        stamps = stamps.filter { new.allowPrograms.contains($0.key) }.merging(fresh, uniquingKeysWith: { a, _ in a })
        let report = away?.line(until: clock())
        away = nil
        leaving = false
        lock.unlock()
        onConfig?(old, new)
        applyClients()
        if let report { send(client, report) }
    }

    /// {"guard_bye": true}: the app is quitting because you asked it to, so the holds end with its connection.
    func bye(from client: AgentClient) {
        lock.lock(); if decider === client { leaving = true }; lock.unlock()
    }

    /// A held launch or open: `respond` is called exactly once, on some thread, before macOS's deadline.
    func request(_ r: HoldRequest, respond: @escaping @Sendable (Bool) -> Void) {
        if packages.isActive, !ours(r.pid), !ours(r.ppid), let allow = packageDecision(r) {
            respond(allow)
            return
        }
        lock.lock()
        let r = config.focused(r)                     // a link or move: asked about the path that decides
        let stamps = self.stamps, stamp = self.stamp
        let unchanged: (String) -> Bool = { p in stamps[p].map { $0 == stamp(p) } ?? false }
        if let (allow, reason) = config.local(r, userUID: deciderUID, ours: ours, unchanged: unchanged) {
            let client = decider
            if !allow, client == nil { away?.note(r, allow: false, reason: reason, at: clock()) }
            lock.unlock()
            respond(allow)
            if !allow { send(client, Self.line("guard_block", r, ["reason": .str(reason)])) }
            return
        }
        let t = now()
        if let a = answers[r.key], a.until > t {
            let client = decider
            lock.unlock()
            respond(a.allow)
            if !a.allow { send(client, Self.line("guard_block", r, ["reason": .str("your answer a moment ago")])) }
            return
        }
        guard let client = decider else {
            // Nobody to ask: as the mode says while the app is away, or it goes on (you quit Hostwatch).
            var allow = true
            if away != nil {
                let v = HoldAway.verdict(r, config: config)
                allow = v.allow
                away?.note(r, allow: v.allow, reason: v.reason, at: clock())
            }
            lock.unlock()
            respond(allow)
            return
        }
        nextID += 1
        let id = nextID
        pending[id] = Pending(key: r.key, request: r, respond: respond)
        lock.unlock()
        let hard = max(0, r.seconds - Self.margin)
        send(client, Self.line("guard_ask", r, ["id": .int(id), "deadline": .double(hard)]))
        queue.asyncAfter(deadline: .now() + min(quick, hard / 2)) { [weak self] in self?.quiet(id) }
        queue.asyncAfter(deadline: .now() + hard) { [weak self] in self?.expire(id) }
    }

    /// {"guard_answer": {"id": 3, "allow": true, "ttl": 300}}. ttl 0: this time only, nothing reused.
    func answer(_ a: [String: Any]) {
        guard let id = (a["id"] as? NSNumber)?.intValue else { return }
        let allow = a["allow"] as? Bool ?? true
        let ttl = (a["ttl"] as? NSNumber)?.doubleValue ?? 0
        lock.lock()
        guard let p = pending.removeValue(forKey: id) else { lock.unlock(); return }
        if ttl > 0 { answers[p.key] = (allow, now() + ttl) }
        if answers.count > 4000 { let t = now(); answers = answers.filter { $0.value.until > t } }
        // An allowed program the app let through after a change (an update): its new file is the one allowed now.
        let restamp = allow && p.request.what == .exec && config.allowPrograms.contains(p.request.path)
        lock.unlock()
        if !p.answered { p.respond(allow) }
        if restamp, let s = stamp(p.request.path) { lock.lock(); stamps[p.request.path] = s; lock.unlock() }
    }

    /// {"guard_wait": {"id": 3}}: the app is asking you; the hold lasts until your answer or macOS's deadline.
    func wait(_ a: [String: Any]) {
        guard let id = (a["id"] as? NSNumber)?.intValue else { return }
        lock.lock(); pending[id]?.waiting = true; lock.unlock()
    }

    /// The app's connection closed. Quit by you: everything it held goes on, and nothing is held until it's back.
    /// Otherwise the holds stay, decided by the mode, until it's back (ADR 0029).
    func clientGone(_ client: AgentClient) {
        lock.lock()
        guard decider === client else { lock.unlock(); return }
        decider = nil
        let stays = !leaving && config.enforces
        leaving = false
        let all = pending.values.filter { !$0.answered }
        pending = [:]
        var answers: [(Pending, Bool)] = []
        if stays {
            var a = HoldAway(since: clock(), appEnded: !alive(client.pid))
            for p in all {
                let v = HoldAway.verdict(p.request, config: config)
                a.note(p.request, allow: v.allow, reason: v.reason, at: clock())
                answers.append((p, v.allow))
            }
            away = a
        } else {
            deciderUID = nil
            away = nil
            answers = all.map { ($0, true) }
        }
        let cfg = config, ended = away?.appEnded == true
        lock.unlock()
        for (p, allow) in answers { p.respond(allow) }
        if stays {
            Agent.log("protection: the app went away \(ended ? "without quitting" : "(connection closed)"), holding on: "
                      + "launches \(cfg.strictLaunches ? "strict" : cfg.launches ? "ask" : "off"), "
                      + "files \(cfg.strictFiles ? "strict" : cfg.files ? "ask" : "off")")
        }
        applyClients()
    }

    /// The deciding app's connection (read under `lock`).
    var currentDecider: AgentClient? { lock.lock(); defer { lock.unlock() }; return decider }

    var isDeciding: Bool { lock.lock(); defer { lock.unlock() }; return decider != nil }
    var isAway: Bool { lock.lock(); defer { lock.unlock() }; return away != nil }

    /// No quick answer and not being asked: it goes on, and the app pauses it the old way if it must. A protected file
    /// in Strict keeps waiting for the app or the deadline: pausing a program after it read the file is too late.
    func quiet(_ id: Int) {
        lock.lock()
        guard var p = pending[id], !p.waiting, !p.answered else { lock.unlock(); return }
        if p.request.what == .open, config.strictFiles { pending[id]?.waiting = true; lock.unlock(); return }
        p.answered = true
        pending[id] = p
        let client = decider
        lock.unlock()
        p.respond(true)
        send(client, AgentEvent([("kind", .str("guard_late")), ("id", .int(id)), ("pid", .int(p.request.pid))]))
    }

    /// {"guard_defer": {"id": 3}}: you're answering the questions before it, so it goes on now and the app pauses it
    /// the old way until you reach it (ADR 0049). Strict keeps it held: there it's blocked at macOS's deadline.
    func deferHold(_ a: [String: Any]) {
        guard let id = (a["id"] as? NSNumber)?.intValue else { return }
        lock.lock()
        guard var p = pending[id], !p.answered,
              !(p.request.what == .open ? config.strictFiles : config.strictLaunches) else { lock.unlock(); return }
        p.answered = true
        pending[id] = p
        let client = decider
        lock.unlock()
        p.respond(true)
        send(client, AgentEvent([("kind", .str("guard_late")), ("id", .int(id)), ("pid", .int(p.request.pid))]))
    }

    /// macOS's deadline: a question you didn't answer is blocked.
    func expire(_ id: Int) {
        lock.lock()
        guard let p = pending.removeValue(forKey: id) else { lock.unlock(); return }
        let client = decider
        lock.unlock()
        guard !p.answered else { return }
        p.respond(false)
        send(client, Self.line("guard_block", p.request, ["id": .int(id), "reason": .str("no answer in time")]))
    }

    var pendingCount: Int { lock.lock(); defer { lock.unlock() }; return pending.count }

    static func line(_ kind: String, _ r: HoldRequest, _ extra: [String: JValue]) -> AgentEvent {
        AgentEvent([("kind", .str(kind))] + r.fields + extra.sorted { $0.key < $1.key }.map { ($0.key, $0.value) })
    }
}

// MARK: The kernel clients

extension AgentGuard {
    /// Whether Endpoint Security works here (the collector's own client started): "available", or why not.
    func setEndpointSecurity(_ state: String, detail: String = "") {
        clientsLock.lock(); esState = state; esDetail = detail; clientsLock.unlock()
        applyClients()
    }

    /// `esState` for another thread (the hello to a new client): a String read while it's written can crash.
    var endpointSecurity: String { clientsLock.withLock { esState } }

    /// Starts and stops the holding clients for the config: nothing is held without the app or outside Ask and
    /// Strict. All or nothing: with one missing, the app pauses programs the old way for both.
    func applyClients() {
        lock.lock()
        let cfg = config
        let deciding = decider != nil || away != nil
        let client = decider
        lock.unlock()
        clientsLock.lock()
        var state = esState, detail = esDetail
        if state == "available" {
            let wantExec = deciding && (cfg.launches || packages.isActive)
            let prefixes = deciding ? Array(Set(cfg.prefixes + packages.prefixes)).sorted() : []
            if !wantExec { execClient?.stop(); execClient = nil }
            if prefixes.isEmpty || prefixes != openPrefixes { openClient?.stop(); openClient = nil; openPrefixes = [] }
            if wantExec, execClient == nil {
                switch ESAuthClient.start(.exec, guard: self) {
                case .success(let c): execClient = c
                case .failure(let why): state = "failed"; detail = "launches: \(why.text)"
                }
            }
            if state == "available", !prefixes.isEmpty, openClient == nil {
                switch ESAuthClient.start(.open, prefixes: prefixes, guard: self) {
                case .success(let c): openClient = c; openPrefixes = prefixes
                case .failure(let why): state = "failed"; detail = "protected files: \(why.text)"
                }
            }
            if state != "available" {
                execClient?.stop(); execClient = nil
                openClient?.stop(); openClient = nil; openPrefixes = []
            }
        } else {
            execClient?.stop(); execClient = nil
            openClient?.stop(); openClient = nil; openPrefixes = []
        }
        let holding = ((execClient != nil ? ["launches"] : []) + (openClient != nil ? ["protected files"] : [])).joined(separator: " and ")
        let changed = (state, detail) != (reported.0, reported.1)
        let logIt = changed || holding != reported.2
        reported = (state, detail, holding)
        clientsLock.unlock()
        if changed || deciding {
            send(client, AgentEvent([("kind", .str("guard_status")), ("state", .str(state)), ("detail", .str(detail))]))
        }
        if logIt { Agent.log("protection: Endpoint Security \(state)\(detail.isEmpty ? "" : " (\(detail))"), holding \(holding.isEmpty ? "nothing" : holding)") }
    }
}
