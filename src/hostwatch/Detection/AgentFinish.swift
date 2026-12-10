import Foundation

// An agent finished what you asked: how long it took, what it changed, whether anything needs a look. Pure, but for
// the words' source, the transcript's end. source: docs/adr/0032-agents-look-pause-limits.md

/// What one turn came to.
struct AgentRun: Equatable, Sendable {
    var start: Date
    var end: Date
    /// Files created, edited or deleted in it, build output aside.
    var changed: Int
    /// Findings and stories from it.
    var look: Int

    /// "Done in 14 min: 6 files changed, nothing unusual."
    var words: String {
        let files = changed == 0 ? "no files changed" : "\(changed.formatted()) file\(changed == 1 ? "" : "s") changed"
        let seen = look == 0 ? "nothing unusual" : look == 1 ? "1 thing needs a look" : "\(look.formatted()) things need a look"
        return "Done in \(AgentBrief.span(end.timeIntervalSince(start))): \(files), \(seen)."
    }
}

enum AgentFinish {
    /// The switch in Settings ▸ General, on by default.
    static let key = "agentFinishNotifications"
    /// Shorter than this, you are most likely still there.
    static let least: TimeInterval = 120
    /// Older than this when it is read, it is no news: Hostwatch was away.
    static let fresh: TimeInterval = 120

    /// The turn that just ended, or nil. `old` is what the transcript said before: the first reading is never news, and
    /// neither is a turn you stopped yourself.
    static func finished(from old: AgentBrief.Turn?, to new: AgentBrief.Turn, now: Date) -> (start: Date, end: Date)? {
        guard let old, !new.stopped, let start = new.start, let end = new.end, old.end != end,
              end.timeIntervalSince(start) >= least, now.timeIntervalSince(end) < fresh else { return nil }
        return (start, end)
    }

    /// What a turn came to, from what the session remembers. `changes`: its files as they stand now.
    static func run(_ s: AgentSession, start: Date, end: Date, changes: [AgentChange], stories: [Story]) -> AgentRun {
        let from = start.timeIntervalSince1970
        return AgentRun(start: start, end: end,
                        changed: changes.filter { $0.state != .same && $0.state != .ignored }.count,
                        look: (s.findings ?? []).filter { $0.last >= from }.count + stories.filter { $0.lastSeen >= start }.count)
    }
}

extension AgentSessions {
    /// The turn in a piece of a transcript: when you asked last, and whether the agent is done. Read from the end, and
    /// only the lines that can say it: a long turn's results run to megabytes.
    nonisolated static func turn(in data: Data) -> AgentBrief.Turn? {
        var turn: AgentBrief.Turn?
        for line in data.split(separator: 0x0A).reversed() {
            let isUser = line.range(of: userMark) != nil
            guard isUser || turn == nil && line.range(of: assistantMark) != nil else { continue }
            // Once the state is known only your prompt is missing, and a tool's result isn't one.
            if turn != nil, line.range(of: resultMark) != nil { continue }
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let type = obj["type"] as? String,
                  type == "user" || type == "assistant", obj["isSidechain"] as? Bool != true, obj["isMeta"] as? Bool != true,
                  let message = obj["message"] as? [String: Any] else { continue }
            let at = (obj["timestamp"] as? String).flatMap(AgentTranscript.date).map(Date.init(timeIntervalSince1970:))
            if type == "assistant" {
                turn = AgentBrief.Turn(end: message["stop_reason"] as? String == "end_turn" ? at : nil)
                continue
            }
            let text = message["content"] as? String
                ?? (message["content"] as? [[String: Any]])?.first { $0["type"] as? String == "text" }?["text"] as? String
            if let text, text.hasPrefix(AgentTranscript.interrupted) { return turn ?? AgentBrief.Turn(end: at, stopped: true) }
            let prompt = text.map { !$0.hasPrefix("<") && !$0.isEmpty } ?? false && obj["isCompactSummary"] as? Bool != true
            if prompt { turn = AgentBrief.Turn(start: at, end: turn?.end); return turn }
            if turn == nil, message["content"] is [[String: Any]] { turn = AgentBrief.Turn() }        // a tool's result: it goes on
        }
        return turn
    }

    private nonisolated static let userMark = Data(#""type":"user""#.utf8)
    private nonisolated static let assistantMark = Data(#""type":"assistant""#.utf8)
    private nonisolated static let resultMark = Data(#""tool_result""#.utf8)
}
