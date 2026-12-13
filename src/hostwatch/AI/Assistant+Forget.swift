import Foundation

/// "Clear everything Found": the assistant puts a card under its answer with how many entries would leave the list, by
/// program, and you forget them with Touch ID. The model can't. Like Found ▸ Forget, decisions, rules and patterns
/// stay, and what happens again comes back. source: docs/adr/0039-quit-from-chat.md
extension Assistant {
    struct Forget: Equatable {
        enum Phase { case waiting, confirming, done }
        /// One entry of Found: a launch or file finding, or a connection.
        struct Entry: Equatable, Sendable {
            var id: String
            var connection: Bool
            var program: String
            var name: String
            var blocks: Bool
            var lastSeen: Date
        }
        struct Group: Equatable, Identifiable { var name: String; var count: Int; var id: String { name } }
        var entries: [Entry]
        /// What was asked for, in words: "all", "questions", "older than a day", with the program.
        var scope: String
        var phase = Phase.waiting
        var note: String?

        var groups: [Group] {
            Dictionary(grouping: entries, by: \.name).map { Group(name: $0.key, count: $0.value.count) }
                .sorted { ($0.count, $1.name) > ($1.count, $0.name) }
        }
        var title: String {
            let what = "\(entries.count) Found \(entries.count == 1 ? "Entry" : "Entries")"
            return phase == .done ? "\(what) Forgotten" : "Forget \(what)?"
        }
    }

    /// The app's side. Nothing leaves the list unless you said so to macOS.
    struct ForgetHooks {
        var entries: () -> [Forget.Entry] = { [] }
        var isItYou: (_ reason: String) async -> Bool = { _ in false }
        var forget: (_ findings: [String], _ connections: [String]) -> Void = { _, _ in }
    }

    /// Which entries a request means: all, only questions, only stops, or those unseen for a day, of one program or any.
    static func forgetChoice(_ all: [Forget.Entry], which: String, program: String?, now: Date = Date()) -> [Forget.Entry] {
        let picked: [Forget.Entry]
        switch which {
        case "questions": picked = all.filter { !$0.blocks }
        case "stops": picked = all.filter(\.blocks)
        case "older": picked = all.filter { $0.lastSeen < now.addingTimeInterval(-86_400) }
        default: picked = all
        }
        guard let program, !program.isEmpty else { return picked }
        return picked.filter { $0.name.localizedCaseInsensitiveContains(program) || $0.program.localizedCaseInsensitiveContains(program) }
    }

    /// Runs the model's `forget_found`: nothing leaves the list by it.
    func proposeForget(_ call: AssistantCall) -> Found {
        guard !words.isEmpty, !aboutRecord else { return Found(text: "Only the person can ask for this, in their own words.", failed: true) }
        guard let id = messages.last?.id, messages.last?.forget == nil else { return Found(text: "One card for one question. The person has it.", failed: true) }
        let asked = call.values["which"] as? String ?? ""
        let which = ["questions", "stops", "older"].contains(asked) ? asked : "all"
        let named = AssistantTools.plain(call.values["program"] as? String ?? "", 40)
        let program: String? = named.isEmpty ? nil : named
        let chosen = Self.forgetChoice(forgetting.entries(), which: which, program: program)
        let scope = ["all": "everything", "questions": "the questions", "stops": "what would be stopped", "older": "what wasn't seen for a day"][which]!
            + (program.map { " of \($0)" } ?? "")
        guard !chosen.isEmpty else { return Found(text: "Found has nothing like that: \(scope). Nothing to forget.") }
        let card = Forget(entries: chosen, scope: scope)
        change(id) { $0.forget = card }
        let lines = card.groups.prefix(8).map { "- \($0.name): \($0.count)" } + (card.groups.count > 8 ? ["- and \(card.groups.count - 8) more programs"] : [])
        return Found(text: "\(chosen.count) Found entries, \(scope):\n" + lines.joined(separator: "\n")
                     + "\nThe person sees this on a card under your answer and forgets them there with Touch ID. You can't. Nothing has left the list yet. "
                     + "Decisions, rules and patterns stay, and what happens again comes back. Say so in a sentence.")
    }

    func dismissForget(_ id: Message.ID) {
        change(id) { if $0.forget?.phase != .confirming { $0.forget = nil } }
    }

    /// Your button: Touch ID, then the card's entries leave Found.
    func forget(_ id: Message.ID) {
        guard let card = messages.first(where: { $0.id == id })?.forget, card.phase == .waiting, !card.entries.isEmpty else { return }
        change(id) { $0.forget?.phase = .confirming; $0.forget?.note = nil }
        Task { [weak self] in
            let n = card.entries.count
            let yes = await self?.forgetting.isItYou("forget \(n == 1 ? "a Found entry" : "\(n) Found entries")") ?? false
            // Cleared meanwhile: what you can't see any more isn't forgotten.
            guard let self, self.messages.contains(where: { $0.id == id && $0.forget?.phase == .confirming }) else { return }
            guard yes else { return self.change(id) { $0.forget?.phase = .waiting; $0.forget?.note = "It wasn't confirmed, so nothing was forgotten." } }
            self.forgetting.forget(card.entries.filter { !$0.connection }.map(\.id), card.entries.filter(\.connection).map(\.id))
            self.change(id) { $0.forget?.phase = .done }
        }
    }
}
