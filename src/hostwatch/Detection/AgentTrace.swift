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
}
