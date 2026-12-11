import Darwin
import Foundation

/// What each MCP tool answers: text for a model, and the same facts as data for whoever draws them (MCPTools.swift
/// has their shapes).
extension MCPServer {
    // MARK: Saved data

    func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }


    func patterns() -> (entries: [SignatureEntry], rules: [String: SignatureEntry]) {
        guard let saved = SignatureStore.readSaved(from: data.support) else { return ([], [:]) }   // snapshot + journal
        return (saved.entries, Dictionary(saved.processRules.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }))
    }

    func status(_ e: SignatureEntry, _ rules: [String: SignatureEntry]) -> SignatureStatus {
        if e.status != .unclassified { return e.status }
        return rules[SignatureBuilder.processRuleKey(kind: e.kind, process: e.process)]?.status ?? .unclassified
    }

    func stories(includeDismissed: Bool) -> [Story] {
        guard let data = Vault.shared.read(data.support.appendingPathComponent("stories.json")),
              let list = try? decoder().decode([Story].self, from: data) else { return [] }
        return list.filter { includeDismissed || !$0.dismissed }.sorted { $0.lastSeen > $1.lastSeen }
    }

    func domains() -> [DomainRecord] {
        guard let data = Vault.shared.read(data.support.appendingPathComponent("domains.json")),
              let list = try? decoder().decode([DomainRecord].self, from: data) else { return [] }
        return list
    }

    func isNewDomain(_ r: DomainRecord) -> Bool {
        !r.baseline && !r.known && now().timeIntervalSince(r.firstSeen) < 24 * 3600
    }

    // MARK: Tool bodies

    func agentSessions() -> MCPAnswer {
        let sessions = AgentSessions.readSaved(from: data.support)
        guard !sessions.isEmpty else {
            return MCPAnswer(text: "No agent sessions seen (Hostwatch lists them while it runs).", data: ["agents": [Any]()])
        }
        let text = sessions.map { s in
            let state = s.ended.map { "ended \(show($0))" } ?? "live"
            return "pid \(s.id) \(s.name)\(s.sessionID.isEmpty ? "" : " (session \(s.sessionID))"): started \(show(s.started)), \(state), "
                + "\(s.launches) launches, \(s.files) file opens, \(s.connections) connections, \(s.newPatterns) new patterns, "
                + "\(s.pids.count) processes" + (s.cwd.isEmpty ? "" : ", in \(s.cwd)")
        }.joined(separator: "\n")
        return MCPAnswer(text: text, data: ["agents": sessions.map { s in
            var row: [String: Any] = ["pid": s.id, "name": s.name, "started": stamp(s.started), "live": s.isLive, "launches": s.launches, "files": s.files,
                                      "connections": s.connections, "new_patterns": s.newPatterns, "processes": s.pids.count]
            if !s.sessionID.isEmpty { row["session_id"] = s.sessionID }
            if !s.cwd.isEmpty { row["folder"] = s.cwd }
            if let ended = s.ended { row["ended"] = stamp(ended) }
            return row
        }])
    }

    func overview() -> MCPAnswer {
        let (entries, rules) = patterns()
        var counts: [SignatureStatus: Int] = [:]
        var highNew = 0
        for e in entries {
            let s = status(e, rules)
            counts[s, default: 0] += 1
            if s == .unclassified && e.risk == .high { highNew += 1 }
        }
        let open = stories(includeDismissed: false)
        let doms = domains()
        let files = HistoryFiles.list(in: data.history)
        let bytes = files.reduce(Int64(0)) { $0 + HistoryFiles.diskSize(data.history.appendingPathComponent($1.name)) }
        let from = files.first.flatMap { Self.fileStart($0.name) }
        var lines = ["Hostwatch \(version) — read-only view of this Mac's recorded activity",
                     "Collector: \(Self.collectorListening() ? "running (\(CollectorSocket.path))" : "not running")",
                     "Patterns: \(entries.count) total · \(counts[.unclassified, default: 0]) new (\(highNew) high-risk) · "
                        + "\(counts[.suspicious, default: 0]) suspicious · \(counts[.dangerous, default: 0]) dangerous · "
                        + "\(counts[.safe, default: 0]) safe",
                     "Stories: \(open.count) open" + (open.first.map { " · latest: [\($0.severity.rawValue)] \($0.title)" } ?? ""),
                     "Domains: \(doms.count) known · \(doms.filter(isNewDomain).count) new in the last 24 h",
                     "History: \(files.count) files, \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) on disk"
                        + (from.map { " since \(show($0))" } ?? ""),
                     "AI engine: \(AIEngine.load().title)"]
        if let s = open.first {
            lines.append("Tip: get_story id \"1\" shows \(s.title).")
        }
        var out: [String: Any] = [
            "version": version, "collector_running": Self.collectorListening(),
            "patterns": ["total": entries.count, "new": counts[.unclassified, default: 0], "new_high_risk": highNew,
                         "suspicious": counts[.suspicious, default: 0], "dangerous": counts[.dangerous, default: 0], "safe": counts[.safe, default: 0]],
            "open_stories": open.count, "domains": doms.count, "new_domains": doms.filter(isNewDomain).count,
            "history_bytes": bytes, "ai_engine": AIEngine.load().title,
        ]
        if let from { out["history_since"] = stamp(from) }
        if let s = open.first { out["latest_story"] = row(s, number: 1) }
        return MCPAnswer(text: lines.joined(separator: "\n"), data: out)
    }

    /// A verified collector socket exists. (No connection: the collector only accepts the app.)
    static func collectorListening() -> Bool { CollectorSocket.check() == .ok }

    func searchEvents(_ args: [String: Any]) throws -> MCPAnswer {
        let limit = min(max((args["limit"] as? NSNumber)?.intValue ?? 50, 1), 300)
        let since = try parseTime(args["since"] as? String, default: now().addingTimeInterval(-86400))!
        let until = try parseTime(args["until"] as? String, default: now())!
        let query = (args["query"] as? String).map { expandHome($0) } ?? ""
        let kind = args["kind"] as? String
        let pid = (args["pid"] as? NSNumber)?.intValue
        var terms: [Term] = []
        if !query.isEmpty { terms.append(Term(text: query)) }
        if let kind { terms.append(Term(exact: "\"kind\":\"\(kind)\"")) }
        if let pid { terms.append(Term.pids([pid])) }
        let scan = scanHistory(since: since, until: until, limit: limit, terms: terms, match: { e in
            (kind == nil || e.str("kind") == kind) && (pid == nil || e.int("pid") == pid)
        })
        let use = eventCPU(scan.events)
        var out = ["\(scan.events.count) event(s) between \(show(since)) and \(show(until)), newest first"
                   + (scan.events.count == limit ? " (limit \(limit) reached)" : "") + ". CPU is its process's at that moment:"]
        out += scan.events.enumerated().map { i, e in line(e) + (use.cpu[i].map { String(format: "  ·  %.1f%% CPU", $0) } ?? "") }
        out += use.words
        if scan.budgetHit { out.append("… stopped after reading the per-query history budget; use a shorter time range.") }
        if scan.events.isEmpty { out.append("Nothing found. Try a longer range (since: \"7d\") or a shorter query.") }
        var found: [String: Any] = ["since": stamp(since), "until": stamp(until), "events": scan.events.enumerated().map { i, e in
            var r = row(e)
            if let cpu = use.cpu[i] { r["cpu_percent"] = Self.tenth(cpu) }
            return r
        }]
        found.merge(use.chart) { a, _ in a }
        // More where these came from: ask again with `until` set to this.
        if scan.events.count == limit, let oldest = scan.events.last {
            found["older_until"] = stamp(oldest.date)
            out.append("For older ones, ask again with until: \"\(stamp(oldest.date))\".")
        }
        if scan.budgetHit { found["truncated"] = true }
        return MCPAnswer(text: out.joined(separator: "\n"), data: found)
    }

    func searchPatterns(_ args: [String: Any]) -> MCPAnswer {
        let (entries, rules) = patterns()
        let limit = min(max((args["limit"] as? NSNumber)?.intValue ?? 50, 1), 300)
        let query = (args["query"] as? String).map { expandHome($0).lowercased() } ?? ""
        let wanted = args["status"] as? String
        let risk = (args["risk"] as? String).flatMap { r in PatternRisk.allCases.first { "\($0)" == r } }
        let kind = (args["kind"] as? String).flatMap(EventKind.init(rawValue:))
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let q = query.replacingOccurrences(of: home.lowercased(), with: "~")
        var rows = entries.filter { e in
            let s = status(e, rules)
            let statusOK: Bool
            switch wanted {
            case "new": statusOK = s == .unclassified
            case "flagged": statusOK = s == .suspicious || s == .dangerous
            case let w?: statusOK = s.rawValue == w
            case nil: statusOK = true
            }
            return statusOK && (risk == nil || e.risk == risk) && (kind == nil || e.kind == kind)
                && (q.isEmpty || e.process.lowercased().contains(q) || e.pattern.lowercased().contains(q)
                    || e.exampleName.lowercased().contains(q))
        }
        switch args["sort"] as? String {
        case "count": rows.sort { $0.count > $1.count }
        case "first_seen": rows.sort { $0.firstSeen > $1.firstSeen }
        default: rows.sort { $0.lastSeen > $1.lastSeen }
        }
        var out = ["\(rows.count) pattern(s)" + (rows.count > limit ? ", showing \(limit)" : "") + ":"]
        for e in rows.prefix(limit) {
            let s = status(e, rules)
            let who = e.source.map { " · \($0)" + (e.note.map { ": \($0)" } ?? "") } ?? ""
            out.append("[\(s == .unclassified ? "new" : s.rawValue)/\(e.risk)] \(e.kind.rawValue)  "
                       + "\(displayProcessName(e.process)) → \(e.pattern)  · \(e.count)× · first \(show(e.firstSeen)) · "
                       + "last \(show(e.lastSeen))\(who)  · example: \(e.exampleTarget)")
        }
        return MCPAnswer(text: out.joined(separator: "\n"), data: ["total": rows.count, "patterns": rows.prefix(limit).map { e in
            let s = status(e, rules)
            var row: [String: Any] = ["kind": e.kind.rawValue, "process": displayProcessName(e.process), "pattern": e.pattern,
                                      "status": s == .unclassified ? "new" : s.rawValue, "risk": "\(e.risk)", "count": e.count,
                                      "first_seen": stamp(e.firstSeen), "last_seen": stamp(e.lastSeen), "example": Self.cut(e.exampleTarget, 400)]
            if let by = e.source { row["decided_by"] = by }
            if let note = e.note { row["note"] = note }
            return row
        }])
    }

    func row(_ s: Story, number: Int?) -> [String: Any] {
        var out: [String: Any] = ["id": s.id.uuidString.lowercased(), "severity": s.severity.rawValue, "title": s.title, "summary": s.summary, "score": s.score,
                                  "steps": s.steps.count, "first_seen": stamp(s.firstSeen), "last_seen": stamp(s.lastSeen), "dismissed": s.dismissed]
        if let number { out["number"] = number }
        return out
    }

    func listStories(_ args: [String: Any]) -> MCPAnswer {
        let list = stories(includeDismissed: (args["include_dismissed"] as? Bool) ?? false)
        guard !list.isEmpty else {
            return MCPAnswer(text: "No stories. A story appears when several suspicious steps happen in one process tree.", data: ["stories": [Any]()])
        }
        var out = ["\(list.count) stor\(list.count == 1 ? "y" : "ies"), newest first:"]
        for (i, s) in list.enumerated() {
            out.append("#\(i + 1) [\(s.severity.rawValue)\(s.dismissed ? ", dismissed" : "")] \(s.title)  · score \(s.score)"
                       + "  · \(s.summary)  · \(s.steps.count) steps  · last \(show(s.lastSeen))  · id \(s.id.uuidString.prefix(8))")
        }
        return MCPAnswer(text: out.joined(separator: "\n"), data: ["stories": list.enumerated().map { row($1, number: $0 + 1) }])
    }

    func getStory(_ args: [String: Any]) throws -> MCPAnswer {
        let raw = (args["id"] as? String ?? (args["id"] as? NSNumber)?.stringValue ?? "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased()
        let list = stories(includeDismissed: true).sorted { ($0.dismissed ? 1 : 0, $1.lastSeen) < ($1.dismissed ? 1 : 0, $0.lastSeen) }
        let story: Story?
        if raw.count <= 3, let n = Int(raw) {               // a list number, never an id prefix
            story = n >= 1 && n <= list.count ? list[n - 1] : nil
        } else {
            story = list.first { $0.id.uuidString.lowercased().hasPrefix(raw) && !raw.isEmpty }
        }
        guard let s = story else { throw ToolError("No story \"\(raw)\". Use a number from list_stories.") }
        var out = ["[\(s.severity.rawValue)] \(s.title)  · score \(s.score)",
                   "Origin: \(s.originName) (\(s.origin.rawValue)) \(s.originPath)",
                   "Stages: \(s.summary)", "First \(show(s.firstSeen)) · last \(show(s.lastSeen))", "", "Steps:"]
        for step in s.steps {
            out.append("\(show(step.date))  [\(step.stage.title)]  \(step.name) (pid \(step.pid) ← \(step.ppid))  "
                       + "\(step.detail)  — \(step.note)")
        }
        if !s.techniques.isEmpty { out += ["", "ATT&CK techniques, in order: " + s.techniques.map(\.label).joined(separator: " → ")] }
        return MCPAnswer(text: out.joined(separator: "\n"), data: [
            "story": row(s, number: nil), "origin": s.originName, "techniques": s.techniques.map(\.label),
            "timeline": s.steps.map { step -> [String: Any] in
                ["time": stamp(step.date), "stage": step.stage.title, "process": step.name, "pid": step.pid, "parent_pid": step.ppid,
                 "detail": Self.cut(step.detail, 600), "note": step.note]
            }])
    }

    func listDomains(_ args: [String: Any]) -> MCPAnswer {
        let onlyNew = (args["only_new"] as? Bool) ?? false
        let limit = min(max((args["limit"] as? NSNumber)?.intValue ?? 50, 1), 300)
        let q = (args["query"] as? String)?.lowercased() ?? ""
        let rows = domains()
            .filter { (!onlyNew || isNewDomain($0))
                && (q.isEmpty || $0.domain.contains(q) || $0.hosts.contains { $0.contains(q) }
                    || $0.programs.contains { $0.lowercased().contains(q) }) }
            .sorted { $0.firstSeen > $1.firstSeen }
        var out = ["\(rows.count) domain(s)" + (onlyNew ? " first contacted in the last 24 h" : "") + ", newest first:"]
        func word(_ r: DomainRecord) -> String { isNewDomain(r) ? "new" : r.known ? "known" : r.baseline ? "baseline" : "seen" }
        for r in rows.prefix(limit) {
            let status = isNewDomain(r) ? "NEW" : word(r)
            out.append("\(r.domain)  [\(status)]  · first \(show(r.firstSeen)) · last \(show(r.lastSeen)) · \(r.count) connection(s)"
                       + " · hosts: \(r.hosts.joined(separator: ", ")) · programs: \(r.programs.joined(separator: ", "))")
        }
        return MCPAnswer(text: out.joined(separator: "\n"), data: ["total": rows.count, "domains": rows.prefix(limit).map { r -> [String: Any] in
            ["domain": r.domain, "status": word(r), "connections": r.count, "hosts": r.hosts, "programs": r.programs,
             "first_seen": stamp(r.firstSeen), "last_seen": stamp(r.lastSeen)]
        }])
    }

    func processTree(_ args: [String: Any]) throws -> MCPAnswer {
        guard let pid = (args["pid"] as? NSNumber)?.intValue, pid > 0 else { throw ToolError("pid must be above 0.") }
        let since = try parseTime(args["since"] as? String, default: now().addingTimeInterval(-86400))!
        // All process starts in the range (cheap prefilter), newest kept per pid.
        let execs = scanHistory(since: since, until: now(), limit: 100_000,
                                terms: [Term(exact: "\"kind\":\"exec\"")], match: { _ in true }).events
        // PIDs are reused: an ancestor is the latest start of that pid *before* its child started.
        var starts: [Int: [HistoryEvent]] = [:]
        for e in execs.reversed() { starts[e.int("pid"), default: []].append(e) }   // oldest → newest
        func start(of p: Int, before date: Date) -> HistoryEvent? {
            starts[p]?.last { $0.date <= date }
        }
        func describe(_ p: Int, _ e: HistoryEvent?) -> String {
            if let e { return "\(p)  \(e.str("target"))\(e.str("args").isEmpty ? "" : "  ·  \(e.str("args"))")  (started \(show(e.date)))" }
            return "\(p)  (started before the recorded range)"
        }
        let me = start(of: pid, before: now())
        var out = ["Process \(me.map { describe(pid, $0) } ?? Self.liveProcess(pid).map { "\(pid)  \($0.command)  (running)" } ?? describe(pid, nil))",
                   "", "Ancestors (parent first):"]
        func relative(_ p: Int, _ command: String, _ started: Date?) -> [String: Any] {
            let path = command.components(separatedBy: "  ·  ")[0]
            var row: [String: Any] = ["pid": p, "name": path.isEmpty ? "?" : (path as NSString).lastPathComponent]
            if !command.isEmpty { row["command"] = Self.cut(command, 400) }
            if let started { row["started"] = stamp(started) }
            return row
        }
        func command(_ e: HistoryEvent) -> String { e.str("args").isEmpty ? e.str("target") : "\(e.str("target"))  ·  \(e.str("args"))" }
        var above: [[String: Any]] = []
        var child = me, current = pid
        for _ in 0..<12 {
            var parentPid = child?.int("ppid") ?? 0
            var parent: HistoryEvent?
            var live: (ppid: Int, command: String, started: Date)?
            if parentPid == 0, let l = Self.liveProcess(current) { parentPid = l.ppid }
            guard parentPid > 1 else { break }
            let childStart = child?.date ?? now()
            parent = start(of: parentPid, before: childStart)
            if parent == nil, let l = Self.liveProcess(parentPid), l.started <= childStart { live = l }
            if let parent { out.append("  ↑ " + describe(parentPid, parent)); above.append(relative(parentPid, command(parent), parent.date)) }
            else if let live {
                out.append("  ↑ \(parentPid)  \(live.command)  (running since \(show(live.started)))")
                above.append(relative(parentPid, live.command, live.started))
            }
            else { out.append("  ↑ " + describe(parentPid, nil)); above.append(relative(parentPid, "", nil)); break }
            child = parent
            current = parentPid
            if parent == nil { break }
        }
        // Children: started by this pid during this process's lifetime (until the pid's next start).
        let lifeStart = me?.date ?? .distantPast
        let lifeEnd = starts[pid]?.first { $0.date > lifeStart && $0.int("ppid") != pid }?.date ?? .distantFuture
        let children = execs.filter { $0.int("ppid") == pid && $0.date >= lifeStart && $0.date < lifeEnd }
            .sorted { $0.date < $1.date }
        out.append("")
        out.append("Children (\(children.count)):")
        out += children.prefix(40).map { "  ↓ \($0.int("pid"))  \($0.str("target"))\($0.str("args").isEmpty ? "" : "  ·  \($0.str("args"))")  (\(show($0.date)))" }
        let own = scanHistory(since: since, until: now(), limit: 30, terms: [Term.pids([pid])],
                              match: { $0.int("pid") == pid && $0.str("kind") != "exec"
                                       && $0.date >= lifeStart && $0.date < lifeEnd }).events
        out.append("")
        out.append("Recent connections and file activity (\(own.count)):")
        out += own.map { "  " + line($0) }
        let mine = me.map { relative(pid, command($0), $0.date) } ?? relative(pid, Self.liveProcess(pid)?.command ?? "", Self.liveProcess(pid)?.started)
        return MCPAnswer(text: out.joined(separator: "\n"), data: [
            "process": mine, "ancestors": above, "children": children.prefix(40).map { relative($0.int("pid"), command($0), $0.date) },
            "events": own.map(row)])
    }
}
