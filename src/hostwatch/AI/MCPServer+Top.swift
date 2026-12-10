import Foundation

/// The processes that use the most: now, at a moment, or over a time range.
extension MCPServer {
    enum TopBy: String, CaseIterable { case cpu, memory, disk }

    struct TopRow: Equatable {
        var info: RunningProcessInfo
        /// What it is ranked by: percent of one core or CPU seconds, bytes, bytes a second or bytes.
        var value: Double
        var ended = false
    }

    /// The largest first. What can't be measured, or used nothing, isn't in a ranking.
    static func top(_ rows: [TopRow], limit: Int) -> [TopRow] {
        Array(rows.filter { $0.value > 0 }.sorted { ($0.value, $1.info.pid) > ($1.value, $0.info.pid) }.prefix(limit))
    }

    func topProcesses(_ args: [String: Any]) throws -> MCPAnswer {
        let by = (args["by"] as? String).flatMap(TopBy.init) ?? .cpu
        let limit = min(max((args["limit"] as? NSNumber)?.intValue ?? 5, 1), 50)
        if args["since"] != nil { return try topOver(args, by: by, limit: limit) }
        let at = min(try parseTime(args["at"] as? String, default: now())!, now())
        guard let shot = processHistory.snapshot(at: at) else {
            throw ToolError("No process list was recorded within three minutes before \(show(at)). Hostwatch records one a minute while the collector runs and history is on.")
        }
        let rows = shot.processes.compactMap { p -> TopRow? in
            let value: Double? = switch by { case .cpu: p.cpu; case .memory: Double(p.mem); case .disk: p.writeRate }
            return value.map { TopRow(info: p, value: $0) }
        }
        let found = Self.top(rows, limit: limit)
        let live = now().timeIntervalSince(shot.recordedAt) < ProcessHistory.maxAge
        let words = found.enumerated().map { i, r in
            let use: String = switch by {
            case .cpu: String(format: "%.1f%% CPU", r.value)
            case .memory: Self.bytes(r.info.mem)
            case .disk: "\(Self.bytes(Int64(r.value)))/s written"
            }
            return "\(i + 1). \(use)  \(line(r.info))"
        }
        let head = "Most \(by.rawValue) at \(show(shot.recordedAt)), of \(shot.processes.count) processes"
            + (by == .cpu ? ". 100% is one core, this Mac has \(ProcessInfo.processInfo.activeProcessorCount)" : "") + ":"
        return answer(head, words, found, by: by, from: nil, at: shot.recordedAt, live: live) { r in
            var d: [String: Any] = ["cpu_seconds": Self.tenth(r.info.cpuTime), "memory_bytes": r.info.mem]
            if let cpu = r.info.cpu { d["cpu_percent"] = Self.tenth(cpu) }
            if let rate = r.info.writeRate { d["written_bytes_per_second"] = Int64(rate) }
            return d
        }
    }

    /// What each process used in the range, from the first list that had it to the last.
    private func topOver(_ args: [String: Any], by: TopBy, limit: Int) throws -> MCPAnswer {
        let since = try parseTime(args["since"] as? String, default: now().addingTimeInterval(-86400))!
        let until = min(try parseTime(args["until"] as? String, default: now())!, now())
        guard since < until else { throw ToolError("since must be before until.") }
        let listed = processHistory.processes(from: since, to: until)
        guard !listed.isEmpty else { throw ToolError("No process lists were recorded in this range.") }
        let last = listed.map(\.last).max() ?? 0
        let rows = listed.map { p -> TopRow in
            let inside = p.info.start >= p.first
            var info = p.info
            info.cpuTime = max(0, info.cpuTime - (inside ? 0 : p.cpuAtFirst))
            info.written = info.written.map { max(0, $0 - (inside ? 0 : p.writtenAtFirst ?? 0)) }
            info.mem = p.maxMem
            let value: Double = switch by { case .cpu: info.cpuTime; case .memory: Double(info.mem); case .disk: Double(info.written ?? 0) }
            return TopRow(info: info, value: value, ended: p.last < last)
        }
        let found = Self.top(rows, limit: limit)
        let words = found.enumerated().map { i, r in
            let use: String = switch by {
            case .cpu: String(format: "%.1f s of CPU", r.value)
            case .memory: "up to \(Self.bytes(r.info.mem))"
            case .disk: "\(Self.bytes(Int64(r.value))) written"
            }
            return "\(i + 1). \(use)  \(line(r.info))"
        }
        let live = now().timeIntervalSince1970 - last < ProcessHistory.maxAge
        return answer("Most \(by.rawValue) between \(show(since)) and \(show(until)), of \(listed.count) processes:", words, found, by: by,
                      from: since, at: until, live: live) { r in
            var d: [String: Any] = ["cpu_seconds": Self.tenth(r.info.cpuTime), "memory_bytes": r.info.mem]
            if let written = r.info.written { d["written_bytes"] = written }
            return d
        }
    }

    private func line(_ p: RunningProcessInfo) -> String {
        "\(p.pid)  \(p.name) (\(p.user), parent \(p.ppid))  \(p.path)"
            + (p.args.isEmpty || p.args == p.path ? "" : "  ·  " + Self.cut(p.args, 160))
    }

    private func answer(_ head: String, _ words: [String], _ found: [TopRow], by: TopBy, from: Date?, at: Date, live: Bool,
                        use: (TopRow) -> [String: Any]) -> MCPAnswer {
        var data: [String: Any] = ["by": by.rawValue, "at": stamp(at), "processes": found.map { r -> [String: Any] in
            let p = r.info
            var d: [String: Any] = ["pid": p.pid, "name": p.name, "path": p.path, "command": Self.cut(p.args, 400), "user": p.user,
                                    "parent_pid": p.ppid, "running": live && !r.ended]
            if p.start > 0 { d["started"] = stamp(Date(timeIntervalSince1970: p.start)) }
            return d.merging(use(r)) { a, _ in a }
        }]
        if let from { data["since"] = stamp(from) }
        return MCPAnswer(text: ([head] + (words.isEmpty ? ["Nothing measured used any."] : words)).joined(separator: "\n"), data: data)
    }
}
