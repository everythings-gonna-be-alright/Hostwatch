import Darwin
import Foundation

/// Watch Closely ▸ where its CPU and memory go: partway through a watch, the busiest processes of the tree are
/// sampled (`sample`, 2 s) and their memory read (`vmmap --summary`), as root, so it works for apps that refuse a
/// normal user. The result goes into the profile and reaches the app with the next report.
extension AgentWatch {
    /// Halfway, and never before 5 s or after 20 s: late enough to see it work, early enough to finish in time.
    static func measureAt(_ limit: Double) -> Double { min(20, max(5, limit / 2)) }

    static let measured = 3

    func measureCost(_ s: Session) {
        let tree = withLock { s.recorder.profile.processes.filter { !$0.exited } }
        let busiest = tree.sorted { Self.cpuNanos($0.pid) > Self.cpuNanos($1.pid) }.prefix(Self.measured)
        guard !busiest.isEmpty else { return }
        let results = Results()
        let group = DispatchGroup()
        for p in busiest {
            group.enter()
            Thread.detachNewThread {
                let name = (p.path as NSString).lastPathComponent
                let sample = Self.sampleReport(p.pid)
                let vmmap = Spawned.runCapturing("/usr/bin/vmmap", ["--summary", String(p.pid)]).out
                results.add(name: name, sample: sample, vmmap: vmmap.contains("REGION TYPE") ? vmmap : nil)
                group.leave()
            }
        }
        group.wait()
        let r = results.snapshot()
        var cost = ProcessCost()
        (cost.cpu, cost.busy) = ProcessCost.cpu(fromSamples: r.samples)
        cost.memory = ProcessCost.memory(fromVmmap: r.vmmaps)
        cost.looked = r.looked
        cost.refused = r.refused
        withLock { s.recorder.setCost(cost) }
        Agent.log("watch \(s.id): measured \(r.looked.count) process(es), \(r.refused.count) refused")
    }

    /// `sample` writes its report to a file once it has symbolicated: nil when macOS refused or it took too long.
    private static func sampleReport(_ pid: Int) -> String? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("hostwatch-sample-\(pid)-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        _ = Spawned.runCapturing("/usr/bin/sample", [String(pid), "2", "-mayDie", "-file", file.path])
        guard let text = try? String(contentsOf: file, encoding: .utf8), text.contains("Sort by top of stack") else { return nil }
        return text
    }

    private static func cpuNanos(_ pid: Int) -> Double {
        var info = rusage_info_v2()
        let rc = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid_t(pid), RUSAGE_INFO_V2, $0) }
        }
        return rc == 0 ? Double(info.ri_user_time + info.ri_system_time) * TopSampler.tickNanos : 0
    }

    /// What the sampling threads found, gathered under a lock.
    private final class Results: @unchecked Sendable {   // all fields under `lock`
        private let lock = NSLock()
        private var samples: [String] = [], vmmaps: [String] = [], looked: [String] = [], refused: [String] = []

        func add(name: String, sample: String?, vmmap: String?) {
            lock.lock(); defer { lock.unlock() }
            if let sample { samples.append(sample) }
            if let vmmap { vmmaps.append(vmmap) }
            if sample == nil && vmmap == nil { refused.append(name) } else { looked.append(name) }
        }

        func snapshot() -> (samples: [String], vmmaps: [String], looked: [String], refused: [String]) {
            lock.lock(); defer { lock.unlock() }
            return (samples, vmmaps, looked, refused)
        }
    }
}
