import Darwin
import Foundation

/// Processes over time: which ran, and one process's life.
extension MCPServer {
    // MARK: Processes over time

    var processHistory: ProcessHistory { ProcessHistory(directory: data.history) }

    static func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .memory) }
    static func tenth(_ n: Double) -> Double { (n * 10).rounded() / 10 }
    /// Shortened after masking: half a secret no longer looks like one, and would slip through.
    static func cut(_ s: String, _ n: Int) -> String { s.count > n ? String(EvidenceGatherer.redactSecrets(s).prefix(n)) + "…" : s }

    func findProcesses(_ args: [String: Any]) throws -> MCPAnswer {
        let limit = min(max((args["limit"] as? NSNumber)?.intValue ?? 50, 1), 300)
        let since = try parseTime(args["since"] as? String, default: now().addingTimeInterval(-86400))!
        let until = min(try parseTime(args["until"] as? String, default: now())!, now())
        guard since < until else { throw ToolError("since must be before until.") }
        let query = (args["query"] as? String).map { expandHome($0).trimmingCharacters(in: .whitespaces) } ?? ""
        let q = query.lowercased(), qPid = Int(query)
        func matches(_ name: String, _ path: String, _ args: String, _ user: String, _ pid: Int) -> Bool {
            q.isEmpty || qPid == pid || name.lowercased().contains(q) || path.lowercased().contains(q)
                || args.lowercased().contains(q) || user.lowercased() == q
        }
        struct Row { var pid: Int; var start: Double; var line: String; var data: [String: Any] }
        var rows: [String: Row] = [:]
        let listed = processHistory.processes(from: since, to: until)
        let lastList = listed.map(\.last).max() ?? 0
        for p in listed where matches(p.info.name, p.info.path, p.info.args, p.info.user, p.info.pid) {
            let i = p.info
            let start = i.start > 0 ? i.start : p.first
            let running = p.last >= lastList && until.timeIntervalSince1970 - p.last < 180
            var facts = ["started \(show(Date(timeIntervalSince1970: start)))",
                         running ? "still running" : "last seen \(show(Date(timeIntervalSince1970: p.last)))",
                         String(format: "CPU %.1f s", max(0, i.cpuTime - (i.start >= p.first ? 0 : p.cpuAtFirst))),
                         "mem ≤ \(Self.bytes(p.maxMem))"]
            if let w = i.written, w - (i.start >= p.first ? 0 : p.writtenAtFirst ?? 0) > 0 {
                facts.append("wrote \(Self.bytes(w - (i.start >= p.first ? 0 : p.writtenAtFirst ?? 0)))")
            }
            var data: [String: Any] = ["pid": i.pid, "name": i.name, "path": i.path, "command": Self.cut(i.args, 400), "user": i.user, "parent_pid": i.ppid,
                                       "started": stamp(Date(timeIntervalSince1970: start)), "running": running,
                                       "cpu_seconds": Self.tenth(max(0, i.cpuTime - (i.start >= p.first ? 0 : p.cpuAtFirst))), "peak_memory_bytes": p.maxMem]
            if !running { data["ended"] = stamp(Date(timeIntervalSince1970: p.last)) }
            if let w = i.written { data["written_bytes"] = max(0, w - (i.start >= p.first ? 0 : p.writtenAtFirst ?? 0)) }
            rows["\(i.pid)-\(Int(start))"] = Row(pid: i.pid, start: start, line:
                "\(i.pid)  \(i.name) (\(i.user), parent \(i.ppid))  " + facts.joined(separator: " · ")
                + "\n    \(i.path)" + (i.args.isEmpty || i.args == i.path ? "" : "  ·  " + Self.cut(i.args, 160)), data: data)
        }
        // Starts the minute lists missed (lived under a minute, or before lists were recorded).
        var terms = [Term(exact: "\"kind\":\"exec\"")]
        if !query.isEmpty, qPid == nil { terms.append(Term(text: query)) }
        if let qPid { terms.append(Term.pids([qPid])) }
        let execs = scanHistory(since: since, until: until, limit: 2000, terms: terms) { e in
            matches(e.str("name"), e.str("target"), e.str("args"), "", e.int("pid"))
        }.events
        for e in execs {
            let pstart = (e.fields["pstart"] as? NSNumber)?.doubleValue ?? 0
            let start = pstart > 0 ? pstart : e.date.timeIntervalSince1970
            let known = rows.values.contains { $0.pid == e.int("pid") && abs($0.start - start) < 2 }
            guard !known else { continue }
            rows["\(e.int("pid"))-\(Int(start))"] = Row(pid: e.int("pid"), start: start, line:
                "\(e.int("pid"))  \(e.str("name")) (parent \(e.int("ppid")))  started \(show(e.date)) · not in a minute list (ran < 1 min, or before lists began)"
                + "\n    \(e.str("target"))" + (e.str("args").isEmpty ? "" : "  ·  " + Self.cut(e.str("args"), 160)),
                data: ["pid": e.int("pid"), "name": e.str("name"), "path": e.str("target"), "command": Self.cut(e.str("args"), 400),
                       "parent_pid": e.int("ppid"), "started": stamp(e.date), "running": false])
        }
        let sorted = rows.values.sorted { $0.start > $1.start }
        var out = ["\(sorted.count) process(es) ran between \(show(since)) and \(show(until))"
                   + (query.isEmpty ? "" : " matching \"\(query)\"") + ", newest start first"
                   + (sorted.count > limit ? " (first \(limit))" : "") + ":"]
        out += sorted.prefix(limit).map(\.line)
        if listed.isEmpty { out.append("(No minute process lists in this range: only recorded starts are shown.)") }
        if sorted.isEmpty { out.append("Nothing found. Try a longer range or a shorter query.") }
        return MCPAnswer(text: out.joined(separator: "\n"), data: ["since": stamp(since), "until": stamp(until), "total": sorted.count,
                                                                   "processes": sorted.prefix(limit).map(\.data)])
    }

    func traceProcess(_ args: [String: Any]) throws -> MCPAnswer {
        guard let pid = (args["pid"] as? NSNumber)?.intValue, pid > 0 else { throw ToolError("pid must be above 0.") }
        let at = min(try parseTime(args["at"] as? String, default: now())!, now())
        let withChildren = args["children"] as? Bool ?? true
        let limit = min(max((args["limit"] as? NSNumber)?.intValue ?? 50, 1), 300)
        // Which run: the minute list at `at` knows its start (then only seconds of history are read); otherwise its
        // latest recorded start before `at`, looked for in widening windows (reading days of history is slow).
        let listed = processHistory.snapshot(at: at)?.processes.first { $0.pid == pid }
        func execOf(_ p: Int, from: Date, to: Date) -> HistoryEvent? {
            scanHistory(since: from, until: to, limit: 1, terms: [Term(exact: "\"kind\":\"exec\""), Term.pids([p])]) {
                $0.int("pid") == p }.events.first
        }
        var exec: HistoryEvent?
        if let listed, listed.start > 0 {
            let s = Date(timeIntervalSince1970: listed.start)
            exec = execOf(pid, from: s.addingTimeInterval(-5), to: s.addingTimeInterval(5))
        } else {
            for back: TimeInterval in [600, 3600, 21_600, 86_400, 604_800] where exec == nil {
                exec = execOf(pid, from: at.addingTimeInterval(-back), to: at)
            }
        }
        var start: Date
        if let listed, listed.start > 0, exec.map({ listed.start > $0.date.timeIntervalSince1970 + 2 }) ?? true {
            start = Date(timeIntervalSince1970: listed.start)            // started before the recorded starts
        } else if let exec {
            start = Date(timeIntervalSince1970: ((exec.fields["pstart"] as? NSNumber)?.doubleValue).flatMap { $0 > 0 ? $0 : nil }
                         ?? exec.date.timeIntervalSince1970)
        } else {
            throw ToolError("No recorded run of pid \(pid) at or before \(show(at)). find_processes lists what ran when.")
        }
        // Its end: last minute list it was in, or the pid's next start (reused), or still running.
        let samples = processHistory.samples(pid: pid, start: start.timeIntervalSince1970, from: start.addingTimeInterval(-60), to: now())
        let lastSample = samples.last.map { Date(timeIntervalSince1970: $0.t) }
        let running = lastSample.map { now().timeIntervalSince($0) < 180 } ?? false
        let end: Date
        if running {
            end = now()
        } else if let lastSample {
            end = min(lastSample.addingTimeInterval(60), now())          // gone by the next list
        } else {
            // Never in a minute list (lived under a minute): until the pid's next start, looked for in 6 h only
            // (searching everything since would read all of history for a pid that's never reused).
            let horizon = min(start.addingTimeInterval(6 * 3600), now())
            let nextRun = scanHistory(since: start.addingTimeInterval(2), until: horizon, limit: 1,
                                      terms: [Term(exact: "\"kind\":\"exec\""), Term.pids([pid])]) {
                $0.int("pid") == pid && $0.int("ppid") != pid }.events.last
            end = nextRun?.date ?? horizon
        }
        // Its child tree and activity: the last 6 h of its life at most (a process running for days would mean
        // reading days of history); resources below cover all of it (the minute lists are cheap).
        let window = max(start.addingTimeInterval(-2), end.addingTimeInterval(-6 * 3600))
        let capped = window > start.addingTimeInterval(-2)
        let execs: [HistoryEvent] = withChildren
            ? scanHistory(since: window, until: end, limit: 100_000, terms: [Term(exact: "\"kind\":\"exec\"")]) { _ in true }.events.reversed()
            : []
        var startsByPid: [Int: [HistoryEvent]] = [:]
        for e in execs { startsByPid[e.int("pid"), default: []].append(e) }
        let me = startsByPid[pid]?.last { $0.date <= start.addingTimeInterval(2) }
        let info = samples.last?.info ?? listed
        var out = ["Process \(pid)  \(me?.str("name") ?? info?.name ?? "?")  \(me?.str("target") ?? info?.path ?? "")",
                   "Command: " + Self.cut(me?.str("args") ?? info?.args ?? "", 300),
                   "Ran: \(show(start)) → " + (running ? "still running" : show(end))
                       + (info.map { " · user \($0.user)" } ?? "")]
        // Ancestors: from the minute list at its start (cheap), else recorded starts just before it.
        let atStart = processHistory.snapshot(at: start.addingTimeInterval(60))?.processes ?? []
        var byPid = Dictionary(atStart.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        var chain: [String] = [], above: [[String: Any]] = []
        var ppid = me?.int("ppid") ?? info?.ppid ?? 0, before = start
        for _ in 0..<8 where ppid > 1 {
            if let p = byPid[ppid] {
                chain.append("\(ppid) \(p.name)")
                above.append(["pid": ppid, "name": p.name])
                ppid = p.ppid; before = Date(timeIntervalSince1970: p.start)
            } else if let e = execOf(ppid, from: before.addingTimeInterval(-900), to: before) {
                chain.append("\(ppid) \(e.str("name"))")
                above.append(["pid": ppid, "name": e.str("name")])
                ppid = e.int("ppid"); before = e.date
            } else {
                let name = Self.liveProcess(ppid).map { ($0.command as NSString).lastPathComponent } ?? "?"
                chain.append("\(ppid) \(name)")
                above.append(["pid": ppid, "name": name])
                break
            }
        }
        byPid.removeAll()
        out.append("Started by: " + (chain.isEmpty ? "launchd or unknown" : chain.joined(separator: " ← ")))
        // Child tree: started by a member while it ran.
        var members: [Int: Date] = [pid: start]
        var tree: [(depth: Int, e: HistoryEvent)] = []
        var depth: [Int: Int] = [pid: 0]
        if withChildren {
            for e in execs where e.date >= start && e.date <= end {                    // oldest first
                guard let parentStart = members[e.int("ppid")], e.date >= parentStart, e.int("pid") != pid else { continue }
                members[e.int("pid")] = e.date
                let d = (depth[e.int("ppid")] ?? 0) + 1
                depth[e.int("pid")] = d
                tree.append((d, e))
            }
        }
        out.append("Children: \(tree.count)")
        out += tree.prefix(30).map { String(repeating: "  ", count: $0.depth) + "↳ \($0.e.int("pid")) \($0.e.str("name"))  \(show($0.e.date))  "
            + Self.cut($0.e.str("args").isEmpty ? $0.e.str("target") : $0.e.str("args"), 140) }
        if tree.count > 30 { out.append("  … \(tree.count - 30) more") }
        // Resources over its life (minute lists).
        if let first = samples.first, let last = samples.last {
            // CPU % between consecutive lists (lists store CPU time, not a rate).
            let peakCPU = zip(samples, samples.dropFirst()).map { a, b in
                b.t > a.t ? max(0, b.info.cpuTime - a.info.cpuTime) / (b.t - a.t) * 100 : 0
            }.max() ?? 0
            let peakMem = samples.map(\.info.mem).max() ?? 0
            let wrote = (last.info.written ?? 0) - (first.info.written ?? 0)
            out.append(String(format: "Resources (%d minute lists): CPU time %.1f s, peak %.0f%% · memory peak %@ · wrote %@",
                              samples.count, last.info.cpuTime, peakCPU, Self.bytes(peakMem), Self.bytes(max(0, wrote))))
        } else {
            out.append("Resources: not in any minute process list (ran under a minute, or before lists were recorded).")
        }
        // Activity of the process (and its tree): a summary of everything, then the latest lines in order. A huge
        // tree (launchd's is every process) is followed for the process and its first 200 descendants only.
        let followed = [pid] + tree.prefix(200).map { $0.e.int("pid") }
        if tree.count > 200 { out.append("(Activity: the process and its first 200 descendants of \(tree.count).)") }
        members = members.filter { followed.contains($0.key) }
        let pids = Array(members.keys)
        if capped { out.append("(Children and activity: its last 6 h, since \(show(window)); older: search_events with pid and since.)") }
        let all = scanHistory(since: max(start, window), until: end, limit: 20_000,
                              terms: pids.count <= 4 ? [Term.pids(pids)] : [], pids: Set(pids)) { e in
            guard let since = members[e.int("pid")] else { return false }
            return e.date >= since
        }
        var counts: [String: Int] = [:], hosts: [String: Int] = [:], folders: [String: Int] = [:]
        for e in all.events {
            counts[e.str("kind"), default: 0] += 1
            if e.str("kind") == "net" { hosts[e.str("host").isEmpty ? e.str("target") : e.str("host"), default: 0] += 1 }
            if e.str("kind") == "file" { folders[(e.str("target") as NSString).deletingLastPathComponent, default: 0] += 1 }
        }
        func top(_ d: [String: Int]) -> String {
            d.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key) ×\($0.value)" }.joined(separator: ", ")
        }
        out.append("Activity: \(counts["exec", default: 0]) starts · \(counts["net", default: 0]) connections · \(counts["file", default: 0]) file opens"
                   + (all.events.count >= 20_000 ? " (first 20,000 counted)" : ""))
        if !hosts.isEmpty { out.append("  hosts: " + top(hosts)) }
        if !folders.isEmpty { out.append("  folders: " + top(folders)) }
        let timeline = all.events.prefix(limit).reversed()
        out.append("Timeline (\(all.events.count > limit ? "latest \(limit) of \(all.events.count)" : "\(all.events.count)"), oldest first):")
        out += timeline.map { "  " + Self.cut(line($0), 200) }
        if all.budgetHit { out.append("… stopped after the per-query history budget.") }
        func counted(_ d: [String: Int]) -> [[String: Any]] { d.sorted { $0.value > $1.value }.prefix(6).map { ["name": $0.key, "count": $0.value] } }
        var process: [String: Any] = ["pid": pid, "name": me?.str("name") ?? info?.name ?? "?", "path": me?.str("target") ?? info?.path ?? "",
                                      "command": Self.cut(me?.str("args") ?? info?.args ?? "", 600), "parent_pid": me?.int("ppid") ?? info?.ppid ?? 0,
                                      "started": stamp(start), "running": running]
        if let user = info?.user { process["user"] = user }
        if !running { process["ended"] = stamp(end) }
        if let last = samples.last {
            process["cpu_seconds"] = Self.tenth(last.info.cpuTime)
            process["peak_memory_bytes"] = samples.map(\.info.mem).max() ?? 0
            process["written_bytes"] = max(0, (last.info.written ?? 0) - (samples.first?.info.written ?? 0))
        }
        // At most 60 points: enough for a line, however long it ran.
        let pace = max(1, samples.count / 60)
        let points = samples.enumerated().filter { $0.offset % pace == 0 || $0.offset == samples.count - 1 }.map(\.element)
        let usage = zip(points, points.dropFirst()).map { a, b -> [String: Any] in
            ["time": stamp(Date(timeIntervalSince1970: b.t)), "memory_bytes": b.info.mem,
             "cpu_percent": b.t > a.t ? Self.tenth(max(0, b.info.cpuTime - a.info.cpuTime) / (b.t - a.t) * 100) : 0]
        }
        var found: [String: Any] = [
            "process": process, "ancestors": above, "child_count": tree.count,
            "children": tree.prefix(30).map { t -> [String: Any] in
                ["pid": t.e.int("pid"), "name": t.e.str("name"), "depth": t.depth, "started": stamp(t.e.date),
                 "command": Self.cut(t.e.str("args").isEmpty ? t.e.str("target") : t.e.str("args"), 300)]
            },
            "usage": usage, "starts": counts["exec", default: 0], "connections": counts["net", default: 0], "file_opens": counts["file", default: 0],
            "hosts": counted(hosts), "folders": counted(folders), "events": timeline.map(row)]
        if all.budgetHit { found["truncated"] = true }
        return MCPAnswer(text: out.joined(separator: "\n"), data: found)
    }

    static func liveProcess(_ pid: Int) -> (ppid: Int, command: String, started: Date)? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(Int32(pid), PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        var buf = [CChar](repeating: 0, count: 4096)
        let n = proc_pidpath(Int32(pid), &buf, UInt32(buf.count))
        return (Int(info.pbi_ppid), n > 0 ? String(cBuffer: buf) : "?",
                Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec)))
    }

    func signingInfo(_ args: [String: Any]) throws -> MCPAnswer {
        guard let raw = args["path"] as? String, !raw.isEmpty else { throw ToolError("path is required.") }
        let path = expandHome(raw)
        let cache = SigningCache.shared
        guard let id = cache.identity(path) else { throw ToolError("Not an absolute path: \(raw)") }
        if id.missing {
            return MCPAnswer(text: "\(path): file not found (deleted after running?)", data: ["path": path, "missing": true])
        }
        let valid = SigningCache.validateNow(path)
        let text = [
            path,
            "Signer: \(id.label)" + (id.teamID.map { " · Team ID \($0)" } ?? ""),
            "Signed: \(id.signed) · ad-hoc: \(id.adhoc) · Apple: \(id.apple) · quarantined: \(id.quarantined)",
            "Signature valid: " + (valid.map { $0 ? "yes" : "NO — the binary no longer matches its signature" } ?? "n/a (unsigned)"),
            "Trusted by Hostwatch: \(cache.trusts(path, id) ? "yes" : "no")",
            "Replaced at this path: " + (cache.swapReason(path) ?? "no change seen"),
            "CDHash: \(id.cdhash ?? "-")",
        ].joined(separator: "\n")
        var found: [String: Any] = ["path": path, "missing": false, "signer": id.label, "signed": id.signed, "adhoc": id.adhoc, "apple": id.apple,
                                    "quarantined": id.quarantined, "trusted": cache.trusts(path, id)]
        if let team = id.teamID { found["team_id"] = team }
        if let valid { found["valid"] = valid }
        if let swap = cache.swapReason(path) { found["replaced"] = swap }
        return MCPAnswer(text: text, data: found)
    }
}
