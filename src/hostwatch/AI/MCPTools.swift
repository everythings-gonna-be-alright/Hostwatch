import Foundation

/// What a tool's data looks like, once: it becomes the `outputSchema` clients check answers against.
indirect enum MCPShape: Sendable {
    case text, date, whole, number, flag
    case one([String])
    case list(MCPShape)
    case object([Field])

    struct Field: Sendable {
        let name: String
        let shape: MCPShape
        let optional: Bool
    }

    /// `["time": .date, "host?": .text]`: a name ending in "?" may be missing.
    static func of(_ fields: KeyValuePairs<String, MCPShape>) -> MCPShape {
        .object(fields.map { Field(name: $0.hasSuffix("?") ? String($0.dropLast()) : $0, shape: $1, optional: $0.hasSuffix("?")) })
    }

    var schema: [String: Any] {
        switch self {
        case .text: ["type": "string"]
        case .date: ["type": "string", "format": "date-time"]
        case .whole: ["type": "integer"]
        case .number: ["type": "number"]
        case .flag: ["type": "boolean"]
        case .one(let values): ["type": "string", "enum": values]
        case .list(let item): ["type": "array", "items": item.schema]
        case .object(let fields):
            ["type": "object", "properties": Dictionary(uniqueKeysWithValues: fields.map { ($0.name, $0.shape.schema) }),
             "required": fields.filter { !$0.optional }.map(\.name)]
        }
    }
}

/// One answer: words for a model, the same facts as data for whoever draws them.
struct MCPAnswer {
    var text: String
    var data: [String: Any]
}

/// The server's tools, as data: names, arguments and shapes. All of them only read.
struct MCPTool {
    let name: String
    let title: String
    let description: String
    var properties: [String: [String: Any]] = [:]
    var required: [String] = []
    let output: MCPShape
    /// Drawn as an interactive page by hosts that can (MCPApp). Signing facts and the overview are fine as words.
    var drawn = true

    /// `app`: the client draws MCP Apps, so the tool says which page shows its answer.
    func definition(app: Bool) -> [String: Any] {
        var out: [String: Any] = [
            "name": name, "title": title, "description": description,
            "inputSchema": ["type": "object", "properties": properties, "required": required, "additionalProperties": false] as [String: Any],
            "outputSchema": output.schema,
            "annotations": ["readOnlyHint": true, "openWorldHint": false],
        ]
        if app, drawn { out["_meta"] = ["ui": ["resourceUri": MCPApp.uri]] }
        return out
    }

    /// The arguments as the tool reads them, or what is wrong with them, in words that say how to ask again. A wrong
    /// name used to be ignored, so `hours: 1` quietly answered for a day.
    func checked(_ given: [String: Any]) throws -> [String: Any] {
        var args: [String: Any] = [:]
        for (key, value) in given where !(value is NSNull) {
            guard let p = properties[key] else {
                let names = properties.keys.sorted().joined(separator: ", ")
                throw MCPServer.ToolError("\(name) has no argument \"\(key.prefix(40))\". " + (names.isEmpty ? "It takes none." : "It takes: \(names)."))
            }
            switch p["type"] as? String {
            case "integer":                                                   // models write "123"
                guard let n = Self.isFlag(value) ? nil : (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init),
                      n == n.rounded(), abs(n) < 1e15 else { throw MCPServer.ToolError("\(key) must be a whole number.") }
                args[key] = NSNumber(value: Int(n))
            case "boolean":
                guard let b = Self.isFlag(value) ? value as? Bool : ["true": true, "false": false][value as? String ?? ""] else {
                    throw MCPServer.ToolError("\(key) must be true or false.")
                }
                args[key] = b
            default:
                // A model may write a list where the names are one text: ["Chrome", "Slack"].
                guard let s = value as? String ?? (value as? [String])?.joined(separator: ", ") ?? (Self.isFlag(value) ? nil : (value as? NSNumber)?.stringValue) else {
                    throw MCPServer.ToolError("\(key) must be text.")
                }
                if let allowed = p["enum"] as? [String], !allowed.contains(s) {
                    throw MCPServer.ToolError("\(key) must be one of: \(allowed.joined(separator: ", ")).")
                }
                args[key] = s
            }
        }
        for key in required where args[key] == nil { throw MCPServer.ToolError("\(key) is required.") }
        return args
    }

    private static func isFlag(_ v: Any) -> Bool { CFGetTypeID(v as CFTypeRef) == CFBooleanGetTypeID() }
}

// MARK: - Shapes

extension MCPShape {
    static let event = of(["time": .date, "kind": .one(["exec", "net", "file"]), "process": .text, "pid": .whole, "parent_pid": .whole,
                           "path": .text, "detail": .text, "host?": .text, "inferred?": .flag, "cpu_percent?": .number])
    static let story = of(["id": .text, "number?": .whole, "severity": .text, "title": .text, "summary": .text, "score": .whole, "steps": .whole,
                           "first_seen": .date, "last_seen": .date, "dismissed": .flag])
    static let step = of(["time": .date, "stage": .text, "process": .text, "pid": .whole, "parent_pid": .whole, "detail": .text, "note": .text])
    static let domain = of(["domain": .text, "status": .one(["new", "known", "baseline", "seen"]), "connections": .whole,
                            "hosts": .list(.text), "programs": .list(.text), "first_seen": .date, "last_seen": .date])
    static let pattern = of(["kind": .one(["exec", "net", "file"]), "process": .text, "pattern": .text,
                             "status": .one(["new", "safe", "suspicious", "dangerous"]), "risk": .one(["routine", "normal", "high"]),
                             "count": .whole, "first_seen": .date, "last_seen": .date, "decided_by?": .text, "note?": .text, "example": .text])
    static let process = of(["pid": .whole, "name": .text, "path": .text, "command": .text, "user?": .text, "parent_pid": .whole,
                             "started?": .date, "ended?": .date, "running": .flag, "cpu_seconds?": .number, "peak_memory_bytes?": .whole,
                             "written_bytes?": .whole])
    static let heavy = of(["pid": .whole, "name": .text, "path": .text, "command": .text, "user": .text, "parent_pid": .whole, "started?": .date,
                           "running": .flag, "cpu_percent?": .number, "cpu_seconds": .number, "memory_bytes": .whole,
                           "written_bytes_per_second?": .whole, "written_bytes?": .whole])
    static let relative = of(["pid": .whole, "name": .text, "command?": .text, "started?": .date, "depth?": .whole])
    static let count = of(["name": .text, "count": .whole])
    static let agent = of(["pid": .whole, "name": .text, "session_id?": .text, "folder?": .text, "started": .date, "ended?": .date, "live": .flag,
                           "launches": .whole, "files": .whole, "connections": .whole, "new_patterns": .whole, "processes": .whole])
    static let finding = of(["area": .one(["launches", "files"]), "program": .text, "pattern": .text, "verdict": .one(["allow", "ask", "block"]),
                             "enforced": .flag, "reason": .text, "count": .whole, "first_seen": .date, "last_seen": .date])
    static let decision = of(["time": .date, "area": .text, "action": .text, "subject": .text, "place": .text, "allowed?": .flag, "by": .text])
    static let device = of(["name": .text, "kind": .text, "address": .text, "here": .flag, "yours": .flag, "blocked": .flag,
                            "first_seen": .date, "last_seen": .date])
    static let blocked = of(["program": .text, "destination": .text, "address": .text, "why": .text, "last_blocked": .date, "pattern": .text])
    static let attempt = of(["remote": .text, "port": .whole, "program": .text, "count": .whole, "refused": .whole, "first_seen": .date, "last_seen": .date])
    static let rule = of(["name": .text, "action": .text, "kind": .text, "program": .text, "pattern": .text, "active": .flag, "paused_because?": .text,
                          "why": .text])
    static let threat = of(["time": .date, "kind": .one(["domain", "ip", "file"]), "indicator": .text, "source": .text, "detail": .text,
                            "process": .text, "pid": .whole, "sure": .flag])
}

// MARK: - The tools

extension MCPServer {
    // The descriptions are constants built once, never changed, read by the one request loop.
    nonisolated(unsafe) static let since: [String: Any] = ["type": "string",   // constant
        "description": "Start: \"30m\", \"7d\", \"today\", \"yesterday\", local \"14:00\" or \"yesterday 9:30\", or ISO 8601. Default 24h."]
    nonisolated(unsafe) static let until: [String: Any] = ["type": "string", "description": "End of the time range (same formats). Default now."]   // constant
    nonisolated(unsafe) static let limit: [String: Any] = ["type": "integer", "description": "Maximum results (default 50, max 300)."]   // constant

    nonisolated(unsafe) static let tools: [MCPTool] = [   // constant, built once and only read
        MCPTool(name: "hostwatch_overview", title: "Overview",
                description: "Collector state, pattern counts by status and risk, open stories, new domains, recorded history span and the AI engine.",
                output: .of(["version": .text, "collector_running": .flag,
                             "patterns": .of(["total": .whole, "new": .whole, "new_high_risk": .whole, "suspicious": .whole, "dangerous": .whole, "safe": .whole]),
                             "open_stories": .whole, "latest_story?": .story, "domains": .whole, "new_domains": .whole,
                             "history_since?": .date, "history_bytes": .whole, "ai_engine": .text])),
        MCPTool(name: "search_events", title: "Search events",
                description: "Recorded events (process starts with command lines, file opens, network connections with hostnames), newest first, each with its process's CPU at that moment, and a CPU chart of the busiest of their processes. Text matches process name, path, target, host or command line; ~ is your home folder.",
                properties: ["query": ["type": "string", "description": "Text to find, e.g. \"curl\", \"~/.ssh\", \"github.com\"."],
                             "kind": ["type": "string", "enum": ["exec", "net", "file"], "description": "Only this kind."],
                             "pid": ["type": "integer", "description": "Only events of this process id."],
                             "since": since, "until": until, "limit": limit],
                output: .of(["since": .date, "until": .date, "events": .list(.event), "older_until?": .date, "truncated?": .flag,
                             "by?": .one(["cpu"]), "step_seconds?": .whole, "cores?": .whole, "times?": .list(.date),
                             "series?": .list(.of(["name": .text, "cpu_percent": .list(.number), "memory_bytes": .list(.whole), "written_bytes_per_second": .list(.whole)]))])),
        MCPTool(name: "search_patterns", title: "Search patterns",
                description: "Learned behaviour patterns (who did what, where) with status (new/safe/suspicious/dangerous), local risk (routine/normal/high), counts and who decided.",
                properties: ["query": ["type": "string", "description": "Text in the process or pattern."],
                             "status": ["type": "string", "enum": ["new", "safe", "suspicious", "dangerous", "flagged"]],
                             "risk": ["type": "string", "enum": ["routine", "normal", "high"]],
                             "kind": ["type": "string", "enum": ["exec", "net", "file"]],
                             "sort": ["type": "string", "enum": ["last_seen", "first_seen", "count"], "description": "Default last_seen."],
                             "limit": limit],
                output: .of(["total": .whole, "patterns": .list(.pattern), "truncated?": .flag])),
        MCPTool(name: "list_stories", title: "List stories",
                description: "Correlated chains of suspicious steps along a process tree (e.g. download → quarantine removed → run → LaunchAgent → beacon), newest first, with severity and stages.",
                properties: ["include_dismissed": ["type": "boolean", "description": "Also list dismissed stories."]],
                output: .of(["stories": .list(.story), "truncated?": .flag])),
        MCPTool(name: "get_story", title: "Get story",
                description: "Full timeline of one story: every step with time, stage, process, detail and why it counts.",
                properties: ["id": ["type": "string", "description": "Number from list_stories (e.g. \"1\" or \"#1\") or an id prefix."]],
                required: ["id"],
                output: .of(["story": .story, "origin": .text, "timeline": .list(.step), "techniques": .list(.text), "truncated?": .flag])),
        MCPTool(name: "list_domains", title: "List domains",
                description: "Inventory of domains programs connected to: first/last seen, connections, hosts, programs. New = first contacted after the learning baseline, within 24 h.",
                properties: ["only_new": ["type": "boolean", "description": "Only new domains (default false)."],
                             "query": ["type": "string", "description": "Text in the domain, a host or a program."],
                             "limit": limit],
                output: .of(["total": .whole, "domains": .list(.domain), "truncated?": .flag])),
        MCPTool(name: "process_tree", title: "Process tree",
                description: "A process's ancestors and children with command lines (from recorded process starts, plus the live system), and its recent connections and file activity.",
                properties: ["pid": ["type": "integer", "description": "Process id."], "since": since],
                required: ["pid"],
                output: .of(["process": .relative, "ancestors": .list(.relative), "children": .list(.relative), "events": .list(.event), "truncated?": .flag])),
        MCPTool(name: "find_processes", title: "Find processes",
                description: "Processes that ran in a time range (minute process lists plus recorded starts): start, end or still running, CPU time, peak memory, bytes written, user, parent, command line.",
                properties: ["query": ["type": "string", "description": "Text in name, path, command line or user; or a pid."],
                             "since": since, "until": until, "limit": limit],
                output: .of(["since": .date, "until": .date, "total": .whole, "processes": .list(.process), "truncated?": .flag])),
        MCPTool(name: "top_processes", title: "Top processes",
                description: "The processes that use the most CPU, memory or disk, largest first. Right now unless told otherwise. With `at`, at that moment. With `since`, in total over that range. Use it for \"what is using my CPU\", \"top 5 by memory\", \"what slowed the Mac down at 15:00\".",
                properties: ["by": ["type": "string", "enum": ["cpu", "memory", "disk"], "description": "Default cpu. Disk is bytes written."],
                             "limit": ["type": "integer", "description": "How many (default 5, max 50)."],
                             "at": ["type": "string", "description": "A moment (same formats as since)."],
                             "since": ["type": "string", "description": "Start of a range, to add up what each process used in it: \"1h\", \"today\" or an ISO 8601 date."],
                             "until": until],
                output: .of(["by": .one(["cpu", "memory", "disk"]), "at": .date, "since?": .date, "processes": .list(.heavy), "truncated?": .flag])),
        MCPTool(name: "process_usage", title: "Usage over time",
                description: "CPU, memory and disk use over time, added up for an app with its helpers, or for a group of programs, and drawn as a chart. Use it for \"show Chrome's CPU usage\", \"compare Chrome and Slack\", \"memory of my builds today\".",
                properties: ["programs": ["type": "string", "description": "App or program names, or pids, separated by commas (max 8). One is split into its parts, several get a line each, none means the busiest apps."],
                             "by": ["type": "string", "enum": ["cpu", "memory", "disk"], "description": "What to show first. Default cpu."],
                             "since": ["type": "string", "description": "Start of the range (max 7 days). Default 1h."], "until": until],
                output: .of(["title": .text, "by": .one(["cpu", "memory", "disk"]), "since": .date, "until": .date, "step_seconds": .whole, "cores": .whole,
                             "times": .list(.date), "series": .list(.of(["name": .text, "cpu_percent": .list(.number), "memory_bytes": .list(.whole),
                                                                         "written_bytes_per_second": .list(.whole)])),
                             "total": .whole, "processes": .list(.of(["pid": .whole, "name": .text, "path": .text, "command": .text, "series": .text, "running": .flag,
                                                                     "cpu_seconds": .number, "memory_bytes": .whole, "written_bytes": .whole])), "truncated?": .flag])),
        MCPTool(name: "trace_process", title: "Trace process",
                description: "One process's life: ancestors, child tree, CPU/memory/disk use over time, what it ran, opened and connected to (summary and timeline). A reused pid is told apart by `at`. Use it to explain what a process does or why it uses CPU or memory (find the pid with top_processes or find_processes first). Hostwatch draws its answer as a map.",
                properties: ["pid": ["type": "integer", "description": "Process id."],
                             "at": ["type": "string", "description": "A time it was running (same formats as since). Default: its latest run."],
                             "children": ["type": "boolean", "description": "Include its child tree's activity (default true)."],
                             "limit": ["type": "integer", "description": "Timeline lines (default 50, max 300)."]],
                required: ["pid"],
                output: .of(["process": .process, "ancestors": .list(.relative), "children": .list(.relative), "child_count": .whole,
                             "usage": .list(.of(["time": .date, "cpu_percent": .number, "memory_bytes": .whole])),
                             "starts": .whole, "connections": .whole, "file_opens": .whole, "hosts": .list(.count), "folders": .list(.count),
                             "events": .list(.event), "truncated?": .flag])),
        MCPTool(name: "agent_sessions", title: "Agent sessions",
                description: "Coding-agent sessions (Claude Code, Cursor agent, Codex, Gemini CLI) Hostwatch is following or followed recently: the agent's pid, project, when it started and ended, and how many launches, file opens and connections its process tree made. For what one did, call trace_process with its pid (children included).",
                output: .of(["agents": .list(.agent), "truncated?": .flag])),
        MCPTool(name: "signing_info", title: "Signing info",
                description: "Code signature of a binary: signer, Team ID, ad-hoc, quarantine flag, Apple, whether Hostwatch trusts it, whether it was replaced at this path, and a full validity check.",
                properties: ["path": ["type": "string", "description": "Absolute path of the executable."]],
                required: ["path"],
                output: .of(["path": .text, "missing": .flag, "signer?": .text, "team_id?": .text, "signed?": .flag, "adhoc?": .flag, "apple?": .flag,
                             "quarantined?": .flag, "valid?": .flag, "trusted?": .flag, "replaced?": .text])),
        MCPTool(name: "protection_findings", title: "Protection findings",
                description: "Launches and protected-file opens Hostwatch stopped (enforced), would stop, or asks about, with the reason and how often.",
                properties: ["stopped": ["type": "boolean", "description": "Only what was really stopped."], "limit": limit],
                output: .of(["total": .whole, "findings": .list(.finding), "truncated?": .flag])),
        MCPTool(name: "decision_log", title: "Decision log",
                description: "Decisions, newest first: what the person, the AI or a timeout allowed, blocked or changed, and when.",
                properties: ["query": ["type": "string", "description": "Text in the action, subject or place."], "since": since, "limit": limit],
                output: .of(["total": .whole, "decisions": .list(.decision), "truncated?": .flag])),
        MCPTool(name: "network_devices", title: "Network devices",
                description: "Devices seen on this Mac's networks, and who tried to connect to this Mac: address, port, program listening, tries and refusals.",
                output: .of(["devices": .list(.device), "attempts": .list(.attempt), "truncated?": .flag])),
        MCPTool(name: "blocked_connections", title: "Blocked connections",
                description: "Connections the firewall stopped in the last 7 days, and why: who decided (the person, a rule, the AI, a pattern's status) and when. Use it for \"why is X blocked\".",
                properties: ["query": ["type": "string", "description": "A program, domain or address."], "limit": limit],
                output: .of(["total": .whole, "firewall_stops_now": .flag, "connections": .list(.blocked), "truncated?": .flag])),
        MCPTool(name: "list_rules", title: "List rules",
                description: "The person's approved pattern rules: what each matches, what it decides, and whether it is paused.",
                output: .of(["rules": .list(.rule), "truncated?": .flag])),
        MCPTool(name: "threat_hits", title: "Threat-list matches",
                description: "Connections and files that matched a threat list: the indicator, which list, which program. sure=false is a sign, not proof.",
                properties: ["limit": limit],
                output: .of(["total": .whole, "hits": .list(.threat), "truncated?": .flag])),
    ]
}
