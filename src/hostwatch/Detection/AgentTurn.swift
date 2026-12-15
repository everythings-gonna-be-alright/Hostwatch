import Foundation

// Whether an agent works or waits for you, from the end of its transcript, which is read for its topic anyway. Silence
// wouldn't tell: it thinks for minutes without touching a file. source: docs/adr/0032-agents-look-pause-limits.md

extension AgentSessions {
    /// The turn in a piece of a transcript: when you asked last, and whether the agent is done. Read from the end, and
    /// only the lines that can say it: a long turn's results run to megabytes.
    nonisolated static func turn(in data: Data) -> AgentBrief.Turn? {
        autoreleasepool { turnUnpooled(in: data) }      // JSONSerialization's strings go with each call, not the scan
    }

    private nonisolated static func turnUnpooled(in data: Data) -> AgentBrief.Turn? {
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
