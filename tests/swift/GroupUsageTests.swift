import Foundation
import SwiftUI
import Testing
@testable import Hostwatch

/// An app's or a group's use over time: who belongs, how use is worked out of the minute lists, and what is drawn.
@MainActor @Suite struct GroupUsageTests {
    private let from = Date(timeIntervalSince1970: 1_800_000_000)

    private func proc(_ pid: Int, _ name: String, _ path: String = "", start: Double = -600, cpu: Double, mem: Int64 = 100, written: Int64 = 0) -> RunningProcessInfo {
        RunningProcessInfo(pid: pid, ppid: 1, start: 1_800_000_000 + start, uid: 501, user: "alex", name: name, path: path.isEmpty ? "/usr/bin/\(name)" : path,
                           args: "", cpu: nil, cpuTime: cpu, mem: mem, threads: 1, written: written)
    }
    private func run(_ names: [String], minutes: Double = 10, by: MCPServer.TopBy = .cpu, limit: Int = 6,
                     _ lists: [(Double, [RunningProcessInfo])]) -> GroupUsage.Result {
        var u = GroupUsage(names: names, from: from, to: from.addingTimeInterval(minutes * 60))
        for (m, list) in lists { u.add(from.timeIntervalSince1970 + m * 60, Dictionary(uniqueKeysWithValues: list.map { ($0.pid, $0) })) }
        return u.finish(by: by, limit: limit)
    }
    private let chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
    private let helper = "/Applications/Google Chrome.app/Contents/Frameworks/x/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper"

    @Test func namesMeanPrograms() {
        func line(_ p: RunningProcessInfo, _ names: [String]) -> String? { GroupUsage.series(of: p, names: names) }
        let main = proc(1, "Google Chrome", chrome, cpu: 0), part = proc(2, "Google Chrome Helper", helper, cpu: 0)
        #expect(line(main, ["chrome"]) == "Google Chrome" && line(part, ["chrome"]) == "Google Chrome Helper")      // one app: its parts
        #expect(line(part, ["Chrome", "Slack"]) == "Chrome" && line(proc(3, "node", cpu: 0), ["Chrome", "Slack"]) == nil)
        #expect(line(part, []) == "Google Chrome")                                                                  // none: a line per app
        #expect(line(proc(77, "x", cpu: 0), ["77"]) == "x")
        #expect(!GroupUsage.matches("anode", "node") && GroupUsage.matches("swift-frontend", "front") && GroupUsage.matches("anode node", "node"))
    }

    @Test func useIsTheDifferenceBetweenLists() {
        let r = run(["chrome"], [
            (0, [proc(1, "Google Chrome", chrome, cpu: 100, written: 1_000), proc(9, "other", cpu: 5)]),
            (1, [proc(1, "Google Chrome", chrome, cpu: 130, mem: 300, written: 7_000), proc(2, "Google Chrome Helper", helper, start: 30, cpu: 6, mem: 50)]),
        ])
        #expect(r.times.count == 1 && r.series.map(\.name) == ["Google Chrome", "Google Chrome Helper"])
        #expect(r.series[0].points == [.init(cpu: 50, memory: 300, disk: 100)] && r.series[1].points[0].cpu == 10)  // new: all of its time
        #expect(r.total[0].cpu == 60 && r.members.map(\.info.pid) == [1, 2] && r.members[0].cpuSeconds == 30 && r.running == 2)
    }

    /// A reused pid is another process, a silence is a gap, and an old process listed for the first time isn't a spike.
    @Test func nothingIsMadeUp() {
        let r = run(["x"], [(0, [proc(1, "x", cpu: 500)]), (1, [proc(1, "x", start: 40, cpu: 3)]), (6, [proc(1, "x", start: 40, cpu: 303)]),
                            (7, [proc(1, "x", start: 40, cpu: 303), proc(2, "x", cpu: 9_000)])])
        #expect(r.times.count == 2 && r.series[0].points.map(\.cpu) == [5, 0])
        #expect(r.members.first { $0.info.pid == 2 }?.cpuSeconds == 0)
    }

    @Test func longRangesAverageAndTheRestIsOther() {
        let day = run(["x"], minutes: 1_440, [(0, [proc(1, "x", cpu: 0)]), (1, [proc(1, "x", cpu: 60)]), (3, [proc(1, "x", cpu: 60)])])
        #expect(day.step == 1_440 && day.times.count == 1 && abs(day.series[0].points[0].cpu - 100.0 / 3) < 0.01)     // by time, not by list
        let many = (1...9).map { i in proc(i, "p\(i)", cpu: 0) }, later = (1...9).map { i in proc(i, "p\(i)", cpu: Double(i)) }
        let r = run([], limit: 4, [(0, many), (1, later)])
        #expect(r.series.map(\.name) == ["p9", "p8", "p7", "p6", "Other"] && abs(r.series[4].points[0].cpu - 25) < 0.01)
        #expect(r.members.filter { $0.series == "Other" }.count == 5)
        #expect(run(["a", "b"], [(0, [proc(1, "a", cpu: 0), proc(2, "b", cpu: 0)]), (1, [proc(1, "a", cpu: 9), proc(2, "b", cpu: 0)])]).series.count == 2)
    }

    // MARK: Drawn

    private func result(cut: Bool = false) throws -> AssistantResult {
        let t = ["2026-12-11T10:00:30.000Z", "2026-12-11T10:01:30.000Z", "2026-12-11T10:02:30.000Z"]
        let data: [String: Any] = ["title": "Chrome, Slack", "by": "memory", "since": "2026-12-11T10:00:00.000Z", "until": "2026-12-11T11:00:00.000Z", "step_seconds": 60,
            "cores": 10, "times": cut ? Array(t.prefix(2)) : t, "total": 40,
            "series": ["Chrome", "Slack"].map { ["name": $0, "cpu_percent": [10, 20.5, 0], "memory_bytes": [1_000_000, 2_000_000, 3_000_000], "written_bytes_per_second": [0, 0, 5]] as [String: Any] },
            "processes": [["pid": 7, "name": "Slack", "path": "/x", "command": "", "series": "Slack", "running": true, "cpu_seconds": 3, "memory_bytes": 3_000_000, "written_bytes": 1]]]
        return try #require(AssistantResult(tool: "process_usage", data: JSONSerialization.data(withJSONObject: data)))
    }

    @Test func theChartComesFromTheRecords() throws {
        let r = try result(), chart = try #require(r.chart)
        #expect(chart.by == "memory" && chart.times.count == 3 && chart.lines.map(\.name) == ["Chrome", "Slack"] && chart.lines[0].cpu == [10, 20.5, 0])
        #expect(r.rows[0].group == "Slack" && r.page == .highlight(.processes([7], by: "memory")) && r.total == 40 && !r.isEmpty)
        #expect(try result(cut: true).chart == nil)                                   // values that fit no time aren't drawn
        let cpu = chart.model("cpu", version: 1), memory = chart.model("memory", version: 2)
        #expect(cpu.stackPeak == 41 && cpu.format(cpu.scale(41, true)) == "100%" && cpu.lines[1].color == memory.lines[1].color)
        #expect(memory.format(memory.scale(1.7 * 1_073_741_824, true)) == "2 GB")
        #expect(ResourcePlot.minutes(600) == 2 && ResourcePlot.minutes(1_800) == 5 && ResourcePlot.minutes(3_600) == 15 && ResourcePlot.minutes(86_400) == 240 && ResourcePlot.minutes(604_800) == 1_440)
    }

    /// At the side panel's width nothing is cut off, and the card doesn't widen it.
    @Test func theCardFitsThePanel() throws {
        let host = NSHostingController(rootView: UsageCard(usage: try #require(try result().chart)) { _ in }.hostwatchStyle())
        let size = host.sizeThatFits(in: CGSize(width: 324, height: 600))
        #expect(size.width <= 324 && size.height > 200, "\(size)")
    }
}
