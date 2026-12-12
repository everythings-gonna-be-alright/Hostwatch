import Foundation

/// What protection did, what was decided, who is on the network: read from the files the app saves.
extension MCPServer {
    private func saved<T: Decodable>(_ file: String, _ type: T.Type, dates: JSONDecoder.DateDecodingStrategy) -> T? {
        guard let raw = Vault.shared.read(data.support.appendingPathComponent(file)) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = dates
        return try? d.decode(type, from: raw)
    }

    private func count(_ args: [String: Any]) -> Int { min(max((args["limit"] as? NSNumber)?.intValue ?? 50, 1), 300) }

    func protectionFindings(_ args: [String: Any]) -> MCPAnswer {
        let onlyStopped = args["stopped"] as? Bool ?? false
        let all = (saved("protection-findings.json", [ProtectionFinding].self, dates: .secondsSince1970) ?? [])
            .filter { !onlyStopped || ($0.enforced && $0.verdict == .block) }
            .sorted { $0.lastSeen > $1.lastSeen }
        var out = [all.isEmpty ? "Protection has nothing on its list." : "\(all.count) finding(s), newest first:"]
        func word(_ f: ProtectionFinding) -> String { f.verdict == .block ? (f.enforced ? "stopped" : "would stop") : f.verdict == .ask ? "asks" : "allows" }
        out += all.prefix(count(args)).map {
            "[\(word($0))] \($0.area.rawValue)  \($0.name) → \($0.pattern)  · \($0.count)× · last \(show($0.lastSeen))  · \($0.reason)"
        }
        return MCPAnswer(text: out.joined(separator: "\n"), data: ["total": all.count, "findings": all.prefix(count(args)).map { f -> [String: Any] in
            ["area": f.area.rawValue, "program": f.name, "pattern": f.pattern, "verdict": f.verdict.rawValue, "enforced": f.enforced, "reason": f.reason,
             "count": f.count, "first_seen": stamp(f.firstSeen), "last_seen": stamp(f.lastSeen)]
        }])
    }

    func decisionLog(_ args: [String: Any]) throws -> MCPAnswer {
        let since = try parseTime(args["since"] as? String, default: now().addingTimeInterval(-86_400))!
        let q = (args["query"] as? String)?.lowercased() ?? ""
        let d = decoder()
        let all = Vault.shared.lines(of: data.support.appendingPathComponent("decisions.jsonl"))
            .compactMap { try? d.decode(LoggedDecision.self, from: $0) }
            .filter { $0.date >= since && (q.isEmpty || "\($0.action) \($0.subject) \($0.place)".lowercased().contains(q)) }
            .sorted { $0.date > $1.date }
        func who(_ d: LoggedDecision) -> String { d.by?.title ?? "By you" }
        var out = [all.isEmpty ? "No decisions since \(show(since))." : "\(all.count) decision(s) since \(show(since)), newest first:"]
        out += all.prefix(count(args)).map { "\(show($0.date))  \($0.area.title)  \($0.action): \($0.subject)  (\($0.place.isEmpty ? "" : $0.place + ", ")\(who($0)))" }
        return MCPAnswer(text: out.joined(separator: "\n"), data: ["total": all.count, "decisions": all.prefix(count(args)).map { d -> [String: Any] in
            var row: [String: Any] = ["time": stamp(d.date), "area": d.area.title, "action": d.action, "subject": d.subject, "place": d.place, "by": who(d)]
            if let allow = d.allow { row["allowed"] = allow }
            return row
        }])
    }

    func networkDevices() -> MCPAnswer {
        struct Map: Decodable { var devices: [MapDevice]; var inbound: [MapInbound]; var networks: [String]?; var blockedAddresses: [String]? }
        let map = saved("network-map.json", Map.self, dates: .secondsSince1970)
        let devices = (map?.devices ?? []).sorted { $0.lastSeen > $1.lastSeen }
        let tries = (map?.inbound ?? []).sorted { $0.lastSeen > $1.lastSeen }
        // Seen in the last ten minutes before the newest sighting: the map is saved once a minute at most.
        let latest = devices.first?.lastSeen ?? .distantPast
        func here(_ d: MapDevice) -> Bool { latest.timeIntervalSince(d.lastSeen) < 600 }
        let blocked = Set(map?.blockedAddresses ?? [])
        var out = ["\(devices.count) device(s):"]
        out += devices.prefix(100).map { d in
            "\(d.title)\(d.kind.isEmpty ? "" : " (\(d.kind))")  \(d.ip)  · first \(show(d.firstSeen)) · last \(show(d.lastSeen))"
                + (d.mine ? " · yours" : "") + (d.blocked == true ? " · blocked" : "")
        }
        out.append("\(tries.count) address(es) tried to connect to this Mac:")
        out += tries.prefix(100).map { t in
            "\(t.remote) → port \(t.port)\(t.listener.isEmpty ? "" : " (\(t.listener))")  · \(t.count)× · \(t.refused) refused · last \(show(t.lastSeen))"
                + (blocked.contains(t.remote) ? " · blocked" : "")
        }
        return MCPAnswer(text: out.joined(separator: "\n"), data: [
            "devices": devices.prefix(100).map { d -> [String: Any] in
                ["name": d.title, "kind": d.kind, "address": d.ip, "here": here(d), "yours": d.mine, "blocked": d.blocked == true,
                 "first_seen": stamp(d.firstSeen), "last_seen": stamp(d.lastSeen)]
            },
            "attempts": tries.prefix(100).map { t -> [String: Any] in
                ["remote": t.remote, "port": t.port, "program": t.listener, "count": t.count, "refused": t.refused,
                 "first_seen": stamp(t.firstSeen), "last_seen": stamp(t.lastSeen)]
            }])
    }

    /// Connections the firewall stopped without asking, with why and who decided: "who blocked gmail.com, and when".
    func blockedConnections(_ args: [String: Any]) -> MCPAnswer {
        struct Map: Decodable { var outgoing: [MapConnection]? }
        let query = (args["query"] as? String ?? "").lowercased()
        let list = (saved("network-map.json", Map.self, dates: .secondsSince1970)?.outgoing ?? [])
            .filter { $0.blocked && (query.isEmpty || [$0.program, $0.path, $0.group, $0.ip].contains { $0.lowercased().contains(query) }) }
            .sorted { ($0.block?.at ?? $0.lastSeen) > ($1.block?.at ?? $1.lastSeen) }
        let mode = FirewallMode(rawValue: UserDefaults.standard.string(forKey: "firewallMode") ?? "")
        let stops = mode == .ask || mode == .strict
        var out = [list.isEmpty ? "No connection was blocked\(query.isEmpty ? "" : " matching \"\(query)\"") in the last 7 days."
                   : "\(list.count) blocked connection(s), newest first" + (stops ? ":" : ". The firewall is not on Ask or Strict now, so these were blocked earlier:")]
        out += list.prefix(count(args)).map { c in
            "\(c.program) → \(c.group)\(c.group == c.ip ? "" : " (\(c.ip))")  · \(c.block?.why ?? "blocked before Hostwatch kept the reason")"
                + "  · last \(show(c.block?.at ?? c.lastSeen))"
        }
        return MCPAnswer(text: out.joined(separator: "\n"), data: [
            "total": list.count, "firewall_stops_now": stops,
            "connections": list.prefix(count(args)).map { c -> [String: Any] in
                ["program": c.program, "destination": c.group, "address": c.ip, "why": c.block?.why ?? "",
                 "last_blocked": stamp(c.block?.at ?? c.lastSeen), "pattern": c.block?.patternKey ?? ""]
            }])
    }

    func listRules() -> MCPAnswer {
        let rules = saved("rules.json", [LearnedRule].self, dates: .iso8601) ?? []
        guard !rules.isEmpty else { return MCPAnswer(text: "No rules yet.", data: ["rules": [Any]()]) }
        let text = rules.map { "[\($0.action.rawValue)\($0.isActive ? "" : ", paused: \($0.pausedReason ?? "")")] \($0.name)  · \($0.matcherText)  · \($0.rationale)" }
        return MCPAnswer(text: text.joined(separator: "\n"), data: ["rules": rules.map { r -> [String: Any] in
            var row: [String: Any] = ["name": r.name, "action": r.action.rawValue, "kind": r.kind?.rawValue ?? "any", "program": r.process,
                                      "pattern": r.pattern, "active": r.isActive, "why": r.rationale]
            if let why = r.pausedReason { row["paused_because"] = why }
            return row
        }])
    }

    func threatHits(_ args: [String: Any]) -> MCPAnswer {
        let hits = (saved("intel/hits.json", [ThreatHit].self, dates: .deferredToDate) ?? []).sorted { $0.date > $1.date }
        var out = [hits.isEmpty ? "Nothing on this Mac matched a threat list." : "\(hits.count) match(es), newest first:"]
        out += hits.prefix(count(args)).map {
            "\(show($0.date))  \($0.indicator) (\($0.summary))  \($0.process.isEmpty ? "" : "by \($0.process) (pid \($0.pid))")  · \($0.confident(for: $0.path) ? "proof" : "a sign")"
        }
        return MCPAnswer(text: out.joined(separator: "\n"), data: ["total": hits.count, "hits": hits.prefix(count(args)).map { h -> [String: Any] in
            ["time": stamp(h.date), "kind": h.kind.rawValue, "indicator": h.indicator, "source": h.source, "detail": h.detail, "process": h.process,
             "pid": h.pid, "sure": h.confident(for: h.path)]
        }])
    }
}
