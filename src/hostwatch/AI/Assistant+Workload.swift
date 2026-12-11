import Foundation

/// "I started iOS development": the assistant names what to look for and Hostwatch finds the patterns. The list waits in
/// Pattern Composer, where you approve it. The chat's model can't. source: docs/adr/0037-workload-approval.md
extension Assistant {
    struct Proposal: Equatable, Identifiable {
        let id = UUID()
        var list: WorkloadProposal
        var terms: [String]
        /// What you wrote, in your own words: what the list is measured against.
        var words: [String]
    }

    /// Runs the model's `propose_safe`: nothing is marked by it.
    func propose(_ call: AssistantCall) async -> Found {
        guard !words.isEmpty, !aboutRecord else { return Found(text: "Only the person can ask for this, in their own words.", failed: true) }
        guard messages.last?.proposal == nil else { return Found(text: "One list for one question. The person has it.", failed: true) }
        let v = call.values
        let terms = WorkloadRules.terms((v["terms"] as? [Any] ?? []).compactMap { $0 as? String })
        let purpose = AssistantTools.plain(v["purpose"] as? String ?? "", 60)
        guard !terms.isEmpty, !purpose.isEmpty else {
            return Found(text: "Needs purpose and terms: 3 to 10 specific words from the paths, programs or hosts of that work, such as CoreSimulator.", failed: true)
        }
        let id = messages.last?.id
        let list = await composer.hooks.find(purpose, terms)
        guard !Task.isCancelled, messages.last?.id == id else { return Found(text: "Stopped.", failed: true) }
        guard !list.items.isEmpty || !list.left.isEmpty else { return Found(text: "No undecided pattern matches \(terms.joined(separator: ", ")). Try other words.") }
        if let id { change(id) { $0.proposal = Proposal(list: list, terms: terms, words: self.words) } }
        let lines = list.items.map { "- \($0.program): \($0.pattern)" } + list.left.map { "- left for the person, \($0.why): \($0.program): \($0.pattern)" }
        return Found(text: "\(list.items.count) patterns can be approved, \(list.left.count) are left for the person to decide one by one"
                     + (list.more > 0 ? ", \(list.more) more wait for another round" : "")
                     + ". The person reviews them in Pattern Composer, from the button under your answer, and approves there with Touch ID. You can't. "
                     + "Nothing is marked yet.\n" + lines.joined(separator: "\n"))
    }
}
