import Foundation

/// An app's or a group of programs' use over time, as numbers for a model and lines for a chart.
extension MCPServer {
    static let mostPrograms = 8, usageRows = 30

    func processUsage(_ args: [String: Any]) throws -> MCPAnswer {
        let by = (args["by"] as? String).flatMap(TopBy.init) ?? .cpu
        let since = try parseTime(args["since"] as? String, default: now().addingTimeInterval(-3600))!
        let until = min(try parseTime(args["until"] as? String, default: now())!, now())
        guard since < until else { throw ToolError("since must be before until.") }
        guard until.timeIntervalSince(since) <= 7 * 86_400 + 60 else { throw ToolError("A week at most. Ask for a shorter range.") }
        var names: [String] = []
        for name in (args["programs"] as? String ?? "").split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) })
        where !name.isEmpty && !names.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) { names.append(name) }
        guard names.count <= Self.mostPrograms else { throw ToolError("\(Self.mostPrograms) programs at most.") }

        let r = processHistory.usage(names: names, from: since, to: until, by: by)
        guard r.lastList > 0 else { throw ToolError("No process lists were recorded in this range. Hostwatch records one a minute while the collector runs and history is on.") }
        guard !r.members.isEmpty else {
            throw ToolError("Nothing named \(names.joined(separator: ", ")) was running between \(show(since)) and \(show(until)). find_processes searches command lines too.")
        }
        guard !r.times.isEmpty else { throw ToolError("Only one process list in this range: use needs two. Ask for a longer range.") }

        let live = now().timeIntervalSince1970 - r.lastList < ProcessHistory.maxAge
        let cores = ProcessInfo.processInfo.activeProcessorCount
        func amount(_ v: Double) -> String {
            switch by { case .cpu: String(format: "%.1f%% CPU", v); case .memory: Self.bytes(Int64(v)); case .disk: Self.bytes(Int64(v)) + "/s written" }
        }
        func facts(_ points: [GroupUsage.Use]) -> String {
            let v = points.map { $0.value(by) }
            let top = v.indices.max { v[$0] < v[$1] }!
            return "average \(amount(v.reduce(0, +) / Double(v.count))), highest \(amount(v[top])) at \(show(r.times[top])), last \(amount(v.last!))"
        }
        let minutes = Int(r.step / 60)
        let title = names.isEmpty ? "All programs" : names.joined(separator: ", ")
        var out = ["\(title) between \(show(since)) and \(show(until)), \(r.members.count) processes"
                   + (live ? ", \(r.running) running now" : "") + ". Each point is \(minutes == 1 ? "a minute" : "the average of \(minutes) minutes")."
                   + (by == .cpu ? " 100% is one core, this Mac has \(cores)." : ""),
                   "Together: " + facts(r.total)]
        if r.series.count > 1 { out += r.series.map { "- \($0.name): " + facts($0.points) } }
        out.append("Processes that started and ended between two minute lists aren't counted. Hostwatch draws this as a chart.")

        func whole(_ v: Double) -> Int64 { Int64(v.rounded()) }
        let members = r.members.prefix(Self.usageRows).map { m -> [String: Any] in
            ["pid": m.info.pid, "name": m.info.name, "path": Self.cut(m.info.path, 160), "command": Self.cut(m.info.args, 120), "series": m.series,
             "running": live && m.last >= r.lastList, "cpu_seconds": Self.tenth(m.cpuSeconds), "memory_bytes": m.peakMemory,
             "written_bytes": whole(m.written)]
        }
        return MCPAnswer(text: out.joined(separator: "\n"), data: [
            "title": title, "by": by.rawValue, "since": stamp(since), "until": stamp(until), "step_seconds": Int(r.step), "cores": cores,
            "times": r.times.map(stamp),
            "series": r.series.map { s -> [String: Any] in
                ["name": s.name, "cpu_percent": s.points.map { Self.tenth($0.cpu) }, "memory_bytes": s.points.map { whole($0.memory) },
                 "written_bytes_per_second": s.points.map { whole($0.disk) }]
            },
            "total": r.members.count, "processes": members,
        ])
    }
}
