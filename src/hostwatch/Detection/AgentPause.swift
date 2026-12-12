import Darwin
import Foundation

// Pause and Stop for a coding agent and everything it started. source: docs/adr/0032-agents-look-pause-limits.md

/// A process as the kernel lists it.
struct KernelProcess: Equatable, Sendable {
    var pid: Int32
    var ppid: Int32
    var uid: uid_t
    /// When it started (seconds since 1970): with the pid, which process it is. Pids come back, starts don't.
    var start: Double
    var stopped = false
    var path = ""

    var name: String { (path as NSString).lastPathComponent }

    /// Every process of this Mac that may be looked at.
    static func all() -> [KernelProcess] {
        let room = Int(proc_listallpids(nil, 0)) + 64
        guard room > 64 else { return [] }
        var pids = [Int32](repeating: 0, count: room)
        let n = Int(proc_listallpids(&pids, Int32(room * MemoryLayout<Int32>.size)))
        return pids.prefix(max(0, n)).compactMap(live)
    }

    static func live(_ pid: Int32) -> KernelProcess? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard pid > 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_status != UInt32(SZOMB) else { return nil }
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let n = proc_pidpath(pid, &buf, UInt32(buf.count))
        return KernelProcess(pid: pid, ppid: Int32(bitPattern: info.pbi_ppid), uid: info.pbi_uid,
                             start: Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1e6,
                             stopped: info.pbi_status == UInt32(SSTOP), path: n > 0 ? String(cBuffer: buf) : "")
    }
}

/// Which processes a pause or a stop covers. Pure.
enum AgentTree {
    /// Shells that watch the program you run in them and take the terminal back when it is stopped.
    static let shells: Set<String> = ["zsh", "bash", "fish", "sh", "dash", "ksh", "tcsh", "csh", "nu", "xonsh", "elvish", "pwsh"]
    /// They restart what is stopped under them: a shell right below one is left running.
    static let wakers: Set<String> = ["tmux", "screen", "zellij"]

    /// The agent and everything it started: its descendants now, and those that left the tree (a server that went to
    /// the background) by pid and start time, so a pid that came back as someone else's program is never touched.
    /// The agent first, parents before children. Only yours, never the system's UI, terminals or Hostwatch.
    static func members(agent: Int32, known: [Int32: Double], in table: [KernelProcess], uid: uid_t = getuid(), own: Int32 = getpid(),
                        isProtected: (String) -> Bool = { ProcessSafety.isProtected($0) }) -> [KernelProcess] {
        let byPid = Dictionary(table.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        let children = Dictionary(grouping: table, by: \.ppid)
        guard let root = byPid[agent] else { return [] }
        var out: [KernelProcess] = [], seen: Set<Int32> = []
        var queue = [root] + known.compactMap { pid, start in byPid[pid].flatMap { abs($0.start - start) < 1.5 ? $0 : nil } }
            .sorted { $0.start < $1.start }
        while !queue.isEmpty {
            let p = queue.removeFirst()
            guard seen.insert(p.pid).inserted, p.pid > 1, p.pid != own, p.uid == uid else { continue }
            if p.pid == agent || !isProtected(p.path) { out.append(p) } else { continue }
            queue += (children[p.pid] ?? []).sorted { $0.pid < $1.pid }
        }
        return out
    }

    /// The shells right above the agent, the outermost first. Frozen before the agent and let go after it, they never
    /// see it stop: no "suspended" in your terminal, and the agent keeps it.
    static func shellsAbove(_ agent: Int32, in table: [KernelProcess], uid: uid_t = getuid()) -> [KernelProcess] {
        let byPid = Dictionary(table.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [KernelProcess] = []
        var p = byPid[agent].flatMap { byPid[$0.ppid] }
        while let s = p, s.uid == uid, shells.contains(s.name), out.count < 8, !out.contains(where: { $0.pid == s.pid }) {
            out.insert(s, at: 0)
            p = byPid[s.ppid]
        }
        // tmux wakes a stopped child: its shell can't be frozen, and then says the agent was suspended.
        if let above = p, wakers.contains(above.name) { return [] }
        return out
    }
}

/// Freezes an agent with everything it started until you resume or stop it. Fails open: a small watcher outside
/// Hostwatch lets it all go on if Hostwatch quits or crashes.
@MainActor
final class AgentPause: ObservableObject {
    struct Paused: Equatable {
        var agent: Int32
        var since: Date
        /// Why Hostwatch paused it by itself, nil when you did.
        var why: String?
        /// Its shell couldn't be kept from noticing: after Resume, type fg there.
        var needsFG = false
        fileprivate(set) var processes: [KernelProcess] = []
        fileprivate(set) var shells: [KernelProcess] = []
        var count: Int { processes.count }
    }

    /// By session id.
    @Published private(set) var paused: [Int: Paused] = [:]
    /// Sessions being stopped: until their processes are gone.
    @Published private(set) var stopping: Set<Int> = []
    /// What went wrong last, by session, in words.
    @Published private(set) var problem: [Int: String] = [:]

    // Seams for tests.
    var signal: (Int32, Int32) -> Int32 = { Darwin.kill($0, $1) }
    var table: () -> [KernelProcess] = KernelProcess.all
    var inspect: (Int32) -> KernelProcess? = KernelProcess.live
    var startWatcher: ([Int32]) -> Process? = AgentPause.watcher
    var later: (TimeInterval, @escaping @MainActor () -> Void) -> Void = { seconds, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated(work) }
    }
    private var watchers: [Int: Process] = [:]
    private var timer: Timer?
    /// Between the request to end and the order: an agent saves its conversation, git removes its lock.
    static let grace: TimeInterval = 2

    func isPaused(_ id: Int) -> Bool { paused[id] != nil }

    /// Freezes the session. `known`: the processes it started, with their start times.
    @discardableResult
    func pause(_ id: Int, known: [Int32: Double], why: String? = nil) -> Bool {
        guard paused[id] == nil, !stopping.contains(id) else { return false }
        let agent = Int32(clamping: id)
        var list = table()
        let shells = AgentTree.shellsAbove(agent, in: list)
        let underShell = list.first { $0.pid == agent }.flatMap { a in list.first { $0.pid == a.ppid } }
            .map { AgentTree.shells.contains($0.name) } ?? false
        var p = Paused(agent: agent, since: Date(), why: why, needsFG: shells.isEmpty && underShell, shells: shells)
        for s in shells { _ = signal(s.pid, SIGSTOP) }
        // What it starts while being frozen is caught by looking again until nothing new shows.
        for _ in 0..<6 {
            let have = Set(p.processes.map(\.pid))
            let fresh = AgentTree.members(agent: agent, known: known, in: list).filter { !have.contains($0.pid) }
            if fresh.isEmpty { break }
            for m in fresh where signal(m.pid, SIGSTOP) == 0 { p.processes.append(m) }
            list = table()
        }
        guard p.processes.contains(where: { $0.pid == agent }) else {
            release(p)
            problem[id] = "It couldn't be paused: it has ended, or macOS doesn't allow it."
            return false
        }
        problem[id] = nil
        paused[id] = p
        if let w = startWatcher(Self.releaseOrder(p)) { watchers[id] = w }
        startTimer()
        later(0.6) { [weak self] in self?.verify(id) }
        return true
    }

    func resume(_ id: Int) {
        guard let p = paused.removeValue(forKey: id) else { return }
        release(p)
        watchers.removeValue(forKey: id)?.terminate()
        stopTimerIfIdle()
    }

    /// Ends the agent and everything it started: asked first, ended for good two seconds later. Frozen before, so
    /// nothing new starts in between.
    func stop(_ id: Int, known: [Int32: Double]) {
        guard !stopping.contains(id) else { return }
        if paused[id] == nil { pause(id, known: known) }
        guard let p = paused.removeValue(forKey: id) else { return }
        stopping.insert(id)
        for m in p.processes where isSame(m) { _ = signal(m.pid, SIGTERM) }
        release(p)                                         // a frozen process can't act on the request
        watchers.removeValue(forKey: id)?.terminate()
        later(Self.grace) { [weak self] in
            guard let self else { return }
            for m in p.processes where self.isSame(m) { _ = self.signal(m.pid, SIGKILL) }
            self.stopping.remove(id)
            self.stopTimerIfIdle()
        }
    }

    /// Hostwatch is quitting: nothing stays frozen.
    func releaseAll() { for id in paused.keys { resume(id) } }

    func clearProblem(_ id: Int) { problem[id] = nil }

    // MARK: Inside

    /// Children before parents, then the shells from the inside out: whoever waits for a process finds it running.
    private static func releaseOrder(_ p: Paused) -> [Int32] { (p.processes.reversed() + p.shells.reversed()).map(\.pid) }

    private func release(_ p: Paused) {
        for m in p.processes.reversed() + p.shells.reversed() where isSame(m) { _ = signal(m.pid, SIGCONT) }
    }

    private func isSame(_ m: KernelProcess) -> Bool { inspect(m.pid).map { abs($0.start - m.start) < 0.01 } ?? false }

    /// Something may have woken it at once (tmux does): then it isn't paused, and saying so is worse than nothing.
    private func verify(_ id: Int) {
        guard let p = paused[id], let now = inspect(p.agent), !now.stopped else { return }
        _ = signal(p.agent, SIGSTOP)
        later(0.6) { [weak self] in
            guard let self, let p = self.paused[id], let now = self.inspect(p.agent), !now.stopped else { return }
            self.resume(id)
            self.problem[id] = "It couldn't be kept paused: something woke it at once, as tmux does. Stop still works."
        }
    }

    /// Ended while frozen (from Terminal, Activity Monitor): its shell must not stay frozen.
    func tick() {
        for (id, p) in paused where !(p.processes.first { $0.pid == p.agent }.map(isSame) ?? false) { resume(id) }
    }

    private func startTimer() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func stopTimerIfIdle() { if paused.isEmpty { timer?.invalidate(); timer = nil } }

    /// A detached `sh` that waits for Hostwatch to be gone, then lets these processes go on in this order. SIGCONT to
    /// a running (or reused) pid does nothing.
    nonisolated static func watcher(_ pids: [Int32]) -> Process? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        let list = pids.map(String.init).joined(separator: " ")
        p.arguments = ["-c", "while kill -0 \(getpid()) 2>/dev/null; do sleep 1; done; for p in \(list); do kill -CONT $p 2>/dev/null; done"]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        return p
    }
}
