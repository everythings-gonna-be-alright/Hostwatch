import Foundation

/// Found events with what their processes used: each event's CPU at its moment, and a CPU chart of the busiest of
/// their processes across the time they cover. The chart is `process_usage`'s shape, so the app and MCP hosts draw it.
extension MCPServer {
    static let chartedProcesses = 5

    struct EventCPU {
        var cpu: [Double?] = []
        var chart: [String: Any] = [:]
        var words: [String] = []
    }

    func eventCPU(_ events: [HistoryEvent]) -> EventCPU {
        var out = EventCPU(cpu: Array(repeating: nil, count: events.count))
        let dates = events.map(\.date)
        guard let first = dates.min(), let last = dates.max(), last.timeIntervalSince(first) <= 7 * 86_400 else { return out }
        var moments = MomentCPU(events.map { ($0.date.timeIntervalSince1970, $0.int("pid")) })
        processHistory.forEachList(from: first.addingTimeInterval(-ProcessHistory.maxAge), to: min(now(), last.addingTimeInterval(ProcessHistory.maxAge))) { t, alive in
            moments.add(t, alive)
            return !moments.done
        }
        out.cpu = moments.cpu

        // The processes with the most events, then the most CPU at them.
        var seen: [Int: (count: Int, cpu: Double, name: String)] = [:]
        for (i, e) in events.enumerated() where e.int("pid") > 0 {
            let had = seen[e.int("pid")] ?? (0, 0, e.str("name"))
            seen[e.int("pid")] = (had.count + 1, max(had.cpu, out.cpu[i] ?? 0), had.name)
        }
        let pids = seen.sorted { ($0.value.count, $0.value.cpu, $1.key) > ($1.value.count, $1.value.cpu, $0.key) }.prefix(Self.chartedProcesses).map(\.key)
        guard !pids.isEmpty else { return out }
        let from = first.addingTimeInterval(-10 * 60), to = min(now(), last.addingTimeInterval(10 * 60))
        guard from < to else { return out }
        let r = processHistory.usage(names: pids.map(String.init), from: from, to: to, by: .cpu)
        guard r.times.count > 1, !r.series.isEmpty else { return out }
        // Asked by pid, a line is named by it: say whose it is, as the process list recorded it (a pid can be reused).
        let recorded = Dictionary(r.members.map { ($0.info.pid, $0.info.name) }, uniquingKeysWith: { a, _ in a })
        func name(_ series: String) -> String { Int(series).flatMap { recorded[$0] }.map { "\($0) (\(series))" } ?? series }
        out.chart = ["by": "cpu", "step_seconds": Int(r.step), "cores": ProcessInfo.processInfo.activeProcessorCount, "times": r.times.map(stamp),
                     "series": r.series.map { s -> [String: Any] in
                         ["name": name(s.name), "cpu_percent": s.points.map { Self.tenth($0.cpu) }, "memory_bytes": s.points.map { Int64($0.memory.rounded()) },
                          "written_bytes_per_second": s.points.map { Int64($0.disk.rounded()) }]
                     }]
        out.words = ["CPU of their processes from \(show(r.times[0])) to \(show(r.times[r.times.count - 1])), 100% is one core:"]
            + r.series.map { s in
                let v = s.points.map(\.cpu), top = v.indices.max { v[$0] < v[$1] } ?? 0
                return "- \(name(s.name)): highest \(String(format: "%.1f", v[top]))% at \(show(r.times[top])), average \(String(format: "%.1f", v.reduce(0, +) / Double(max(1, v.count))))%"
            }
        return out
    }
}
