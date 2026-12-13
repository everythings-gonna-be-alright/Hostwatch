import Foundation

/// What a lookup found, ready to draw: rows to filter and open, figures, a line over time. Made by Hostwatch from a
/// tool's `structuredContent`, never from the model's words, so what you click is what was recorded (ADR 0036).
struct AssistantResult: Equatable, Sendable {
    enum Tone: Sendable { case danger, attention, good, quiet }

    struct Badge: Equatable, Sendable {
        var text: String
        var tone = Tone.quiet
    }

    struct Row: Equatable, Identifiable, Sendable {
        var id = 0
        var symbol: String
        var title: String
        var detail: String
        var date: Date?
        /// Shown at the end when there is no time: "12×", "4.2 s".
        var figure = ""
        var badge: Badge?
        /// What the filter above the rows sorts by: "Network", "Dangerous".
        var group = ""
        var target: AssistantTarget?
        /// A process that runs: it can be quit from its row.
        var live: Int?
        /// The record as it was read, for a question about it. Evidence, never the person's words.
        var record = ""
        /// What the row opens to show, from the record: label, value, and whether the value is data (monospaced).
        var facts: [Fact] = []
    }

    struct Fact: Equatable, Sendable {
        var label: String
        var value: String
        var data = false
    }

    struct Figure: Equatable, Identifiable, Sendable {
        var value: String
        var label: String
        var tone = Tone.quiet
        var target: AssistantTarget?
        var id: String { label }
    }

    struct Point: Equatable, Identifiable, Sendable {
        var date: Date
        var cpu: Double
        var memory: Double
        var id: Date { date }
    }

    /// The use of an app or a group of programs over time: one line each, drawn stacked.
    struct Usage: Equatable, Sendable {
        struct Line: Equatable, Sendable {
            var name: String
            var cpu: [Double], memory: [Double], disk: [Double]          // one for each of `times`
        }
        var by: String                       // shown first: "cpu", "memory" or "disk"
        var since: Date, until: Date
        var step: TimeInterval
        var cores: Int
        var times: [Date]
        var lines: [Line]
    }

    var title: String
    var figures: [Figure] = []
    var rows: [Row] = []
    /// How many there are in all, when the rows are only the first of them.
    var total: Int?
    var usage: [Point] = []
    var chart: Usage?
    /// A traced process as a map: what started it, what it did, why it uses CPU and memory.
    var map: ProcessMap?
    /// The page that shows all of it.
    var page: AssistantTarget?
    /// Questions that come next, in Hostwatch's words.
    var next: [String] = []

    var isEmpty: Bool { rows.isEmpty && figures.isEmpty && chart == nil && map == nil }
    /// The filter's choices, in the order they appear. One group is nothing to choose from.
    var groups: [(name: String, count: Int)] {
        var order: [String] = [], counts: [String: Int] = [:]
        for r in rows where !r.group.isEmpty {
            if counts[r.group] == nil { order.append(r.group) }
            counts[r.group, default: 0] += 1
        }
        return order.count > 1 ? order.map { ($0, counts[$0]!) } : []
    }

    func rows(group: String, text: String) -> [Row] {
        let text = text.trimmingCharacters(in: .whitespaces).lowercased()
        return rows.filter { (group.isEmpty || $0.group == group) && (text.isEmpty || "\($0.title) \($0.detail)".lowercased().contains(text)) }
    }
}

// MARK: - From a tool's data

extension AssistantResult {
    /// One record, read as text that shows on one honest line whatever a program put into it.
    struct Fields {
        let o: [String: Any]
        func text(_ key: String, _ limit: Int = 300) -> String { AssistantTools.plain(o[key] as? String ?? "", limit) }
        func int(_ key: String) -> Int { (o[key] as? NSNumber)?.intValue ?? 0 }
        func double(_ key: String) -> Double { (o[key] as? NSNumber)?.doubleValue ?? 0 }
        func flag(_ key: String) -> Bool { o[key] as? Bool ?? false }
        func date(_ key: String) -> Date? { (o[key] as? String).flatMap { try? Date($0, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true)) } }
        func list(_ key: String) -> [Fields] { (o[key] as? [[String: Any]] ?? []).map(Fields.init) }
        func words(_ key: String) -> String { (o[key] as? [String] ?? []).map { AssistantTools.plain($0, 80) }.joined(separator: ", ") }
        var record: String { String(decoding: (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data(), as: UTF8.self) }
    }

    init?(tool: String, data: Data) {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let f = Fields(o: o)
        switch tool {
        case "hostwatch_overview": self = Self.overview(f)
        case "search_events":
            self.init(title: "Events", rows: f.list("events").map(Self.event), page: .place(.events, search: ""), next: ["Is any of this unusual?"])
            // Their processes' CPU across the time they cover: a list of times is its own range.
            if let times = Self.times(f), let first = times.first, let last = times.last, first < last {
                chart = Self.chart(f, times: times, since: first, until: last.addingTimeInterval(max(60, f.double("step_seconds"))))
            }
        case "search_patterns":
            self.init(title: "Patterns", rows: f.list("patterns").map(Self.pattern), total: f.int("total"), page: .place(.patterns, search: ""),
                      next: ["Which of these should I look at first?"])
        case "list_stories":
            self.init(title: "Stories", rows: f.list("stories").map(Self.story), page: .place(.stories, search: ""), next: ["Which of these should I look at first?"])
        case "get_story": self = Self.storySteps(f)
        case "list_domains":
            self.init(title: "Domains", rows: f.list("domains").map(Self.domain), total: f.int("total"), page: .place(.network, search: ""),
                      next: ["Is any of these unusual for the program that used it?"])
        case "process_tree":
            let chain = f.list("ancestors").reversed().map { Self.relative($0, "Started by") } + [Self.relative(Fields(o: o["process"] as? [String: Any] ?? [:]), "This process")]
            self.init(title: "Process tree", rows: chain + f.list("children").map { Self.relative($0, "Started") } + f.list("events").map(Self.event))
        case "find_processes":
            self.init(title: "Processes", rows: f.list("processes").map(Self.process), total: f.int("total"), page: .place(.runningNow, search: ""))
        case "top_processes":
            let by = f.text("by", 10), found = f.list("processes"), live = found.filter { $0.flag("running") }.map { $0.int("pid") }
            self.init(title: by == "memory" ? "Most memory" : by == "disk" ? "Most written to disk" : "Most CPU", rows: found.map { Self.heavy($0, by: by) },
                      page: live.isEmpty ? nil : .highlight(.processes(live, by: by)), next: ["Is this normal for these programs?"])
        case "process_usage": self = Self.use(f)
        case "trace_process": self = Self.trace(f)
        case "agent_sessions":
            self.init(title: "Agent sessions", rows: f.list("agents").map(Self.agent), page: .place(.agents, search: ""), next: ["Did any of them do something unusual?"])
        case "signing_info": self = Self.signing(f)
        case "protection_findings":
            self.init(title: "Protection", rows: f.list("findings").map(Self.finding), total: f.int("total"), page: .place(.found, search: ""))
        case "decision_log":
            self.init(title: "Decisions", rows: f.list("decisions").map(Self.decision), total: f.int("total"), page: .place(.decisionLog, search: ""))
        case "network_devices":
            self.init(title: "Your network", rows: f.list("attempts").map(Self.attempt) + f.list("devices").map(Self.device), page: .place(.network, search: ""))
        case "blocked_connections":
            self.init(title: "Blocked connections", rows: f.list("connections").map(Self.blocked), total: f.int("total"), page: .place(.network, search: ""),
                      next: ["Should I allow any of these?"])
        case "list_rules": self.init(title: "Rules", rows: f.list("rules").map(Self.rule), page: .place(.rules, search: ""))
        case "threat_hits":
            self.init(title: "Threat-list matches", rows: f.list("hits").map(Self.threat), total: f.int("total"), page: .place(.stories, search: ""))
        default: return nil
        }
        for i in rows.indices { rows[i].id = i }
        if let t = total, t <= rows.count { total = nil }
        if rows.isEmpty { next = [] }
    }

    private static func target(_ kind: String, _ value: String) -> AssistantTarget? { AssistantTarget(kind: kind, value: value) }

    /// An event opens Time Travel at its moment, where it happened among everything else. Its CPU, when its process
    /// ran across two minute lists, is in the badge.
    private static func event(_ f: Fields) -> Row {
        let kind = EventKind(rawValue: f.text("kind")), date = f.date("time")
        let cpu = (f.o["cpu_percent"] as? NSNumber)?.doubleValue
        return Row(symbol: kind?.symbol ?? "circle", title: f.text("process", 60), detail: f.text("detail"), date: date,
                   badge: cpu.map { Badge(text: String(format: $0 < 10 ? "%.1f%% CPU" : "%.0f%% CPU", $0), tone: $0 >= 80 ? .attention : .quiet) },
                   group: kind?.title ?? "", target: date.map(AssistantTarget.moment) ?? target("process", String(f.int("pid"))), record: f.record,
                   facts: eventFacts(f, kind: kind, date: date, cpu: cpu))
    }

    /// An event in full, in the words of the Events page: when to the second, what, who, its parent, where it went.
    static func eventFacts(_ f: Fields, kind: EventKind?, date: Date?, cpu: Double?) -> [Fact] {
        let what = switch kind { case .exec: "Started"; case .net: "Connected to"; case .file: "Opened"; default: "Did" }
        var out: [Fact] = []
        if let date { out.append(Fact(label: "When", value: date.formatted(date: .abbreviated, time: .standard))) }
        out.append(Fact(label: what, value: f.text("detail", 600), data: true))
        if !f.text("host").isEmpty { out.append(Fact(label: "Host", value: f.text("host", 253), data: true)) }
        out.append(Fact(label: "Process", value: "\(f.text("process", 120)) (\(f.int("pid")))"))
        if !f.text("path").isEmpty { out.append(Fact(label: "Path", value: f.text("path", 400), data: true)) }
        if f.int("parent_pid") > 0 { out.append(Fact(label: "Parent", value: String(f.int("parent_pid")))) }
        if let cpu { out.append(Fact(label: "CPU then", value: String(format: "%.1f%% of one core", cpu))) }
        if f.flag("inferred") { out.append(Fact(label: "Note", value: "Inferred: the system didn't report it directly")) }
        return out
    }

    private static func status(_ word: String) -> Badge {
        switch word {
        case "dangerous": Badge(text: "Blocked", tone: .danger)
        case "suspicious": Badge(text: "Suspicious", tone: .attention)
        case "safe": Badge(text: "Safe", tone: .good)
        default: Badge(text: word.prefix(1).uppercased() + word.dropFirst())
        }
    }

    private static func pattern(_ f: Fields) -> Row {
        let badge = status(f.text("status", 20))
        return Row(symbol: EventKind(rawValue: f.text("kind"))?.symbol ?? "square.stack.3d.up", title: f.text("process", 60), detail: f.text("pattern"),
                   figure: "\(f.int("count"))×", badge: badge, group: badge.text, target: .place(.patterns, search: f.text("pattern", 120)), record: f.record)
    }

    private static func story(_ f: Fields) -> Row {
        let badge = status(f.text("severity", 20))
        return Row(symbol: "point.3.connected.trianglepath.dotted", title: f.text("title", 120), detail: f.text("summary"), date: f.date("last_seen"),
                   badge: badge, group: badge.text, target: target("story", f.text("id", 40)), record: f.record)
    }

    private static func storySteps(_ f: Fields) -> AssistantResult {
        let story = Fields(o: f.o["story"] as? [String: Any] ?? [:])
        let badge = status(story.text("severity", 20)), open = target("story", story.text("id", 40))
        return AssistantResult(
            title: story.text("title", 120),
            figures: [Figure(value: badge.text, label: "Severity", tone: badge.tone, target: open), Figure(value: "\(story.int("steps"))", label: "Steps", target: open),
                      Figure(value: "\(story.int("score"))", label: "Score", target: open)],
            rows: f.list("timeline").map { s in
                Row(symbol: "smallcircle.filled.circle", title: s.text("stage", 60), detail: "\(s.text("process", 40)): \(s.text("detail"))", date: s.date("time"),
                    target: target("process", String(s.int("pid"))), record: s.record)
            }, page: open, next: ["Is this story really dangerous?", "What should I do about it?"])
    }

    private static func domain(_ f: Fields) -> Row {
        let new = f.text("status") == "new", programs = f.words("programs")
        return Row(symbol: "network", title: f.text("domain", 120), detail: programs.isEmpty ? "No program recorded" : "Reached by \(programs)", date: f.date("last_seen"),
                   badge: new ? Badge(text: "New", tone: .attention) : nil, group: new ? "New" : "Seen Before", target: target("domain", f.text("domain", 253)),
                   record: f.record)
    }

    private static func relative(_ f: Fields, _ group: String) -> Row {
        Row(symbol: group == "This process" ? "gearshape.2" : group == "Started by" ? "arrow.up" : "arrow.turn.down.right", title: f.text("name", 60),
            detail: f.text("command"), date: f.date("started"), group: group == "This process" ? "" : group,
            target: target("process", String(f.int("pid"))), record: f.record)
    }

    private static func process(_ f: Fields) -> Row {
        var facts: [String] = []
        if f.o["cpu_seconds"] != nil { facts.append(String(format: "CPU %.1f s", f.double("cpu_seconds"))) }
        if f.int("peak_memory_bytes") > 0 { facts.append(bytes(f.int("peak_memory_bytes"))) }
        facts.append(f.text("command").isEmpty ? f.text("path") : f.text("command"))
        return Row(symbol: "gearshape.2", title: f.text("name", 60), detail: facts.joined(separator: " · "), date: f.date("started"),
                   badge: f.flag("running") ? Badge(text: "Running") : nil, group: f.flag("running") ? "Running" : "Ended",
                   target: target("process", String(f.int("pid"))), live: f.flag("running") ? f.int("pid") : nil, record: f.record)
    }

    private static func heavy(_ f: Fields, by: String) -> Row {
        let figure = switch by {
        case "memory": bytes(f.int("memory_bytes"))
        case "disk": f.o["written_bytes_per_second"] != nil ? bytes(f.int("written_bytes_per_second")) + "/s" : bytes(f.int("written_bytes"))
        default: f.o["cpu_percent"] != nil ? String(format: "%.0f%%", f.double("cpu_percent")) : String(format: "%.0f s", f.double("cpu_seconds"))
        }
        return Row(symbol: "gearshape.2", title: f.text("name", 60), detail: f.text("command").isEmpty ? f.text("path") : f.text("command"), figure: figure,
                   target: f.flag("running") ? .highlight(.processes([f.int("pid")], by: by)) : target("process", String(f.int("pid"))),
                   live: f.flag("running") ? f.int("pid") : nil, record: f.record)
    }

    private static func use(_ f: Fields) -> AssistantResult {
        let by = f.text("by", 10), found = f.list("processes"), live = found.filter { $0.flag("running") }.map { $0.int("pid") }
        var out = AssistantResult(title: f.text("title", 120), rows: found.map { p in
            var row = heavy(p, by: by)
            row.group = p.text("series", 60)
            return row
        }, total: f.int("total"), page: live.isEmpty ? nil : .highlight(.processes(live, by: by)), next: ["Is this normal for these programs?"])
        if let times = times(f), let since = f.date("since"), let until = f.date("until"), since < until {
            out.chart = chart(f, times: times, since: since, until: until)
        }
        return out
    }

    private static func times(_ f: Fields) -> [Date]? {
        let times = (f.o["times"] as? [String] ?? []).compactMap { Fields(o: ["t": $0]).date("t") }
        return times.isEmpty ? nil : times
    }

    /// The lines of `series`, nil when one was cut to fit: it would put values at the wrong time, so the rows alone.
    private static func chart(_ f: Fields, times: [Date], since: Date, until: Date) -> Usage? {
        func numbers(_ s: Fields, _ key: String) -> [Double] { (s.o[key] as? [NSNumber] ?? []).map(\.doubleValue) }
        let lines = f.list("series").map {
            Usage.Line(name: $0.text("name", 60), cpu: numbers($0, "cpu_percent"), memory: numbers($0, "memory_bytes"), disk: numbers($0, "written_bytes_per_second"))
        }
        guard !lines.isEmpty, lines.allSatisfy({ [$0.cpu, $0.memory, $0.disk].allSatisfy { $0.count == times.count } }) else { return nil }
        return Usage(by: f.text("by", 10).isEmpty ? "cpu" : f.text("by", 10), since: since, until: until, step: max(60, f.double("step_seconds")),
                     cores: max(1, f.int("cores")), times: times, lines: lines)
    }

    private static func trace(_ f: Fields) -> AssistantResult {
        let p = Fields(o: f.o["process"] as? [String: Any] ?? [:]), me = target("process", String(p.int("pid")))
        let hosts = f.list("hosts").map { h in
            Row(symbol: "network", title: h.text("name", 120), detail: "Connected to", figure: "\(h.int("count"))×", group: "Hosts",
                target: .place(.network, search: h.text("name", 120)), record: h.record)
        }
        var out = AssistantResult(
            title: "\(p.text("name", 60)) (\(p.int("pid")))",
            figures: [Figure(value: "\(f.int("child_count"))", label: "Started", target: me), Figure(value: "\(f.int("connections"))", label: "Connections", target: me),
                      Figure(value: "\(f.int("file_opens"))", label: "Files", target: me)]
                + (p.int("peak_memory_bytes") > 0 ? [Figure(value: bytes(p.int("peak_memory_bytes")), label: "Peak memory", target: me)] : []),
            rows: hosts + f.list("children").map { relative($0, "Started") } + f.list("events").reversed().map(event),
            usage: f.list("usage").compactMap { u in u.date("time").map { Point(date: $0, cpu: u.double("cpu_percent"), memory: u.double("memory_bytes")) } },
            page: me, next: ["Is this normal for this program?"])
        out.map = ProcessMap(trace: f.o)
        return out
    }

    private static func agent(_ f: Fields) -> Row {
        let live = f.flag("live")
        return Row(symbol: "terminal", title: f.text("name", 120), detail: "\(f.int("launches")) launches, \(f.int("files")) files, \(f.int("connections")) connections",
                   date: f.date("started"), badge: live ? Badge(text: "Live") : nil, group: live ? "Live" : "Ended", target: target("agent", String(f.int("pid"))),
                   record: f.record)
    }

    private static func finding(_ f: Fields) -> Row {
        let badge = f.text("verdict") == "block" ? (f.flag("enforced") ? Badge(text: "Stopped", tone: .danger) : Badge(text: "Would Stop", tone: .attention))
            : f.text("verdict") == "ask" ? Badge(text: "Asks") : Badge(text: "Allowed", tone: .good)
        return Row(symbol: f.text("area") == "launches" ? "play.fill" : "doc.text.fill", title: f.text("program", 60), detail: "\(f.text("pattern", 120)). \(f.text("reason", 160))",
                   figure: "\(f.int("count"))×", badge: badge, group: badge.text, target: .place(.found, search: ""), record: f.record)
    }

    private static func decision(_ f: Fields) -> Row {
        let allowed = f.o["allowed"] as? Bool
        return Row(symbol: "checkmark.seal", title: f.text("action", 60), detail: "\(f.text("subject", 160)) · \(f.text("by", 40))", date: f.date("time"),
                   badge: allowed.map { $0 ? Badge(text: "Allowed", tone: .good) : Badge(text: "Blocked", tone: .danger) }, group: f.text("area", 40),
                   target: .place(.decisionLog, search: ""), record: f.record)
    }

    private static func device(_ f: Fields) -> Row {
        Row(symbol: "desktopcomputer", title: f.text("name", 60), detail: [f.text("kind", 60), f.text("address", 60)].filter { !$0.isEmpty }.joined(separator: " · "),
            date: f.date("last_seen"), badge: f.flag("blocked") ? Badge(text: "Blocked", tone: .danger) : f.flag("yours") ? Badge(text: "Yours") : nil,
            group: "Devices", target: .place(.network, search: f.text("address", 60)), record: f.record)
    }

    private static func attempt(_ f: Fields) -> Row {
        let program = f.text("program", 60)
        return Row(symbol: "arrow.down.left", title: f.text("remote", 60), detail: "Port \(f.int("port"))\(program.isEmpty ? "" : ", \(program)") · \(f.int("count"))×, \(f.int("refused")) refused",
                   date: f.date("last_seen"), group: "Tried to Connect", target: .place(.network, search: f.text("remote", 60)), record: f.record)
    }

    /// Who stopped it and why: the sentence the map shows, a click finds the destination there.
    private static func blocked(_ f: Fields) -> Row {
        let destination = f.text("destination", 80)
        return Row(symbol: "nosign", title: "\(f.text("program", 60)) → \(destination)", detail: f.text("why", 200),
                   date: f.date("last_blocked"), badge: Badge(text: "Blocked", tone: .danger), group: "Blocked",
                   target: .place(.network, search: destination), record: f.record)
    }

    private static func rule(_ f: Fields) -> Row {
        let badge = f.flag("active") ? status(f.text("action", 20)) : Badge(text: "Paused", tone: .attention)
        return Row(symbol: "list.bullet.clipboard", title: f.text("name", 80), detail: "\(f.text("program", 120)) → \(f.text("pattern", 120))", badge: badge, group: badge.text,
                   target: .place(.rules, search: ""), record: f.record)
    }

    private static func threat(_ f: Fields) -> Row {
        let badge = f.flag("sure") ? Badge(text: "Known Bad", tone: .danger) : Badge(text: "A Sign", tone: .attention)
        return Row(symbol: "xmark.octagon", title: f.text("indicator", 120), detail: [f.text("process", 60), f.text("detail", 160), f.text("source", 60)].filter { !$0.isEmpty }.joined(separator: " · "),
                   date: f.date("time"), badge: badge, group: badge.text,
                   target: f.text("kind") == "domain" ? target("domain", f.text("indicator", 253)) : target("process", String(f.int("pid"))), record: f.record)
    }

    private static func signing(_ f: Fields) -> AssistantResult {
        let name = (f.text("path", 1_000) as NSString).lastPathComponent
        guard !f.flag("missing") else { return AssistantResult(title: name, figures: [Figure(value: "Gone", label: "The file")]) }
        var figures = [Figure(value: f.text("signer", 60), label: "Signed by")]
        if f.o["valid"] != nil { figures.append(Figure(value: f.flag("valid") ? "Valid" : "Broken", label: "Signature", tone: f.flag("valid") ? .good : .danger)) }
        figures.append(Figure(value: f.flag("trusted") ? "Yes" : "No", label: "Trusted", tone: f.flag("trusted") ? .good : .attention))
        if f.flag("quarantined") { figures.append(Figure(value: "Yes", label: "Quarantined", tone: .attention)) }
        if f.o["replaced"] != nil { figures.append(Figure(value: "Yes", label: "Replaced", tone: .danger)) }
        return AssistantResult(title: name, figures: figures)
    }

    private static func overview(_ f: Fields) -> AssistantResult {
        let p = Fields(o: f.o["patterns"] as? [String: Any] ?? [:])
        return AssistantResult(title: "This Mac now", figures: [
            Figure(value: "\(f.int("open_stories"))", label: "Open stories", tone: f.int("open_stories") > 0 ? .attention : .quiet, target: .place(.stories, search: "")),
            Figure(value: "\(p.int("dangerous"))", label: "Blocked", tone: p.int("dangerous") > 0 ? .danger : .quiet, target: .place(.decided, search: "")),
            Figure(value: "\(p.int("new_high_risk"))", label: "New, high risk", tone: p.int("new_high_risk") > 0 ? .attention : .quiet, target: .place(.patterns, search: "")),
            Figure(value: "\(f.int("new_domains"))", label: "New domains", target: .place(.network, search: "")),
        ], rows: (f.o["latest_story"] as? [String: Any]).map { [story(Fields(o: $0))] } ?? [], page: .place(.events, search: ""))
    }

    private static func bytes(_ n: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .memory) }
}
