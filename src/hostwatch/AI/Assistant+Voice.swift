import Combine
import Foundation

/// Speaking a question. What you said is yours as if typed: it goes nowhere before it is sent.
extension Assistant {
    /// The microphone button: starts, or ends with the words left in the field.
    func speak() {
        if voice.on { return voice.stop() }
        guard settings.enabled, !working else { return }
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        spoken = draft
        func whole(_ words: String) -> String { [typed, words].filter { !$0.isEmpty }.joined(separator: " ") }
        voice.heard = { [weak self] words in
            guard let self else { return }
            // You typed meanwhile: your words win over what is heard.
            guard self.draft == self.spoken else { return self.voice.cancel() }
            self.spoken = whole(words)
            self.draft = self.spoken
        }
        voice.finished = { [weak self] words, send in
            guard let self, self.draft == self.spoken else { return }
            if !words.isEmpty { self.draft = whole(words) }
            guard send else { self.panel.focus += 1; return }
            // A UI command is its own answer, done on the page. Any other shows above the Ask field, or in the chat
            // when the field is closed or who answers is still to be chosen.
            if self.send() { self.panel.peek = false }
            else if self.panel.shown || !self.settings.bar || self.held != nil { self.panel.shown = true; self.panel.peek = false }
            else { self.panel.peek = true }
        }
        voice.start()
    }

    /// Esc: as it was before you spoke.
    func unspeak() {
        guard voice.on else { return }
        let mine = draft == spoken
        voice.cancel()
        if mine { draft = "" }
    }
}
