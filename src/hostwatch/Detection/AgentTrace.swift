import Foundation

// Events ▸ Agents ▸ Trace: what the agent said it did, joined to what the Mac saw. Each prompt opens a turn, its
// reasoning, replies and tool calls follow, and each tool call carries the processes, files and connections it
// caused. What no tool call explains stays apart in its turn: that is where to look first. Pure.

struct TraceStep: Identifiable {
    var entry: TranscriptEntry
    /// What the Mac saw for it, oldest first.
    var seen: [ActivityEvent] = []
    var reasons: Set<String> = []
    var id: String { entry.id }
    var flagged: Bool { !reasons.isEmpty }
}

struct TraceTurn: Identifiable {
    /// Nil for what happened before the first prompt the transcript holds.
    var prompt: TranscriptEntry?
    var steps: [TraceStep] = []
    /// What the Mac saw in this turn that no tool call explains, oldest first.
    var unexplained: [ActivityEvent] = []
    var unexplainedReasons: Set<String> = []
    var start: Double
    var end: Double
    var id: String { prompt?.id ?? "start" }
    var tools: Int { steps.filter { $0.entry.kind == .tool }.count }
    var flagged: Bool { !unexplainedReasons.isEmpty || steps.contains(where: \.flagged) }
}

enum AgentTrace {
    /// Room around a tool call's start and end: the collector's clock and the transcript's differ a little.
    static let slack = 2.0

    static func build(_ entries: [TranscriptEntry], events: [ActivityEvent], agentPid: Int, project: String,
                      now: Double = Date().timeIntervalSince1970) -> [TraceTurn] {
        // Turns: a prompt and everything up to the next.
        var turns: [TraceTurn] = []
        for e in entries {
            if e.kind == .prompt {
                turns.append(TraceTurn(prompt: e, start: e.ts, end: e.ts))
                continue
            }
            if turns.isEmpty { turns.append(TraceTurn(prompt: nil, start: e.ts, end: e.ts)) }
            turns[turns.count - 1].steps.append(TraceStep(entry: e))
            turns[turns.count - 1].end = max(turns[turns.count - 1].end, e.end ?? e.ts)
        }
        guard !turns.isEmpty else { return [] }

        // Where each tool call sits: turn and step.
        var calls: [(turn: Int, step: Int, from: Double, to: Double)] = []
        for (t, turn) in turns.enumerated() {
            for (s, step) in turn.steps.enumerated() where step.entry.kind == .tool {
                calls.append((t, s, step.entry.ts - slack, (step.entry.end ?? now) + slack))
            }
        }

        // The process tree: each process to the command the agent started it under.
        var launch: [Int: ActivityEvent] = [:]
        for e in events where e.kind == .exec && e.pid != agentPid && launch[e.pid] == nil { launch[e.pid] = e }
        var roots: [Int: Int?] = [:]
        func root(_ pid: Int) -> Int? {
            if let known = roots[pid] { return known }
            var p = pid, seen: Set<Int> = []
            var found: Int?
            while let e = launch[p], seen.insert(p).inserted {
                if e.ppid == agentPid || launch[e.ppid] == nil { found = p; break }
                p = e.ppid
            }
            roots[pid] = found
            return found
        }

        // A command the agent started belongs to the shell or search call running then, the one whose words match best.
        var owner: [Int: Int] = [:]   // root pid -> index in calls
        for (pid, e) in launch where root(pid) == pid {
            let typed = AgentActivity.commandTitle(e)
            let open = calls.indices.filter { i in
                let k = AgentTranscript.kind(turns[calls[i].turn].steps[calls[i].step].entry.tool)
                return (k == .shell || k == .search || k == .other) && calls[i].from <= e.ts && e.ts <= calls[i].to
            }
            owner[pid] = open.max { a, b in
                let sa = match(typed, turns[calls[a].turn].steps[calls[a].step].entry), sb = match(typed, turns[calls[b].turn].steps[calls[b].step].entry)
                return sa != sb ? sa < sb : calls[a].from < calls[b].from
            }
        }

        // The file tools by the path they name: the agent opens thousands of files, each looked up, not searched for.
        var fileCalls: [String: [Int]] = [:]
        for i in calls.indices {
            let entry = turns[calls[i].turn].steps[calls[i].step].entry
            let k = AgentTranscript.kind(entry.tool)
            if k == .read || k == .write { fileCalls[entry.target, default: []].append(i) }
        }

        var explained: Set<Int> = []   // index in events
        for (n, e) in events.enumerated() {
            var call: Int?
            if e.pid == agentPid {
                // The agent's own reads and writes: the file tool on that path, then.
                guard e.kind == .file else { continue }
                call = fileCalls[e.target]?.last { calls[$0].from <= e.ts && e.ts <= calls[$0].to }
            } else if let r = root(e.pid) {
                call = owner[r]
            }
            guard let call else { continue }
            let (t, s) = (calls[call].turn, calls[call].step)
            turns[t].steps[s].seen.append(e)
            if let reason = AgentActivity.flagReason(e, project: project) { turns[t].steps[s].reasons.insert(reason) }
            explained.insert(n)
        }

        // The rest, in the turn it happened in.
        for (n, e) in events.enumerated() where !explained.contains(n) {
            let t = turns.lastIndex { $0.start <= e.ts } ?? 0
            turns[t].unexplained.append(e)
            if let reason = AgentActivity.flagReason(e, project: project) { turns[t].unexplainedReasons.insert(reason) }
            turns[t].end = max(turns[t].end, e.ts)
        }
        for t in turns.indices {
            turns[t].unexplained.sort { ($0.ts, $0.seq) < ($1.ts, $1.seq) }
            for s in turns[t].steps.indices { turns[t].steps[s].seen.sort { ($0.ts, $0.seq) < ($1.ts, $1.seq) } }
        }
        return turns
    }

    /// How well a command line fits a tool call: 3 the same, 2 one holds the other, 1 the same program, 0 none.
    static func match(_ typed: String, _ call: TranscriptEntry) -> Int {
        let a = typed.trimmingCharacters(in: .whitespaces), b = call.target.trimmingCharacters(in: .whitespaces)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        if a == b { return 3 }
        if b.contains(a) || a.contains(b) { return 2 }
        let program = { (s: String) in (s.split(separator: " ").first.map(String.init) ?? s).split(separator: "/").last.map(String.init) ?? s }
        if program(a) == program(b) || (call.tool == "Grep" && program(a) == "rg") { return 1 }
        return 0
    }

    /// The turns whose words match, each with only the steps that do (a prompt that matches keeps them all).
    static func filter(_ turns: [TraceTurn], _ query: String) -> [TraceTurn] {
        let q = query.lowercased()
        func hit(_ e: TranscriptEntry) -> Bool {
            e.text.lowercased().contains(q) || e.target.lowercased().contains(q) || e.tool.lowercased().contains(q)
        }
        func hit(_ e: ActivityEvent) -> Bool { e.target.lowercased().contains(q) || e.args.lowercased().contains(q) || e.host.lowercased().contains(q) }
        return turns.compactMap { turn in
            if let p = turn.prompt, hit(p) { return turn }
            var kept = turn
            kept.steps = turn.steps.filter { hit($0.entry) || $0.seen.contains(where: hit) }
            kept.unexplained = turn.unexplained.filter(hit)
            return kept.steps.isEmpty && kept.unexplained.isEmpty ? nil : kept
        }
    }

    // MARK: Focus

    /// How much a step matters when you only want the gist.
    enum Weight: Comparable { case routine, key, alert }

    /// Programs that only look: a shell call of one of them, that wrote and reached nothing, is routine.
    static let lookers: Set<String> = ["ls", "cat", "head", "tail", "grep", "rg", "find", "pwd", "echo", "wc", "which", "file",
                                       "stat", "tree", "sed", "awk", "sort", "uniq", "diff", "du", "df", "date", "env",
                                       "printenv", "whoami", "id", "uname", "sw_vers", "jq", "less", "more", "type"]
    static let gitLooks: Set<String> = ["status", "diff", "log", "show", "branch", "rev-parse", "remote", "blame", "ls-files"]

    /// A step that needs a look is an alert. Changes and reach are key: files written, commands that do something,
    /// pages fetched, subagents, failures. Reading, searching, planning and thinking are routine.
    static func weight(_ step: TraceStep) -> Weight {
        if step.flagged { return .alert }
        let e = step.entry
        guard e.kind == .tool else { return .routine }
        if e.failed { return .key }
        switch AgentTranscript.kind(e.tool) {
        case .write, .web, .agent, .other: return .key
        case .read, .search, .plan: return .routine
        case .shell:
            if step.seen.contains(where: { $0.kind == .net || ($0.kind == .file && $0.extra.contains("w")) }) { return .key }
            return looksOnly(e.target) ? .routine : .key
        }
    }

    /// Whether every command of a shell line only looks ("ls -la && git status | head").
    static func looksOnly(_ line: String) -> Bool {
        let line = ["2>&1", "2>/dev/null", ">/dev/null"].reduce(line) { $0.replacingOccurrences(of: $1, with: "") }
        let parts = line.components(separatedBy: CharacterSet(charactersIn: "|;&")).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty, !line.contains(">") else { return false }
        return parts.allSatisfy { part in
            let words = part.split(separator: " ").map(String.init).filter { !$0.contains("=") || $0.hasPrefix("-") }
            guard let program = words.first.map({ ($0 as NSString).lastPathComponent }) else { return true }
            if program == "cd" { return true }
            if program == "git" { return words.dropFirst().first { !$0.hasPrefix("-") }.map(gitLooks.contains) ?? true }
            if program == "sed" { return words.contains("-n") && !words.contains("-i") }
            return lookers.contains(program)
        }
    }

    /// One line of a focused turn: a step that matters, or the routine ones between them, folded together.
    enum Focus: Identifiable {
        case step(TraceStep)
        case folded([TraceStep])

        var id: String {
            switch self {
            case .step(let s): s.id
            case .folded(let list): "run|" + (list.first?.id ?? "")
            }
        }
    }

    /// The turn's steps as the gist: what matters, the routine runs between folded into one line each. The last
    /// reply is left out: it is the turn's outcome, shown on its own.
    static func focus(_ turn: TraceTurn) -> [Focus] {
        let outcome = self.outcome(turn)?.id
        var out: [Focus] = []
        var run: [TraceStep] = []
        for step in turn.steps where step.id != outcome {
            if weight(step) == .routine {
                run.append(step)
            } else {
                if !run.isEmpty { out.append(.folded(run)); run = [] }
                out.append(.step(step))
            }
        }
        if !run.isEmpty { out.append(.folded(run)) }
        return out
    }

    /// What the agent said last in the turn: where it ended up.
    static func outcome(_ turn: TraceTurn) -> TranscriptEntry? {
        turn.steps.last { $0.entry.kind == .said && !$0.entry.sidechain }?.entry
    }

    /// A turn in figures, for its folded card: files changed, commands that did something, connections, failures.
    struct Gist: Equatable {
        var changed: [String] = []
        var commands = 0
        var looks = 0
        var connections = 0
        var failed = 0
    }

    static func gist(_ turn: TraceTurn) -> Gist {
        var g = Gist()
        var changed: [String] = []
        for step in turn.steps where step.entry.kind == .tool {
            let e = step.entry
            if e.failed { g.failed += 1 }
            switch AgentTranscript.kind(e.tool) {
            case .write: if !e.target.isEmpty { changed.append(e.target) }
            case .shell: if weight(step) == .routine { g.looks += 1 } else { g.commands += 1 }
            default: break
            }
            for ev in step.seen {
                if ev.kind == .net { g.connections += 1 }
                if ev.kind == .file, ev.extra.contains("w") { changed.append(ev.target) }
            }
        }
        var seen: Set<String> = []
        g.changed = changed.filter { seen.insert($0).inserted }
        return g
    }

    /// "8 reads, 3 searches, 2 thoughts": what a folded run holds.
    static func describe(_ run: [TraceStep]) -> String {
        var counts: [(String, String, Int)] = [("read", "reads", 0), ("search", "searches", 0), ("look", "looks", 0),
                                               ("plan update", "plan updates", 0), ("thought", "thoughts", 0), ("reply", "replies", 0)]
        for s in run {
            let i: Int
            switch s.entry.kind {
            case .thinking: i = 4
            case .said: i = 5
            default:
                switch AgentTranscript.kind(s.entry.tool) {
                case .read: i = 0
                case .search: i = 1
                case .shell: i = 2
                default: i = 3
                }
            }
            counts[i].2 += 1
        }
        return counts.filter { $0.2 > 0 }.map { "\($0.2) \($0.2 == 1 ? $0.0 : $0.1)" }.joined(separator: ", ")
    }

    // MARK: Tokens

    /// Each reply's tokens on the last of its steps, by step id: a reply of reasoning, text and a call is billed
    /// once, where it ends.
    static func billed(_ turn: TraceTurn) -> [String: TokenUsage] {
        var last: [String: (id: String, usage: TokenUsage)] = [:]
        for s in turn.steps { if let u = s.entry.usage, !s.entry.message.isEmpty { last[s.entry.message] = (s.id, u) } }
        return Dictionary(last.values.map { ($0.id, $0.usage) }, uniquingKeysWith: { a, _ in a })
    }

    /// A reply's tokens on the last of its steps that is shown: with reasoning or replies hidden, its call carries them.
    static func lastShown(_ billed: [String: TokenUsage], in turn: TraceTurn, shown: Set<String>) -> [String: TokenUsage] {
        var out: [String: TokenUsage] = [:]
        var lastShownOf: [String: String] = [:]
        for s in turn.steps where shown.contains(s.id) && !s.entry.message.isEmpty { lastShownOf[s.entry.message] = s.id }
        for s in turn.steps {
            guard let u = billed[s.id] else { continue }
            if let at = lastShownOf[s.entry.message] { out[at] = u }
        }
        return out
    }

    /// The turn's tokens, each reply once.
    static func tokens(_ turn: TraceTurn) -> TokenUsage { AgentTranscript.usage(turn.steps.map(\.entry)) }

    // MARK: Now

    /// Where a running session is: working on a call, thinking, or done and waiting for you.
    enum Live: Equatable {
        case thinking(since: Double)
        case running(TranscriptEntry)
        case waiting(since: Double)
    }

    /// The newest turn's state, from its last step on the main thread of the conversation (a subagent's steps
    /// interleave with it): a call with no result is running, a reply that ended the turn is waiting, anything else
    /// means the model is at work.
    static func live(_ turn: TraceTurn) -> Live {
        guard let last = turn.steps.last(where: { !$0.entry.sidechain })?.entry else {
            return .thinking(since: turn.prompt?.ts ?? turn.start)
        }
        if last.kind == .tool, last.end == nil { return .running(last) }
        if last.endsTurn { return .waiting(since: last.ts) }
        return .thinking(since: last.end ?? last.ts)
    }
}
