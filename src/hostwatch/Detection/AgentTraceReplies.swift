import Foundation

// The trace as a tree: a prompt, the model's replies to it, and under each reply the tool calls it made (one reply
// holds its reasoning, its text and its calls). A subagent's own calls hang under the call that started it. Pure:
// views draw it, tests read it.

/// One model reply: what it thought and said, and the calls it made, the parent of those calls.
struct TraceReply: Identifiable {
    var id: String
    var ts: Double
    var thinking: [TraceStep] = []
    var said: [TraceStep] = []
    var calls: [TraceCall] = []
    /// What the reply cost, once (each of its parts repeats it).
    var tokens: TokenUsage?
    /// It ended the turn: the agent stopped and waits for you.
    var endsTurn = false

    var flagged: Bool { calls.contains(where: \.flagged) }
    /// Every step under it, in no particular order: for counts and figures.
    var steps: [TraceStep] { thinking + said + calls.flatMap { [$0.step] + $0.children } }
}

/// A tool call, and the steps of the subagent it started, when it did.
struct TraceCall: Identifiable {
    var step: TraceStep
    var children: [TraceStep] = []
    var id: String { step.id }
    var flagged: Bool { step.flagged || children.contains(where: \.flagged) }
    /// The subagent's own calls (its reasoning and replies stay folded inside it).
    var childCalls: [TraceStep] { children.filter { $0.entry.kind == .tool } }
    /// It is this call or one its subagent made.
    func holds(_ id: String?) -> Bool { id != nil && (step.id == id || children.contains { $0.id == id }) }
}

/// Where a click on the timeline lands in the trace: the prompt, the call that caused it (nil: no call did, it is
/// with what no call explains), and the subagent call to open when a subagent made it.
struct TraceSpot: Equatable {
    var turn: String
    var call: String?
    var parent: String?
}

extension AgentTrace {
    /// The turn's replies, oldest first. Parts of one reply share its message id. Transcripts without ids (older
    /// Claude Code) start a reply at each reasoning or text that follows a call. A subagent's steps go under the
    /// subagent call running then, the latest started when two run at once.
    static func replies(_ turn: TraceTurn) -> [TraceReply] {
        var out: [TraceReply] = []
        var side: [TraceStep] = []
        for step in turn.steps {
            if step.entry.sidechain { side.append(step); continue }
            let e = step.entry
            let same: Bool
            if let last = out.last {
                if !e.message.isEmpty { same = last.id == e.message }
                else { same = e.kind == .tool || last.calls.isEmpty }
            } else {
                same = false
            }
            if !same {
                out.append(TraceReply(id: e.message.isEmpty ? "reply|" + step.id : e.message, ts: e.ts))
            }
            let i = out.count - 1
            switch e.kind {
            case .thinking: out[i].thinking.append(step)
            case .said: out[i].said.append(step)
            case .tool: out[i].calls.append(TraceCall(step: step))
            case .prompt: break
            }
            if out[i].tokens == nil { out[i].tokens = e.usage }
            if e.endsTurn { out[i].endsTurn = true }
        }
        // A subagent's steps under the subagent call they ran in.
        var agents: [(reply: Int, call: Int, from: Double, to: Double)] = []
        for (r, reply) in out.enumerated() {
            for (c, call) in reply.calls.enumerated() where AgentTranscript.kind(call.step.entry.tool) == .agent {
                agents.append((r, c, call.step.entry.ts - 1, (call.step.entry.end ?? .infinity) + 1))
            }
        }
        var loose: [TraceStep] = []
        for step in side {
            if let a = agents.filter({ $0.from <= step.entry.ts && step.entry.ts <= $0.to }).max(by: { $0.from < $1.from }) {
                out[a.reply].calls[a.call].children.append(step)
            } else {
                loose.append(step)
            }
        }
        if !loose.isEmpty {
            var r = TraceReply(id: "side|" + loose[0].id, ts: loose[0].entry.ts)
            r.calls = loose.filter { $0.entry.kind == .tool }.map { TraceCall(step: $0) }
            r.said = loose.filter { $0.entry.kind == .said }
            if !r.calls.isEmpty || !r.said.isEmpty { out.append(r) }
        }
        return out
    }

    /// The reply that closes the turn: the last one, when it ended the turn and made no call. Shown as where the
    /// agent ended up.
    static func closing(_ replies: [TraceReply]) -> TraceReply? {
        guard let last = replies.last, last.calls.isEmpty, !last.said.isEmpty, last.endsTurn || replies.count > 1 else { return nil }
        return last
    }

    /// A reply matters when one of its calls does (changed something, reached out, failed, worth a look) or holds
    /// `keep` (the call you came from on the timeline).
    static func matters(_ reply: TraceReply, keep: String? = nil) -> Bool {
        reply.calls.contains { $0.holds(keep) || weight($0.step) != .routine || $0.flagged }
    }

    /// Key Steps: the replies that matter, the routine ones between them folded together, the closing one left out
    /// (it is shown on its own).
    enum KeyItem: Identifiable {
        case reply(TraceReply)
        case folded([TraceReply])

        var id: String {
            switch self {
            case .reply(let r): r.id
            case .folded(let list): "run|" + (list.first?.id ?? "")
            }
        }
    }

    static func keyItems(_ replies: [TraceReply], keep: String? = nil) -> [KeyItem] {
        let closing = self.closing(replies)?.id
        var out: [KeyItem] = []
        var run: [TraceReply] = []
        for r in replies where r.id != closing {
            if matters(r, keep: keep) {
                if !run.isEmpty { out.append(.folded(run)); run = [] }
                out.append(.reply(r))
            } else {
                run.append(r)
            }
        }
        if !run.isEmpty { out.append(.folded(run)) }
        return out
    }

    /// Routine replies in words: "8 reads, 3 searches, 2 thoughts".
    static func describe(_ replies: [TraceReply]) -> String {
        describe(replies.flatMap { $0.thinking + $0.said + $0.calls.map(\.step) })
    }

    /// The call that caused most of these events, the latest on a tie: a script run three times lands on its last
    /// run. Else the prompt whose unexplained events hold them, else the prompt running at the newest of them.
    static func spot(of events: [ActivityEvent], in turns: [TraceTurn]) -> TraceSpot? {
        let ids = Set(events.map(\.id))
        guard !ids.isEmpty else { return nil }
        var best: (count: Int, spot: TraceSpot)?
        for turn in turns {
            for reply in replies(turn) {
                for call in reply.calls {
                    for (step, parent) in [(call.step, nil)] + call.childCalls.map({ ($0, Optional(call.id)) }) {
                        let n = step.seen.reduce(0) { $0 + (ids.contains($1.id) ? 1 : 0) }
                        if n > 0 && n >= (best?.count ?? 0) { best = (n, TraceSpot(turn: turn.id, call: step.id, parent: parent)) }
                    }
                }
            }
        }
        if let best { return best.spot }
        if let turn = turns.last(where: { $0.unexplained.contains { ids.contains($0.id) } }) { return TraceSpot(turn: turn.id) }
        guard let at = events.map(\.ts).max(), let turn = turns.last(where: { $0.start <= at }) else { return nil }
        return TraceSpot(turn: turn.id)
    }
}
