import Darwin
import Foundation
import Synchronization

// `Hostwatch --collector`: the root collector, run by the collector launcher (launchd job).
// Sources: Endpoint Security exec/exit/open (eslogger without the entitlement), tcpdump pktap (DNS answers, SYNs), macOS's connection statistics
// (nettop as fallback), and libproc (a socket-list diff, busiest processes). Events go out as JSON lines on a Unix socket that only
// the verified app may use. Details: docs/reference.md, "How the collector works".

let collectorFlag = "--collector"

// MARK: - JSON values (output identical to Python's json.dumps(separators=(",", ":")))

indirect enum JValue {
    case str(String), int(Int), double(Double), bool(Bool), array([JValue]), object([(String, JValue)])

    func write(into out: inout String) {
        switch self {
        case .str(let s): JValue.escape(s, into: &out)
        case .int(let i): out += String(i)
        case .double(let d): out += d.isFinite ? "\(d)" : "0"
        case .bool(let b): out += b ? "true" : "false"
        case .array(let items):
            out += "["
            for (i, v) in items.enumerated() { if i > 0 { out += "," }; v.write(into: &out) }
            out += "]"
        case .object(let pairs):
            out += "{"
            for (i, (k, v)) in pairs.enumerated() {
                if i > 0 { out += "," }
                JValue.escape(k, into: &out); out += ":"; v.write(into: &out)
            }
            out += "}"
        }
    }

    /// Like Python's json (ensure_ascii): non-ASCII and control characters as \uXXXX.
    static func escape(_ s: String, into out: inout String) {
        out += "\""
        for u in s.utf16 {
            switch u {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            case 0..<0x20, 0x80...:
                let hex = String(u, radix: 16)
                out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            default: out.unicodeScalars.append(Unicode.Scalar(u)!)
            }
        }
        out += "\""
    }
}

/// One event, with its fields in a fixed order (like the Python collector's dicts).
struct AgentEvent {
    var pairs: [(String, JValue)]

    init(_ pairs: [(String, JValue)]) { self.pairs = pairs }

    var kind: String { string("kind") }

    func string(_ key: String) -> String {
        if case .str(let s)? = pairs.first(where: { $0.0 == key })?.1 { return s }
        return ""
    }

    func int(_ key: String) -> Int {
        if case .int(let i)? = pairs.first(where: { $0.0 == key })?.1 { return i }
        return 0
    }

    mutating func set(_ key: String, _ value: JValue) {
        if let i = pairs.firstIndex(where: { $0.0 == key }) { pairs[i].1 = value } else { pairs.append((key, value)) }
    }

    /// One JSON line; "ts" (local time with offset, milliseconds) is added last if missing.
    func jsonLine() -> Data {
        var event = self
        if !pairs.contains(where: { $0.0 == "ts" }) { event.pairs.append(("ts", .str(Agent.nowISO()))) }
        var out = ""
        JValue.object(event.pairs).write(into: &out)
        out += "\n"
        return Data(out.utf8)
    }
}

// MARK: - Small bounded caches

/// A dictionary that forgets its oldest keys past `limit` (an LRU by last write).
struct BoundedMap<Key: Hashable, Value> {
    private var values: [Key: (Value, Int)] = [:]
    private var order: [(Key, Int)] = []
    private var head = 0
    private var stamp = 0
    let limit: Int

    init(limit: Int) { self.limit = limit }

    subscript(key: Key) -> Value? {
        get { values[key]?.0 }
        set {
            guard let newValue else { values[key] = nil; return }
            stamp += 1
            values[key] = (newValue, stamp)
            order.append((key, stamp))
            while values.count > limit, head < order.count {
                let (k, s) = order[head]
                head += 1
                if values[k]?.1 == s { values[k] = nil }
            }
            if head > 4096, head * 2 > order.count { order.removeFirst(head); head = 0 }
            // Rewriting keys that are already here adds to `order` without ever going over `limit`, so the loop
            // above never trims it: the collector grew by every connection and DNS answer it saw (300 MB → 2 GB).
            // Drop the stale entries once they outnumber the live ones.
            if order.count - head > 2 * max(values.count, 1024) {
                order = values.map { ($0.key, $0.value.1) }.sorted { $0.1 < $1.1 }
                head = 0
            }
        }
    }

    var count: Int { values.count }
    /// Bookkeeping entries kept (for tests: must stay proportional to `count`, never to the number of writes).
    var storage: Int { order.count - head }
}

/// Remembers keys for `ttl` seconds, so repeated opens or connections are reported once.
final class RecentSet<Key: Hashable>: @unchecked Sendable {   // `map` under `lock`
    private var map: BoundedMap<Key, TimeInterval>
    private let ttl: TimeInterval
    private let lock = NSLock()

    init(ttl: TimeInterval = 120, limit: Int = 50_000) {
        self.ttl = ttl
        map = BoundedMap(limit: limit)
    }

    /// True if `key` was seen within the ttl; otherwise remembers it now.
    func seen(_ key: Key, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if let t = map[key], now - t < ttl { return true }
        map[key] = now
        return false
    }

    /// The same question, remembering nothing.
    func has(_ key: Key, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return map[key].map { now - $0 < ttl } ?? false
    }
}

/// This process's memory as Activity Monitor counts it (physical footprint), for leak checks.
enum MemoryFootprint {
    static func current() -> UInt64 {
        var info = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
        }
        return ok == 0 ? info.ri_phys_footprint : 0
    }
}

/// Hashable pair for cache keys.
struct PidKey: Hashable { let pid: Int; let text: String }

struct ExclusionRule: Equatable {
    let scope: String?        // nil, "proc", "net", "file", "files-of" or "keep" (ADR 0028)
    let pattern: String       // lowercased
    let glob: Bool
}

// MARK: - Clients

final class AgentClient: @unchecked Sendable {   // fields under `lock` (callers take it); `uid` set before sharing
    static let fileRate = 40              // max file events per second per client (display)
    let fd: Int32
    let lock = NSLock()
    var rules: [ExclusionRule] = []
    var kinds: Set<String> = Set(Agent.allKinds)
    var rateLimit = true
    var top = false
    private var window = 0
    private var fileCount = 0

    /// The user the kernel says is connected: the hold service acts only on this user's processes.
    var uid: uid_t = 0
    /// Its process, from the kernel: whether the app still runs once its connection closes.
    var pid = 0

    init(fd: Int32) { self.fd = fd }

    func configure(_ cfg: [String: Any]) {
        if let exclude = cfg["exclude"] { rules = Agent.compileRules(exclude as? [Any] ?? []) }
        if let kinds = cfg["kinds"] {
            self.kinds = Set((kinds as? [Any] ?? []).compactMap { $0 as? String }.filter(Agent.allKinds.contains))
        }
        if let top = cfg["top"] { self.top = Agent.truthy(top) }
        if let rate = cfg["rate_limit"] { rateLimit = Agent.truthy(rate) }   // history wants every event
    }

    func wants(_ ev: AgentEvent, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        if ev.kind == "top" { return top }
        if ev.kind == "netmap" { return kinds.contains("net") }
        guard kinds.contains(ev.kind), !Agent.isExcluded(rules, ev) else { return false }
        if ev.kind == "file" && rateLimit {
            let second = Int(now)
            if second != window { window = second; fileCount = 0 }
            fileCount += 1
            if fileCount > Self.fileRate { return false }
        }
        return true
    }

    /// Writes all of `data`; false if the client is gone.
    func send(_ data: Data) -> Bool {
        data.withUnsafeBytes { raw -> Bool in
            guard var p = raw.baseAddress else { return true }
            var left = raw.count
            while left > 0 {
                let n = Darwin.write(fd, p, left)
                if n < 0 { if errno == EINTR { continue }; return false }
                p += n
                left -= n
            }
            return true
        }
    }
}

// MARK: - The collector

final class Agent: @unchecked Sendable {   // each field under its named lock or atomic; config set before threads start
    static let allKinds = ["exec", "net", "file"]
    static let scopeForKind = ["exec": "proc", "net": "net", "file": "file"]

    let selfPid = Int(getpid())
    private var stopped = false
    private let stopLock = NSLock()
    private var shutdownHooks: [() -> Void] = []
    var shutdownToken: String?
    /// Started by launchd as a background service (see `--daemon`).
    var daemon = false
    /// Service mode with no client for a while: eslogger and packet capture are stopped until one connects.
    /// Read by every source loop on each line and set under `clientsLock`: atomic, so the read takes no lock.
    private let idleFlag = Atomic<Bool>(false)
    var idle: Bool { idleFlag.load(ordering: .acquiring) }
    private var lastClientSeen = ProcessInfo.processInfo.systemUptime
    /// How long without a client before going idle.
    static let idleAfter: TimeInterval = 15
    /// The sources an idle service stops: set by the loops that run them, stopped by the idle check and at shutdown
    /// on other threads, so every touch is under `sourcesLock`.
    var currentESLogger: Spawned? {
        get { sourcesLock.withLock { runningESLogger } }
        set { sourcesLock.withLock { runningESLogger = newValue } }
    }
    var currentSniffer: Spawned? {
        get { sourcesLock.withLock { runningSniffer } }
        set { sourcesLock.withLock { runningSniffer = newValue } }
    }
    private let sourcesLock = NSLock()
    private var runningESLogger: Spawned?, runningSniffer: Spawned?, runningNetStats: NetStats?

    /// Service mode: idle once no client has been connected for `idleAfter`. Stops the sources; the loops notice.
    func checkIdle() {
        clientsLock.lock()
        let none = clients.isEmpty, since = ProcessInfo.processInfo.systemUptime - lastClientSeen
        let go = daemon && none && !idle && since >= Self.idleAfter
        if go { idleFlag.store(true, ordering: .releasing) }
        clientsLock.unlock()
        guard go else { return }
        Agent.log("idle: no client for \(Int(Self.idleAfter)) s, stopping eslogger and packet capture until one connects")
        currentESLogger?.terminate()
        currentSniffer?.terminate()
    }

    /// Blocks until a client is connected (idle over) or shutdown; false when shutting down.
    func waitForClient() -> Bool {
        while !isStopped {
            clientsLock.lock()
            let has = !clients.isEmpty
            if has { idleFlag.store(false, ordering: .releasing) }
            clientsLock.unlock()
            if has { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }

    // Hostwatch's own activity is not reported: the verified owner app (by pid), our helpers, and
    // their children. Other runs of the same program (e.g. the MCP server) are reported like any
    // program, so a copy started with injected code can't hide. Exited pids leave the set.
    private let ownLock = NSLock()
    private var ignoredPids: Set<Int> = []
    private var ourTree: Set<Int> = []

    private let pidLock = NSLock()
    private var pidPaths = BoundedMap<Int, String>(limit: 8192)
    private var pidParents = BoundedMap<Int, Int>(limit: 8192)
    /// Every execution seen, from kernel facts: who is behind each process, proven or not named (ADR 0019).
    let lineage = Lineage()

    let processTableLock = NSLock()
    var processTableBefore: ([ProcessInstance: ProcessUsage], TimeInterval)?   // the last Running Now list's usage

    let netLock = NSLock()
    var pidArgs = BoundedMap<Int, String>(limit: 8192)       // command lines, for inferred destinations
    var netPids = BoundedMap<Int, TimeInterval>(limit: 8192)  // pids a connection was reported for

    let dnsLock = NSLock()
    var dnsNames = BoundedMap<String, String>(limit: 50_000)                       // ip -> asked name
    var dnsByName = BoundedMap<String, ([String], TimeInterval)>(limit: 5000)      // name -> ips
    var ptrNames = BoundedMap<String, String>(limit: 50_000)                       // ip -> PTR ("" none)

    let recentOpens = RecentSet<PidKey>()
    let seenConns = RecentSet<PidKey>(ttl: 600)
    /// Who had which local port lately (connection statistics), for the firewall's relay.
    let recentSockets = RecentSockets()

    private let clientsLock = NSLock()
    private var clients: [ObjectIdentifier: AgentClient] = [:]
    /// Whether launches and file opens are watched, kept for clients that connect later (`SensorHealth.swift`).
    let sensor = SensorReporter()

    // Made in init, not lazily: a Swift lazy property isn't thread-safe, and two relay flows reaching `guardian` at
    // once each made one and freed it under the other (a crash in the gate). Set once in init, never after.
    /// The firewall (Ask and Strict modes): the relay and pf redirect, decisions from the app.
    private(set) var firewall: AgentFirewall!
    let hold = AgentHold()
    /// Protection with Endpoint Security: launches and protected files held before they happen.
    let guardian = AgentGuard()
    private(set) var watch: AgentWatch!

    init() {
        ignoredPids = [selfPid]
        firewall = AgentFirewall(agent: self)
        watch = AgentWatch(agent: self)
        guardian.ours = { [unowned self] in self.isOurs($0) }
        guardian.send = { [unowned self] client, event in   // a held launch's pattern names who did it, as its event will
            guard let client else { return }
            var ev = event
            self.addWho(&ev)
            client.lock.lock(); _ = client.send(ev.jsonLine()); client.lock.unlock()
        }
    }
    /// The network map's incoming tries between reports (`runNetMap`).
    let netMap = NetMapState()
    /// Addresses and ports you blocked on the network map.
    let blocks = AddressBlock()
    /// macOS's connection statistics, when available: set by the statistics thread, asked for byte counts by the
    /// map's thread (under `sourcesLock`).
    var netStats: NetStats? {
        get { sourcesLock.withLock { runningNetStats } }
        set { sourcesLock.withLock { runningNetStats = newValue } }
    }

    // MARK: Lifecycle

    var isStopped: Bool { stopLock.lock(); defer { stopLock.unlock() }; return stopped }

    func onShutdown(_ hook: @escaping () -> Void) {
        stopLock.lock(); shutdownHooks.append(hook); stopLock.unlock()
    }

    func requestShutdown() {
        stopLock.lock()
        let first = !stopped
        stopped = true
        let hooks = shutdownHooks
        stopLock.unlock()
        guard first else { return }
        for hook in hooks { hook() }
    }

    /// Waits up to `seconds` or until shutdown; true if shutting down.
    func wait(_ seconds: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if isStopped { return true }
            Thread.sleep(forTimeInterval: min(0.2, max(0, end.timeIntervalSinceNow)))
        }
        return isStopped
    }

    static func log(_ text: String) { FileHandle.standardOutput.write(Data((stamp() + " " + text + "\n").utf8)) }
    static func logError(_ text: String) { FileHandle.standardError.write(Data((stamp() + " " + text + "\n").utf8)) }

    /// "2026-12-05 14:03:22.481", local time: when a collector line was written. `localtime_r` and not a formatter:
    /// lines come from many threads, and this must stay cheap and lock-free.
    static func stamp(_ date: Date = Date()) -> String {
        let t = date.timeIntervalSince1970
        var seconds = time_t(t.rounded(.down)), parts = tm()
        localtime_r(&seconds, &parts)
        let ms = min(999, Int((t - t.rounded(.down)) * 1000))
        return String(format: "%04d-%02d-%02d %02d:%02d:%02d.%03d", parts.tm_year + 1900, parts.tm_mon + 1, parts.tm_mday,
                      parts.tm_hour, parts.tm_min, parts.tm_sec, ms)
    }

    /// A log line without its stamp (what the app shows when the collector stopped).
    static func withoutStamp(_ line: Substring) -> Substring {
        let length = 24                                                    // "2026-12-05 14:03:22.481 "
        guard line.count >= length, line.dropFirst(23).first == " ", line.prefix(4).allSatisfy(\.isNumber),
              line.dropFirst(4).first == "-", line.dropFirst(19).first == "." else { return line }
        return line.dropFirst(length)
    }

    // MARK: Own processes

    func ignore(_ pid: Int) { ownLock.lock(); ignoredPids.insert(pid); ownLock.unlock() }
    func unignore(_ pid: Int) { ownLock.lock(); ignoredPids.remove(pid); ownLock.unlock() }

    func isOurs(_ pid: Int) -> Bool {
        ownLock.lock(); defer { ownLock.unlock() }
        return ignoredPids.contains(pid) || ourTree.contains(pid)
    }

    /// Ours, or a process Hostwatch is starting this moment. A new process begins as a copy of its parent, named
    /// Hostwatch and holding every socket the collector has open (the firewall relay's connections to other apps'
    /// destinations among them) until it runs its own program: a socket check in that instant reported each as a
    /// connection of "Hostwatch". Its parent is remembered, so its byte counts are known as ours after it exits too.
    func isOursOrStarting(_ pid: Int) -> Bool {
        if isOurs(pid) { return true }
        let parent = pidParent(pid)
        return parent > 0 && isOurs(parent)
    }

    private func isIgnored(_ pid: Int) -> Bool {
        ownLock.lock(); defer { ownLock.unlock() }
        return ignoredPids.contains(pid)
    }

    /// For every exec: true if it belongs to Hostwatch (and remembers it). What the collector starts is its own;
    /// what the app starts stays hidden only if it can't run your code (`inheritsOwnExemption`).
    func noteExec(pid: Int, ppid: Int, path: String, args: [String] = []) -> Bool {
        ownLock.lock(); defer { ownLock.unlock() }
        let ours = ignoredPids.contains(ppid) || ourTree.contains(ppid) && Self.inheritsOwnExemption(path: path, args: args)
        if ours { ourTree.insert(pid) } else { ourTree.remove(pid) }     // a reused pid runs something else
        return ours
    }

    static let ownExecutable = Bundle.main.executablePath ?? ""

    /// A program the app started is hidden with it only when it is Hostwatch itself or a sealed system program that
    /// isn't a login or interactive shell. Anything else (`~/.local/bin/claude`, `$SHELL -l` reading your startup
    /// files) is a file another program could replace: hidden, it would run unseen and skip the firewall.
    static func inheritsOwnExemption(path: String, args: [String]) -> Bool {
        if !ownExecutable.isEmpty, path == ownExecutable { return true }
        guard SignatureBuilder.isSealedSystem(path) else { return false }
        let name = (path as NSString).lastPathComponent.lowercased()
        guard SignatureBuilder.interpreters.contains(name) || name.hasPrefix("python") else { return true }
        for flag in args.dropFirst() {
            guard flag.hasPrefix("-") else { break }                     // a script, or the -c text follows
            if flag == "--login" || flag == "--interactive" { return false }
            if !flag.hasPrefix("--"), flag.dropFirst().contains(where: { $0 == "l" || $0 == "i" }) { return false }
            if flag == "-c" { break }
        }
        return true
    }

    func noteExit(_ pid: Int) { ownLock.lock(); ourTree.remove(pid); ownLock.unlock() }
    func addToOurTree(_ pid: Int) { ownLock.lock(); ourTree.insert(pid); ownLock.unlock() }

    /// At start: the verified owner app and our launcher.
    func adoptOwnProcesses(ownerPid: Int) {
        if ownerPid > 0 { addToOurTree(ownerPid) }
        addToOurTree(Int(getppid()))                         // Hostwatch --collector-launcher
    }

    // MARK: Pid facts

    func rememberPid(_ pid: Int, path: String, ppid: Int = 0) {
        guard pid != 0, !path.isEmpty else { return }
        pidLock.lock(); defer { pidLock.unlock() }
        pidPaths[pid] = path
        if ppid != 0 { pidParents[pid] = ppid }
    }



    func pidPath(_ pid: Int) -> String {
        pidLock.lock()
        let cached = pidPaths[pid]
        pidLock.unlock()
        if let cached { return cached }
        let path = ProcessList.path(pid)                     // not seen via Endpoint Security yet
        if !path.isEmpty { rememberPid(pid, path: path) }
        return path
    }

    /// The parent program's path for a file or network event (the exec event carries its own).
    func parentPath(ppid: Int) -> String { ppid > 0 ? pidPath(ppid) : "" }

    func pidParent(_ pid: Int) -> Int {
        pidLock.lock()
        let cached = pidParents[pid]
        pidLock.unlock()
        return cached ?? ProcessList.parent(pid)
    }

    func rememberArgs(_ pid: Int, _ args: String) {
        guard pid != 0 else { return }
        netLock.lock(); pidArgs[pid] = args; netLock.unlock()
    }

    func markNetPid(_ pid: Int) {
        netLock.lock(); netPids[pid] = ProcessInfo.processInfo.systemUptime; netLock.unlock()
    }

    // MARK: Publishing

    func addClient(_ client: AgentClient) {
        clientsLock.lock()
        clients[ObjectIdentifier(client)] = client
        lastClientSeen = ProcessInfo.processInfo.systemUptime
        if idle { idleFlag.store(false, ordering: .releasing); Agent.log("client connected: resuming") }
        clientsLock.unlock()
    }

    func dropClient(_ client: AgentClient) {
        clientsLock.lock()
        let had = clients.removeValue(forKey: ObjectIdentifier(client)) != nil
        let last = had && clients.isEmpty
        if had { lastClientSeen = ProcessInfo.processInfo.systemUptime }
        clientsLock.unlock()
        guard had else { return }
        hold.releaseAll(of: client)                        // nothing stays held without the app that asked
        close(client.fd)
        // A service with nobody to ask: the firewall goes off, so nothing is held or blocked unanswered. The app
        // sends its mode again when it reconnects.
        if last, daemon { firewall.configure(["mode": "off"], from: client) }
        firewall.clientGone(client); watch.clientGone(client); guardian.clientGone(client)
    }

    var clientCount: Int { clientsLock.lock(); defer { clientsLock.unlock() }; return clients.count }

    var anyClientWantsTop: Bool {
        clientsLock.lock()
        let all = Array(clients.values)
        clientsLock.unlock()
        return all.contains { c in c.lock.lock(); defer { c.lock.unlock() }; return c.top }
    }

    /// Who did it, proven or not at all (`Lineage`): "agent" names a verified AI agent above the process, "resp" the app
    /// macOS holds responsible when no agent is anywhere up to launchd. On every event and question the app makes a
    /// pattern of, so their patterns agree.
    func addWho(_ ev: inout AgentEvent) {
        let pid = ev.int("pid")
        guard pid > 0, ev.string("resp").isEmpty, ev.string("agent").isEmpty else { return }
        // A launch held for your answer has no execution of its own yet: who is behind what this process launches.
        let launch = ev.kind.hasPrefix("guard_") && ev.string("what") == "exec"
        let who: Who
        if launch, ev.int("gen") > 0 {
            let parent = ev.int("parent_pid") > 0 ? ExecID(pid: ev.int("parent_pid"), generation: ev.int("parent_gen")) : nil
            who = lineage.whoForHeldLaunch(caller: ExecID(pid: pid, generation: ev.int("gen")), parent: parent)
        } else {
            guard let id = lineage.execution(ofPid: pid) else { return }
            who = launch ? lineage.whoForLaunch(by: id) : lineage.who(id)
        }
        switch who {
        case .agent(let name): ev.set("agent", .str(name))
        case .app(let path): ev.set("resp", .str(path))
        case .unknown: break
        }
    }

    func publish(_ event: AgentEvent) {
        var ev = event
        addWho(&ev)
        if ev.kind == "net" { watch.noteConnection(ev) }                    // part of a watched process's profile
        let payload = ev.jsonLine()
        clientsLock.lock()
        let targets = Array(clients.values)
        clientsLock.unlock()
        for client in targets {
            client.lock.lock()
            let ok = client.wants(ev) ? client.send(payload) : true
            client.lock.unlock()
            if !ok { dropClient(client) }
        }
    }

    /// A line every client gets, whatever it asked for: the collector's own state, not an event.
    func sendToAll(_ event: AgentEvent) {
        let payload = event.jsonLine()
        clientsLock.lock()
        let targets = Array(clients.values)
        clientsLock.unlock()
        for client in targets {
            client.lock.lock()
            let ok = client.send(payload)
            client.lock.unlock()
            if !ok { dropClient(client) }
        }
    }

    func closeAllClients() {
        clientsLock.lock()
        let all = Array(clients.values)
        clients.removeAll()
        clientsLock.unlock()
        for c in all { close(c.fd) }
    }

    // MARK: Helpers

    /// "14:05:09.483271": to the microsecond, so events a burst apart still read in order.
    static func nowHMS() -> String {
        var tv = timeval()
        gettimeofday(&tv, nil)
        var t = tv.tv_sec
        var tmv = tm()
        localtime_r(&t, &tmv)
        return String(format: "%02d:%02d:%02d.%06d", tmv.tm_hour, tmv.tm_min, tmv.tm_sec, tv.tv_usec)
    }

    /// "2026-11-01T05:41:56.360+02:00", like Python's datetime.now().astimezone().isoformat("milliseconds").
    static func nowISO(_ date: Date = Date()) -> String {
        var seconds = time_t(date.timeIntervalSince1970.rounded(.down))
        let millis = min(999, Int((date.timeIntervalSince1970 - Double(seconds)) * 1000))
        var tmv = tm()
        localtime_r(&seconds, &tmv)
        let offset = Int(tmv.tm_gmtoff)
        let sign = offset < 0 ? "-" : "+"
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d.%03d%@%02d:%02d",
                      tmv.tm_year + 1900, tmv.tm_mon + 1, tmv.tm_mday, tmv.tm_hour, tmv.tm_min, tmv.tm_sec,
                      millis, sign, abs(offset) / 3600, abs(offset) % 3600 / 60)
    }

    static func truthy(_ value: Any) -> Bool {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.intValue != 0 }
        if let s = value as? String { return !s.isEmpty }
        return false
    }

    static func intValue(_ value: Any?) -> Int {
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String { return Int(s) ?? 0 }
        return 0
    }

    static func base(_ path: String) -> String { (path as NSString).lastPathComponent }

    // MARK: Exclusion rules

    static func compileRules(_ lines: [Any]) -> [ExclusionRule] {
        var rules: [ExclusionRule] = []
        for line in lines {
            var s = "\(line)".trimmingCharacters(in: .whitespaces)
            guard !s.isEmpty, !s.hasPrefix("#") else { continue }
            var scope: String?
            for prefix in ["proc:", "net:", "file:"] + ExclusionRules.cardScopes where s.lowercased().hasPrefix(prefix) {
                scope = String(prefix.dropLast())
                s = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                break
            }
            // An app's connections are muted by the app, after the threat lists, which the collector doesn't have.
            if scope == "net-of" { continue }
            if !s.isEmpty {
                rules.append(ExclusionRule(scope: scope, pattern: s.lowercased(), glob: s.contains("*") || s.contains("?")))
            }
        }
        return rules
    }

    static func isExcluded(_ rules: [ExclusionRule], _ ev: AgentEvent) -> Bool {
        let kindScope = scopeForKind[ev.kind]
        for rule in rules {
            if rule.scope == "keep" { continue }
            if rule.scope == "files-of" {
                // An app's file activity, never in a place that is always watched (the `keep` rules).
                guard ev.kind == "file", ExclusionRules.matches(rule.pattern, glob: rule.glob, ev.string("proc"), identity: true),
                      !ExclusionRules.kept(ev.string("target"), rules.filter { $0.scope == "keep" }.map(\.pattern)) else { continue }
                return true
            }
            let fields: [String]
            if rule.scope == nil {
                fields = [ev.string("name"), ev.string("proc")]
            } else if rule.scope != kindScope {
                continue
            } else if rule.scope == "proc" {
                fields = [ev.string("name"), ev.string("target")]
            } else {
                let target = ev.string("target")
                let port = target.split(separator: ":", omittingEmptySubsequences: false).last.map(String.init) ?? target
                let host = ev.string("host")
                // An address rule (net:127.0.0.1:*) is about the address the program reached, never a name: names
                // come from DNS answers and command lines, which the program can choose.
                let addressRule = rule.pattern.first.map { $0.isNumber || $0 == "[" } ?? false
                fields = [target, host.isEmpty || addressRule ? "" : "\(host):\(port)"]
            }
            let identity = rule.scope == nil || rule.scope == "proc"
            if fields.contains(where: { ExclusionRules.matches(rule.pattern, glob: rule.glob, $0, identity: identity) }) { return true }
        }
        return false
    }

    // MARK: Command lines

    /// argv -> one shell-like line with obvious secrets masked (it is stored in history).
    static func formatArgs(_ args: [String], limit: Int = 400) -> String {
        var line = args.prefix(64).map(AgentCommand.trimmed).map { a in
            a.isEmpty || a.contains(where: { " \t\"'".contains($0) }) ? "'\(a)'" : a
        }.joined(separator: " ")
        line = Secrets.mask(line, marker: Secrets.historyMarker)
        let scalars = Array(line.unicodeScalars)
        guard scalars.count > limit else { return line }
        var cut = ""
        cut.unicodeScalars.append(contentsOf: scalars.prefix(limit))
        return cut + "…"
    }

    // MARK: Endpoint Security events (eslogger JSON)

    static func exe(_ proc: [String: Any]?) -> String {
        ((proc?["executable"] as? [String: Any])?["path"] as? String) ?? ""
    }

    /// One process in a message, as the kernel described it, nil without its generation (an older eslogger). Its
    /// parent is `parent` when the message says (a fork's child, an exec's new program), else the message's parent
    /// token, unless that is launchd for a process that started elsewhere: adopted, so its real parent is unknown.
    static func execFacts(_ proc: [String: Any]?, parent: ExecID? = nil) -> (ExecID, ExecFacts)? {
        func token(_ t: Any?) -> ExecID? {
            guard let t = t as? [String: Any], t["pidversion"] != nil else { return nil }
            return ExecID(pid: intValue(t["pid"]), generation: intValue(t["pidversion"]))
        }
        guard let id = token(proc?["audit_token"]), id.pid > 0 else { return nil }
        var f = ExecFacts(path: exe(proc))
        if let parent {
            f.parent = parent
        } else if let p = token(proc?["parent_audit_token"]) {
            if p.pid > 1 { f.parent = p } else { f.fromLaunchd = intValue(proc?["original_ppid"]) <= 1 }
        }
        f.responsible = token(proc?["responsible_audit_token"])
        f.team = proc?["team_id"] as? String ?? ""
        f.signing = proc?["signing_id"] as? String ?? ""
        f.validSignature = intValue(proc?["codesigning_flags"]) & 0x1 != 0       // CS_VALID
        return (id, f)
    }

    static func pid(_ proc: [String: Any]?) -> Int {
        let token = proc?["audit_token"] as? [String: Any]
        let p = intValue(token?["pid"])
        return p != 0 ? p : intValue(proc?["pid"])
    }

    /// An open `normalize` would drop as a repeat, by the same process, already in the lineage: known before the
    /// message is unpacked, which cost more than everything done with it.
    func isRepeatedOpen(_ id: ExecID, path: String) -> Bool {
        lineage.isCurrent(id) && recentOpens.has(PidKey(pid: id.pid, text: path))
    }

    /// One eslogger message -> an event to publish, or nil.
    func normalize(_ raw: [String: Any]) -> AgentEvent? {
        let event = raw["event"] as? [String: Any] ?? [:]
        let caller = raw["process"] as? [String: Any] ?? [:]
        // Every process a message mentions joins the lineage: who is behind each, from kernel facts (ADR 0019).
        let callerExec = Self.execFacts(caller)
        if let (id, f) = callerExec { lineage.learn(id, f) }
        if let fork = event["fork"] as? [String: Any] {
            if let parent = callerExec?.0, let (id, f) = Self.execFacts(fork["child"] as? [String: Any], parent: parent) {
                lineage.learn(id, f)
            }
            guardian.packages.forked(parent: Self.pid(caller), child: Self.pid(fork["child"] as? [String: Any]))
            return nil
        }
        if event["exit"] != nil {
            noteExit(Self.pid(caller))
            guardian.packages.exited(Self.pid(caller))
            return nil
        }
        let callerOurs = isOurs(Self.pid(caller)) || Self.intValue(caller["ppid"]) == selfPid
        if callerOurs && event["exec"] == nil { return nil }

        if let exec = event["exec"] as? [String: Any] {
            let target = exec["target"] as? [String: Any] ?? [:]
            let path = Self.exe(target)
            guard !path.isEmpty else { return nil }
            let pid = Self.pid(target)
            var ppid = Self.intValue(target["ppid"])
            if ppid == 0 { ppid = Self.intValue(caller["ppid"]) }
            rememberPid(pid, path: path, ppid: ppid)
            let argv = (exec["args"] as? [Any] ?? []).map { "\($0)" }
            let args = Self.formatArgs(argv)
            // The new program came from the one it replaced (the fork's copy of its parent).
            if let (id, f) = Self.execFacts(target, parent: callerExec?.0) {
                lineage.learn(id, f)
                if VerifiedAgent.name(f) == nil, AgentLookalike.matches(path: path, args: args) { lineage.markAgentLike(id) }
            }
            let callerIgnored = isIgnored(Self.pid(caller))
            if noteExec(pid: pid, ppid: ppid, path: path, args: argv) || callerIgnored { return nil }
            rememberArgs(pid, args)
            let name = Self.base(path)
            var fields: [(String, JValue)] = [
                ("kind", .str("exec")), ("time", .str(Self.nowHMS())), ("pid", .int(pid)), ("ppid", .int(ppid)),
                ("name", .str(name.isEmpty ? path : name)), ("proc", .str(path)),
                ("target", .str(path)), ("parent", .str(Self.exe(caller))), ("args", .str(args)),
            ]
            if LaunchKinds.isInterpreter(path), let cwd = (exec["cwd"] as? [String: Any])?["path"] as? String, !cwd.isEmpty {
                fields.append(("cwd", .str(cwd)))           // a relative script path is read against it (ADR 0043)
            }
            // Start time: with the pid, the exact process (the app follows its CPU and memory).
            if let start = ProcessList.start(pid) { fields.append(("pstart", .double(start))) }
            return AgentEvent(fields)
        }

        if let open = event["open"] as? [String: Any] {
            let fpath = ((open["file"] as? [String: Any])?["path"] as? String) ?? ""
            guard !fpath.isEmpty else { return nil }
            let pid = Self.pid(caller)
            let exe = Self.exe(caller)
            rememberPid(pid, path: exe)
            if recentOpens.seen(PidKey(pid: pid, text: fpath)) { return nil }
            let mode = [1: "r", 2: "w", 3: "rw"][Self.intValue(open["fflag"]) & 3] ?? "r"
            let name = Self.base(exe)
            return AgentEvent([
                ("kind", .str("file")), ("time", .str(Self.nowHMS())), ("pid", .int(pid)),
                ("ppid", .int(Self.intValue(caller["ppid"]))),
                ("parent", .str(parentPath(ppid: Self.intValue(caller["ppid"])))),
                ("name", .str(name.isEmpty ? "?" : name)), ("proc", .str(exe)),
                ("target", .str(fpath)), ("extra", .str(mode)),
            ])
        }
        return nil
    }
}
