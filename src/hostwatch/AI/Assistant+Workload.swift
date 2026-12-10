import Foundation

/// "I started iOS development": the assistant finds the patterns of that work, you approve with Touch ID, a second model
/// looks for a trick, and what passes is marked Safe as your decision. The chat's model only names words to look for:
/// it can't approve, and each step after you can only take patterns off. source: docs/adr/0037-workload-approval.md
extension Assistant {
    struct Proposal: Equatable {
        enum Stage: Equatable {
            case ready
            case confirming, checking
            case stopped(String)
            case done(marked: [String], kept: [WorkloadProposal.Left])
            case takenBack
        }
        var list: WorkloadProposal
        /// Unticked by you.
        var off: Set<String> = []
        var stage = Stage.ready
        /// Said under the buttons: the last try wasn't confirmed.
        var note: String?
        /// The model the words behind it were said to. Another one doesn't get them.
        let brain: String
        /// What you wrote, in your own words: what the list is measured against.
        let words: [String]

        var chosen: [WorkloadProposal.Item] { list.items.filter { !off.contains($0.id) } }
    }

    /// The app's side of it, set by AppDelegate.
    struct WorkloadHooks {
        var find: (_ purpose: String, _ terms: [String]) async -> WorkloadProposal = { p, _ in WorkloadProposal(purpose: p) }
        /// Touch ID or the password. True only when it was you.
        var isItYou: (_ count: Int) async -> Bool = { _ in false }
        /// The rules again, on the facts of this moment: why a pattern can't be marked after all, by key.
        var refusals: (_ keys: [String]) async -> [String: String] = { _ in [:] }
        /// Marks them Safe as your decision, and returns the way back.
        var mark: (_ keys: [String], _ note: String) -> (() -> Void) = { _, _ in {} }
    }

    /// Runs the model's `propose_safe`: nothing is marked by it.
    func propose(_ call: AssistantCall, brain: String) async -> Found {
        guard !words.isEmpty, !aboutRecord else { return Found(text: "Only the person can ask for this, in their own words.", failed: true) }
        if let cantCheck { return Found(text: cantCheck, failed: true) }
        guard messages.last?.proposal == nil else { return Found(text: "One list for one question. The person has it.", failed: true) }
        let v = call.values
        let terms = WorkloadRules.terms((v["terms"] as? [Any] ?? []).compactMap { $0 as? String })
        let purpose = AssistantTools.plain(v["purpose"] as? String ?? "", 60)
        guard !terms.isEmpty, !purpose.isEmpty else {
            return Found(text: "Needs purpose and terms: 3 to 10 specific words from the paths, programs or hosts of that work, such as CoreSimulator.", failed: true)
        }
        let id = messages.last?.id
        let list = await workload.find(purpose, terms)
        guard !Task.isCancelled, messages.last?.id == id else { return Found(text: "Stopped.", failed: true) }
        guard !list.items.isEmpty || !list.left.isEmpty else { return Found(text: "No undecided pattern matches \(terms.joined(separator: ", ")). Try other words.") }
        if let id { change(id) { $0.proposal = Proposal(list: list, brain: brain, words: self.words) } }
        let lines = list.items.map { "- \($0.program): \($0.pattern)" } + list.left.map { "- left for the person, \($0.why): \($0.program): \($0.pattern)" }
        return Found(text: "\(list.items.count) patterns can be approved, \(list.left.count) are left for the person to decide one by one"
                     + (list.more > 0 ? ", \(list.more) more wait for another round" : "")
                     + ". The person sees the list under your answer and approves it there with Touch ID. You can't. Nothing is marked yet.\n" + lines.joined(separator: "\n"))
    }

    /// A tick taken off or put back, while it is still yours to change.
    func tick(_ key: String, in message: Message.ID) {
        change(message) { m in
            guard m.proposal?.stage == .ready else { return }
            if m.proposal?.off.remove(key) == nil { m.proposal?.off.insert(key) }
        }
    }

    /// Why this engine can't do the second check, or nil.
    var cantCheck: String? {
        settings.engine == .onDevice ? "The second check needs a stronger model: choose Claude or your server, and ask again." : nil
    }

    /// You pressed Approve. The list is fixed from here.
    func approve(_ id: Message.ID) {
        guard let p = messages.first(where: { $0.id == id })?.proposal, p.stage == .ready, !p.chosen.isEmpty, approving == nil else { return }
        let brain = makeBrain(settings.engine)
        guard cantCheck == nil, brain.identity == p.brain else {
            return change(id) { $0.proposal?.note = self.cantCheck ?? "The model changed. Ask again, so the new one checks what it was told." }
        }
        if let problem = brain.problem { return change(id) { $0.proposal?.note = problem } }
        change(id) { $0.proposal?.stage = .confirming; $0.proposal?.note = nil }
        approving = Task { [weak self] in
            await self?.decide(id, p, brain)
            brain.stop()
            self?.approving = nil
        }
    }

    func stopApproving() { approving?.cancel() }

    func takeBack(_ id: Message.ID) {
        guard let back = wayBack.removeValue(forKey: id) else { return }
        back()
        change(id) { $0.proposal?.stage = .takenBack }
    }

    private func decide(_ id: Message.ID, _ p: Proposal, _ brain: AssistantBrain) async {
        func stop(_ why: String) { change(id) { $0.proposal?.stage = .stopped(why + " Nothing was marked.") } }
        let items = p.chosen
        guard await workload.isItYou(items.count) else {
            return change(id) { $0.proposal?.stage = .ready; $0.proposal?.note = "Not confirmed, so nothing was marked." }
        }
        change(id) { $0.proposal?.stage = .checking }
        let answer: WorkloadCheck.Answer?
        do {
            try Task.checkCancellation()
            let prompt = WorkloadCheck.prompt(words: p.words, items: items)
            let raw = try await brain.reply([AssistantTurn(role: .user, text: prompt, isQuestion: true)], instructions: WorkloadCheck.instructions) { _ in }
            try Task.checkCancellation()
            answer = WorkloadCheck.read(raw, count: items.count)
        } catch {
            return stop(error is CancellationError || Task.isCancelled ? "Stopped." : "The second check didn't finish: \(error.localizedDescription)")
        }
        guard let answer else { return stop("The second check gave no clear answer.") }
        if let trick = answer.trick { return stop("The second check found a possible trick: \(trick)") }
        var passed: [WorkloadProposal.Item] = [], kept: [WorkloadProposal.Left] = []
        func keep(_ i: WorkloadProposal.Item, _ why: String) { kept.append(.init(id: i.id, program: i.program, pattern: i.pattern, why: why)) }
        for (n, item) in items.enumerated() {
            if answer.passed.contains(n + 1) { passed.append(item) } else { keep(item, answer.why[n + 1].flatMap { $0.isEmpty ? nil : $0 } ?? "the second check didn't pass it") }
        }
        // It took a while: a program may have been swapped, or a story opened, since the list was made.
        let late = await workload.refusals(passed.map(\.id))
        passed.removeAll { i in late[i.id].map { keep(i, $0); return true } ?? false }
        guard !Task.isCancelled, messages.contains(where: { $0.id == id }) else { return stop("Stopped.") }
        if !passed.isEmpty { wayBack[id] = workload.mark(passed.map(\.id), "for \(p.list.purpose), confirmed by you and checked twice") }
        change(id) { $0.proposal?.stage = .done(marked: passed.map(\.id), kept: kept) }
    }
}
