import Foundation
import Testing
@testable import Hostwatch

/// Pause and Stop: the agent and everything it started, the shell never notices, and nothing stays frozen.
@MainActor @Suite struct PausingAnAgent {
    static func proc(_ pid: Int32, _ ppid: Int32, _ path: String, start: Double? = nil, uid: uid_t = getuid()) -> KernelProcess {
        KernelProcess(pid: pid, ppid: ppid, uid: uid, start: start ?? Double(pid), path: path)
    }

    /// Terminal 10 › zsh 20 › claude 100 › zsh 101 › node 102, a server 300 that left the tree, a stranger 400.
    @MainActor final class Rig {
        let pause = AgentPause()
        var procs: [Int32: KernelProcess] = [:]
        var sent: [(pid: Int32, signal: Int32)] = []
        var waiting: [@MainActor () -> Void] = []

        init() {
            for p in [proc(10, 1, "/Applications/iTerm.app/Contents/MacOS/iTerm2"), proc(20, 10, "/bin/zsh"), proc(100, 20, "/x/claude"),
                      proc(101, 100, "/bin/zsh"), proc(102, 101, "/x/node"), proc(300, 1, "/x/server"), proc(400, 1, "/x/other")] {
                procs[p.pid] = p
            }
            pause.table = { [unowned self] in procs.values.sorted { $0.pid < $1.pid } }
            pause.inspect = { [unowned self] in procs[$0] }
            pause.startWatcher = { _ in nil }
            pause.later = { [unowned self] _, work in waiting.append(work) }
            pause.signal = { [unowned self] pid, sig in
                guard procs[pid] != nil else { return -1 }
                sent.append((pid, sig))
                if sig == SIGSTOP { procs[pid]?.stopped = true }
                if sig == SIGCONT { procs[pid]?.stopped = false }
                if sig == SIGKILL { procs[pid] = nil }
                return 0
            }
        }
        func pids(_ sig: Int32) -> [Int32] { sent.filter { $0.signal == sig }.map(\.pid) }
        func runWaiting() { let w = waiting; waiting = []; w.forEach { $0() } }
    }

    @Test func theShellIsFrozenFirstAndLetGoLast() {
        let r = Rig()
        #expect(r.pause.pause(100, known: [300: 300]))
        #expect(r.pids(SIGSTOP) == [20, 100, 300, 101, 102])
        #expect(r.pause.paused[100]?.count == 4 && r.pause.paused[100]?.needsFG == false)
        r.pause.resume(100)
        #expect(r.pids(SIGCONT).last == 20 && Set(r.pids(SIGCONT)) == [20, 100, 101, 102, 300])
        #expect(!r.pause.isPaused(100))
    }

    @Test func aReusedPidIsNeverTouched() {
        let r = Rig()
        r.pause.pause(100, known: [400: 12.0, 300: 300])          // 400 started at another time: someone else's now
        #expect(!r.pids(SIGSTOP).contains(400))
        r.procs[102] = Self.proc(102, 1, "/x/stranger", start: 9_999)
        r.pause.resume(100)
        #expect(!r.pids(SIGCONT).contains(102))
    }

    @Test func terminalsTheSystemAndOtherUsersAreLeftAlone() {
        let table = [Self.proc(100, 20, "/x/claude"), Self.proc(101, 100, "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder"),
                     Self.proc(102, 100, "/x/rootly", uid: 0), Self.proc(103, 100, "/x/node")]
        let m = AgentTree.members(agent: 100, known: [:], in: table, isProtected: { $0.hasPrefix("/System/") })
        #expect(m.map(\.pid) == [100, 103])
    }

    @Test func insideTmuxTheShellIsLeftRunningAndYouAreTold() {
        let r = Rig()
        r.procs[10] = Self.proc(10, 1, "/opt/homebrew/bin/tmux")
        r.pause.pause(100, known: [:])
        #expect(!r.pids(SIGSTOP).contains(20) && r.pause.paused[100]?.needsFG == true)
    }

    @Test func wokenTwiceMeansNotPausedAndSaysSo() {
        let r = Rig()
        r.pause.pause(100, known: [:])
        r.procs[100]?.stopped = false
        r.runWaiting()
        #expect(r.pause.isPaused(100))                            // frozen again
        r.procs[100]?.stopped = false
        r.runWaiting()
        #expect(!r.pause.isPaused(100) && r.pause.problem[100] != nil)
    }

    @Test func stopAsksThenInsists() {
        let r = Rig()
        r.pause.stop(100, known: [300: 300])
        #expect(Set(r.pids(SIGTERM)) == [100, 101, 102, 300] && r.pids(SIGKILL).isEmpty)
        #expect(r.pids(SIGCONT).contains(20) && r.pause.stopping == [100])     // the shell is only let go
        r.procs[102] = nil                                        // one ended by itself
        r.runWaiting()
        #expect(Set(r.pids(SIGKILL)) == [100, 101, 300] && r.pause.stopping.isEmpty)
    }

    @Test func anAgentEndedWhileFrozenFreesItsShell() {
        let r = Rig()
        r.pause.pause(100, known: [:])
        r.procs[100] = nil
        r.pause.tick()
        #expect(!r.pause.isPaused(100) && r.pids(SIGCONT).contains(20))
    }

    @Test func quittingLeavesNothingFrozen() {
        let r = Rig()
        r.pause.pause(100, known: [:])
        r.pause.releaseAll()
        #expect(r.pause.paused.isEmpty && r.procs.values.allSatisfy { !$0.stopped })
    }

    /// With real signals on a tree of our own: a shell that started two sleeps.
    @Test func aRealTreeStandsStillAndGoesOn() async throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 40 & sleep 41 & wait"]
        try p.run()
        let root = p.processIdentifier
        func tree() -> [KernelProcess] { AgentTree.members(agent: root, known: [:], in: KernelProcess.all()) }
        for _ in 0..<100 where tree().count < 3 { try await Task.sleep(for: .milliseconds(20)) }
        let all = tree()
        #expect(all.count == 3)
        let pause = AgentPause()
        #expect(pause.pause(Int(root), known: [:]))
        try await Task.sleep(for: .milliseconds(100))
        #expect(all.allSatisfy { KernelProcess.live($0.pid)?.stopped == true })
        pause.resume(Int(root))
        try await Task.sleep(for: .milliseconds(100))
        #expect(all.allSatisfy { KernelProcess.live($0.pid)?.stopped == false })
        pause.stop(Int(root), known: [:])
        for _ in 0..<200 where all.contains(where: { KernelProcess.live($0.pid) != nil }) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(all.allSatisfy { KernelProcess.live($0.pid) == nil })
    }

    /// The kernel's own list, on this test process and a real child.
    @Test func theKernelSaysWhoIsStopped() throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sleep")
        p.arguments = ["30"]
        try p.run()
        defer { p.terminate(); kill(p.processIdentifier, SIGCONT) }
        let seen = try #require(KernelProcess.live(p.processIdentifier))
        #expect(seen.ppid == getpid() && seen.path == "/bin/sleep" && !seen.stopped)
        kill(p.processIdentifier, SIGSTOP)
        usleep(50_000)
        #expect(KernelProcess.live(p.processIdentifier)?.stopped == true)
        #expect(KernelProcess.all().contains { $0.pid == p.processIdentifier })
    }
}
