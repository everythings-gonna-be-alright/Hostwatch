import Foundation
import Testing
@testable import Hostwatch

/// Found events with what their processes used: each one's CPU at its moment, the chart, and Time Travel to open.
@MainActor @Suite struct EventCPUTests {
    private let t0 = 1_800_000_000.0

    private func proc(_ pid: Int, start: Double = -600, cpu: Double) -> RunningProcessInfo {
        RunningProcessInfo(pid: pid, ppid: 1, start: t0 + start, uid: 501, user: "alex", name: "p\(pid)", path: "/usr/bin/p\(pid)",
                           args: "", cpu: nil, cpuTime: cpu, mem: 100, threads: 1, written: 0)
    }
    private func feed(_ m: inout MomentCPU, _ lists: [(Double, [RunningProcessInfo])]) {
        for (minute, list) in lists { m.add(t0 + minute * 60, Dictionary(uniqueKeysWithValues: list.map { ($0.pid, $0) })) }
    }

    @Test func eachMomentGetsItsProcessesRateBetweenTheListsAroundIt() {
        // In the given order, not by time: 1 busy, 2 started in between, 3 never in two lists, 1 before any list.
        var m = MomentCPU([(t0 + 90, 1), (t0 + 30, 1), (t0 + 100, 2), (t0 + 70, 3), (t0 - 30, 1)])
        feed(&m, [(0, [proc(1, cpu: 10)]), (1, [proc(1, cpu: 40)]), (2, [proc(1, cpu: 46), proc(2, start: 80, cpu: 20)])])
        #expect(m.done)
        #expect(m.cpu[1] == 50 && abs((m.cpu[0] ?? 0) - 10) < 0.01)       // 30 s of 60, then 6 s of 60
        #expect(m.cpu[2] == 50)                                            // 20 s in its 40 s
        #expect(m.cpu[3] == nil && m.cpu[4] == nil)                        // short-lived, and before Hostwatch listed anything
        var reused = MomentCPU([(t0 + 30, 1)])
        feed(&reused, [(0, [proc(1, cpu: 900)]), (1, [proc(1, start: -10, cpu: 5)])])
        #expect(reused.cpu[0] == nil)                                      // another process with the same pid: no rate
    }

    @Test func theAnswerShowsCPUOpensTimeTravelAndDrawsTheChart() throws {
        let t = ["2026-12-11T10:00:00.000Z", "2026-12-11T10:01:00.000Z"]
        let data: [String: Any] = ["since": t[0], "until": t[1], "by": "cpu", "step_seconds": 60, "cores": 8, "times": t,
            "events": [["time": "2026-12-11T10:00:30.000Z", "kind": "exec", "process": "node", "pid": 7, "parent_pid": 1, "path": "/x", "detail": "node a.js", "cpu_percent": 92.4],
                       ["time": "2026-12-11T10:00:40.000Z", "kind": "net", "process": "curl", "pid": 8, "parent_pid": 1, "path": "/y", "detail": "example.com"]],
            "series": [["name": "node (7)", "cpu_percent": [80, 92.4], "memory_bytes": [1, 2], "written_bytes_per_second": [0, 0]]]]
        let r = try #require(AssistantResult(tool: "search_events", data: JSONSerialization.data(withJSONObject: data)))
        #expect(r.rows[0].badge == .init(text: "92% CPU", tone: .attention) && r.rows[1].badge == nil)
        // Opened, a row says it all, from the record: to the second, the command, the process and its parent, the CPU then.
        #expect(r.rows[0].facts.map(\.label) == ["When", "Started", "Process", "Path", "Parent", "CPU then"])
        #expect(r.rows[0].facts[1] == .init(label: "Started", value: "node a.js", data: true) && r.rows[0].facts[2].value == "node (7)")
        #expect(r.rows[1].facts.map(\.label).contains("Connected to"))
        if case .moment(let at) = r.rows[0].target { #expect(at == r.rows[0].date) } else { Issue.record("not Time Travel") }
        let chart = try #require(r.chart)
        #expect(chart.by == "cpu" && chart.lines.map(\.name) == ["node (7)"] && chart.times.count == 2 && chart.until > chart.since)
        // The model can ask for a moment too, never one still to come.
        #expect(AssistantCall(tool: "open", arguments: #"{"time": "2026-12-10T10:00:30Z"}"#).target == .moment(Date(timeIntervalSince1970: 1_796_896_830)))
        #expect(AssistantCall(tool: "open", arguments: #"{"time": "2999-01-01T00:00:00Z"}"#).target == nil)
    }
}
