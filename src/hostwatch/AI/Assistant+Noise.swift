import Foundation

/// "Too many file questions since Claude wrote my tests": Hostwatch reads protection's findings and your latest answers
/// in the decision log, and puts a card under
/// the answer with each program and folder to allow. You allow them with Touch ID. The model can't.
/// source: docs/adr/0040-quiet-the-noise.md
extension Assistant {
    struct Noise: Equatable {
        enum Phase { case waiting, confirming, done, undone }
        var plan: NoisePlan
        var off: Set<String> = []
        var phase = Phase.waiting
        var note: String?
        var chosen: [NoisePlan.Item] { plan.items.filter { !off.contains($0.id) } }
    }

    /// The app's side. Nothing changes unless you said so to macOS.
    struct NoiseHooks {
        var plan: (_ since: Date, _ program: String?) -> NoisePlan = { _, _ in NoisePlan() }
        var isItYou: (_ reason: String) async -> Bool = { _ in false }
        /// Allows each program in its folder, and returns the way back.
        var allow: (_ items: [NoisePlan.Item]) -> (() -> Void) = { _ in {} }
    }

    /// Runs the model's `quiet_noise`: nothing changes by it.
    func proposeQuiet(_ call: AssistantCall) -> Found {
        guard !words.isEmpty, !aboutRecord else { return Found(text: "Only the person can ask for this, in their own words.", failed: true) }
        guard let id = messages.last?.id, messages.last?.noise == nil else { return Found(text: "One card for one question. The person has it.", failed: true) }
        let program = (call.values["program"] as? String).map { AssistantTools.plain($0, 40) }
        let plan = noising.plan(NoisePlan.since(call.values["since"] as? String), program?.isEmpty == true ? nil : program)
        guard !plan.items.isEmpty || !plan.left.isEmpty else {
            return Found(text: "No program was asked about in a protected folder in that time\(program.map { " matching \($0)" } ?? ""). "
                         + "Try a longer since, or no program. Notices about new patterns are decided in Patterns, not here.")
        }
        change(id) { $0.noise = Noise(plan: plan) }
        let lines = plan.items.map { i in
            "- allow \(i.name) in \(AccessRules.display(i.folder)), the closest folder holding every file it asked about: asked \(i.questions) times"
                + (i.answers > 0 ? ", let through \(i.answers) times in the decision log" : "")
                + (i.last.map { ", last \($0.action) for \(AccessRules.display($0.file)) at \($0.date.formatted(date: .omitted, time: .shortened))" } ?? "")
        }
            + plan.left.map { "- left for the person, \($0.why): \($0.name) in \($0.what)" }
        return Found(text: lines.joined(separator: "\n")
                     + "\nThe person sees this on a card under your answer, unticks what they don't want, and allows it there with Touch ID. "
                     + "You can't. Nothing has changed yet. Say in a sentence or two what it would quiet and that it stays watched.")
    }

    func toggleNoise(_ id: Message.ID, _ item: NoisePlan.Item) {
        change(id) { m in
            guard m.noise?.phase == .waiting else { return }
            if m.noise?.off.contains(item.id) == true { m.noise?.off.remove(item.id) } else { m.noise?.off.insert(item.id) }
        }
    }

    func dismissNoise(_ id: Message.ID) {
        change(id) { if $0.noise?.phase != .confirming { $0.noise = nil } }
        noiseUndo[id] = nil
    }

    /// Your button: Touch ID, then each program is allowed in its folder, recorded as your decision.
    func quiet(_ id: Message.ID) {
        guard let n = messages.first(where: { $0.id == id })?.noise, n.phase == .waiting, !n.chosen.isEmpty else { return }
        change(id) { $0.noise?.phase = .confirming; $0.noise?.note = nil }
        let items = n.chosen
        Task { [weak self] in
            let yes = await self?.noising.isItYou("allow \(items.count == 1 ? items[0].name : "\(items.count) programs") in their folders") ?? false
            // Cleared meanwhile: what you can't see any more isn't allowed.
            guard let self, self.messages.contains(where: { $0.id == id && $0.noise?.phase == .confirming }) else { return }
            guard yes else { return self.change(id) { $0.noise?.phase = .waiting; $0.noise?.note = "It wasn't confirmed, so nothing changed." } }
            self.noiseUndo[id] = self.noising.allow(items)
            self.change(id) { $0.noise?.phase = .done }
        }
    }

    func undoQuiet(_ id: Message.ID) {
        guard messages.first(where: { $0.id == id })?.noise?.phase == .done, let back = noiseUndo.removeValue(forKey: id) else { return }
        back()
        change(id) { $0.noise?.phase = .undone }
    }
}
