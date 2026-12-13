import Foundation

/// Blip, the assistant's companion, shows how the assistant is: waiting, listening, looking, done, or done with
/// something to look at. Decided from what the chat holds, never from the model's words: a calm face can't be talked into.
enum BlipMood: Equatable, Sendable {
    /// `thinking`: the model is at work. `crunching`: lookups run, going through Hostwatch's records. `watching`: Watch
    /// Closely records a process. `listening`: you speak to it. `puzzled`: it couldn't get an answer.
    case idle, thinking, crunching, watching, listening, alert, happy, puzzled

    /// How Blip looks beside one message. `working`: that message is being written. `listening`: the microphone is on.
    static func of(_ message: Assistant.Message?, working: Bool = false, listening: Bool = false) -> BlipMood {
        if listening { return .listening }
        if working {
            let running = message?.steps.filter { $0.state == .running } ?? []
            if running.contains(where: { $0.call?.tool == AssistantTools.watch }) { return .watching }
            return running.isEmpty ? .thinking : .crunching
        }
        guard let message else { return .idle }
        switch message.kind {
        case .command: return .happy
        case .question, .note: return .idle
        case .answer:
            if message.problem != nil { return .puzzled }                  // a lookup that failed isn't a finding
            if message.steps.contains(where: { $0.result.map(flagged) ?? false }) || message.quit != nil { return .alert }
            return message.text.isEmpty && message.steps.isEmpty ? .idle : .happy
        }
    }

    /// Something in it was marked dangerous or worth a look, by Hostwatch's own records.
    static func flagged(_ r: AssistantResult) -> Bool {
        let tones: Set<AssistantResult.Tone> = [.danger, .attention]
        return r.rows.contains { $0.badge.map { tones.contains($0.tone) } ?? false } || r.figures.contains { tones.contains($0.tone) }
    }
}
