import Foundation

/// Pattern Composer: you say what work you do, Hostwatch finds its new patterns, you approve them together. Finding needs
/// no AI. After you press Approve each step can only take patterns off: Touch ID, a model that looks for a trick (your
/// choice for a list of your own, a must for one an AI proposed), and the rules once more.
/// source: docs/adr/0037-workload-approval.md
@MainActor final class PatternComposer: ObservableObject {
    enum Stage: Equatable {
        case describe, finding, review, approve
        case confirming, checking, verifying
        case stopped(String)
        case done(marked: [String], kept: [WorkloadProposal.Left])
        case takenBack

        var running: Bool { self == .confirming || self == .checking || self == .verifying }
    }

    /// The app's side of it, set by AppDelegate.
    struct Hooks {
        var find: (_ purpose: String, _ terms: [String]) async -> WorkloadProposal = { p, _ in WorkloadProposal(purpose: p) }
        var counts: () async -> [String: Int] = { [:] }
        /// Touch ID or the password. True only when it was you.
        var isItYou: (_ count: Int) async -> Bool = { _ in false }
        /// The rules again, on the facts of this moment: why a pattern can't be marked after all, by key.
        var refusals: (_ keys: [String]) async -> [String: String] = { _ in [:] }
        /// Marks them Safe as your decision, and returns the way back.
        var mark: (_ keys: [String], _ note: String) -> (() -> Void) = { _, _ in {} }
        /// Marks one pattern you decided by itself. The way back, or nil when it was decided meanwhile.
        var decide: (_ key: String, _ status: SignatureStatus, _ note: String) -> (() -> Void)? = { _, _, _ in nil }
        var show: (_ keys: [String]) -> Void = { _ in }
        /// Brings the window up.
        var open: () -> Void = {}
    }

    /// What became of a list the assistant proposed, for its card in the chat.
    enum Outcome: Equatable { case marked(Int), stopped, takenBack }

    /// The work, in your own words: what the second check measures the list against.
    @Published var text = ""
    @Published private(set) var stage = Stage.describe
    @Published private(set) var list = WorkloadProposal(purpose: "")
    @Published private(set) var terms: [String] = []
    /// Unticked by you.
    @Published private(set) var off: Set<String> = []
    /// Said beside the buttons: the last try wasn't confirmed, nothing was found.
    @Published private(set) var note: String?
    /// Who looks for a trick. Nil: nobody, the rules alone.
    @Published var checker: AssistantEngine?
    /// New patterns of each kind of work, by its id.
    @Published private(set) var counts: [String: Int] = [:]
    @Published private(set) var outcomes: [UUID: Outcome] = [:]
    @Published private(set) var suggesting = false
    /// An AI had a hand in what is on the list: then the second check isn't optional.
    @Published private(set) var byAI = false
    /// Left for you and decided here, one by one.
    @Published private(set) var decided: [String: SignatureStatus] = [:]
    /// The one waiting for you to confirm.
    @Published private(set) var deciding: String?
    /// What the second check stopped on, when it said which: yours to leave out and go on.
    @Published private(set) var suspects: [WorkloadProposal.Item] = []
    /// The same, as the list you decide one by one: the check's doubt is yours to overrule, with Touch ID, pattern by
    /// pattern, recorded as your decision.
    var doubted: [WorkloadProposal.Left] {
        suspects.map { .init(id: $0.id, program: $0.program, pattern: $0.pattern, why: concerns[$0.id] ?? "the second check doubts it") }
    }
    private var concerns: [String: String] = [:]
    private var undoes: [String: () -> Void] = [:]
    private var proposal: UUID?

    var hooks = Hooks()
    var makeBrain: (AssistantEngine) -> AssistantBrain = { Assistant.brain($0) }
    private(set) var task: Task<Void, Never>?
    private var wayBack: (() -> Void)?

    var chosen: [WorkloadProposal.Item] { list.items.filter { !off.contains($0.id) } }
    var canFind: Bool { !stage.running && stage != .finding && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// Why Approve can't be pressed now, or nil.
    var blocked: String? {
        if chosen.isEmpty { return "Tick at least one pattern." }
        return byAI && checker == nil ? "An AI helped with this list, so a second check is needed." : nil
    }

    /// The model you already chose to talk to, or none: your words go to no other by default.
    func settle(_ settings: AssistantSettings) {
        guard !stage.running, checker == nil else { return }
        checker = settings.chosen && settings.engine != .onDevice ? settings.engine : nil
    }

    func count() {
        Task { [weak self] in
            guard let found = await self?.hooks.counts() else { return }
            self?.counts = found
        }
    }

    // MARK: What you do

    /// A kind of work joins your words, or leaves them, as a line you see and can edit. Find looks for all of it.
    func pick(_ kind: WorkKind) {
        guard !stage.running, stage != .finding else { return }
        text = Self.toggling(kind.words, in: text)
    }

    func picked(_ kind: WorkKind) -> Bool { text.components(separatedBy: "\n").contains(kind.words) }

    static func toggling(_ line: String, in text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        if lines.contains(line) { lines.removeAll { $0 == line } } else { lines.append(line) }
        return lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: "\n")
    }

    /// Looks for the patterns of what you wrote. No model is asked.
    func find() {
        guard canFind else { return }
        byAI = false; proposal = nil
        look(for: WorkKind.terms(for: WorkloadRules.leftOut(text).words))
    }

    func remove(term: String) {
        guard stage == .review else { return }
        look(for: terms.filter { $0 != term })
    }

    func add(term: String) {
        guard stage == .review else { return }
        let more = WorkloadRules.terms([term] + terms)
        guard more.count > terms.count || more.first != terms.first else { note = "“\(AssistantTools.plain(term, 40))” is too common to look for."; return }
        look(for: more)
    }

    /// A list the assistant proposed for what you wrote in the chat.
    func take(_ p: Assistant.Proposal) {
        guard !stage.running else { return hooks.open() }
        if proposal != p.id {
            (list, text, terms, off, note) = (p.list, p.words.joined(separator: "\n"), p.terms, [], nil)
            (byAI, proposal, wayBack, decided, undoes) = (true, p.id, nil, [:], [:])
            stage = .review
        }
        hooks.open()
    }

    func tick(_ keys: [String], on: Bool) {
        guard stage == .review else { return }
        if on { off.subtract(keys) } else { off.formUnion(keys) }
    }

    /// From the list to what you are about to approve.
    func next() { if stage == .review, deciding == nil, !chosen.isEmpty { stage = .approve; note = nil } }

    /// One pattern no list may approve: yours to decide by itself, with the reason in front of you. Safe needs you to
    /// confirm, as a whole list does.
    func decide(_ id: String, _ status: SignatureStatus) {
        guard !stage.running, deciding == nil, task == nil, decided[id] == nil else { return }
        (deciding, note) = (id, nil)
        task = Task { [weak self] in
            let mayGo = status == .safe ? await self?.hooks.isItYou(1) ?? false : true
            guard let self else { return }
            (self.deciding, self.task) = (nil, nil)
            guard !Task.isCancelled else { return }
            guard mayGo else { self.note = "Not confirmed, so nothing was marked."; return }
            guard let back = self.hooks.decide(id, status, "decided by you in Pattern Composer") else { self.note = "It was decided meanwhile."; return }
            (self.decided[id], self.undoes[id]) = (status, back)
        }
    }

    func undo(_ id: String) {
        guard deciding == nil, let back = undoes.removeValue(forKey: id) else { return }
        back()
        decided[id] = nil
    }

    /// The second check stopped on some programs: they are left out with a line in your words, and the list is made
    /// again without them. Approving it asks you and the second check once more.
    func leaveOutSuspects() {
        guard case .stopped = stage, !suspects.isEmpty else { return }
        // One you marked yourself is decided, not left out.
        let lines = WorkloadRules.leaveOutLines(suspects.filter { decided[$0.id] == nil }).filter { !text.contains($0) }
        text = ([text.trimmingCharacters(in: .whitespacesAndNewlines)] + lines).joined(separator: "\n")
        look(for: terms)
    }

    /// Back to the words, or from a result to the list.
    func edit() { if !stage.running { stage = .describe; note = nil; count() } }
    func review() { if !stage.running { stage = .review; note = nil } }
    func startOver() {
        guard !stage.running else { return }
        (text, list, terms, off, note, wayBack, byAI, proposal, suspects) = ("", WorkloadProposal(purpose: ""), [], [], nil, nil, false, nil, [])
        edit()
    }
    func stop() {
        task?.cancel()
        if stage == .finding { stage = .describe }
    }

    func takeBack() {
        guard let back = wayBack else { return }
        wayBack = nil
        back()
        stage = .takenBack
        tell(.takenBack)
    }

    func approve() {
        guard stage == .approve, blocked == nil else { return }
        let items = chosen, brain = checker.map(makeBrain)
        if let problem = brain?.problem { note = problem; return }
        (stage, note) = (.confirming, nil)
        task = Task { [weak self] in
            await self?.decide(items, brain)
            brain?.stop()
            self?.task = nil
        }
    }

    /// Asks the checker for names this work uses, which your words alone may not give. It gets only your words.
    func suggest() {
        guard stage == .review, !suggesting, let checker else { return }
        let brain = makeBrain(checker), words = text, asked = WorkloadRules.leftOut(text).words
        if let problem = brain.problem { note = problem; return }
        suggesting = true
        task = Task { [weak self] in
            let raw = try? await brain.reply([AssistantTurn(role: .user, text: WorkloadCheck.namesPrompt(asked), isQuestion: true)], instructions: WorkloadCheck.namesInstructions) { _ in }
            brain.stop()
            guard let self else { return }
            self.suggesting = false
            self.task = nil
            guard self.stage == .review, self.text == words else { return }
            let more = WorkloadRules.terms(self.terms + WorkloadCheck.names(raw ?? ""))
            guard more.count > self.terms.count else { self.note = "\(checker.title) had no more names."; return }
            self.byAI = true
            self.look(for: more)
        }
    }

    // MARK: The steps

    private func look(for wanted: [String]) {
        let kinds = WorkKind.named(in: WorkloadRules.leftOut(text).words), out = WorkloadRules.leftOut(text).out
        let purpose = byAI && !list.purpose.isEmpty ? list.purpose
            : kinds.isEmpty ? AssistantTools.plain(WorkloadRules.leftOut(text).words, 60) : kinds.prefix(2).map(\.title).joined(separator: ", ")
        (terms, note, wayBack, decided, undoes, suspects) = (wanted, nil, nil, [:], [:], [])
        guard !wanted.isEmpty else {
            (list, off) = (WorkloadProposal(purpose: purpose), [])
            stage = .describe
            note = "Name a program or a tool this work uses, such as Xcode."
            return
        }
        stage = .finding
        task?.cancel()
        task = Task { [weak self] in
            guard var found = await self?.hooks.find(purpose, wanted), !Task.isCancelled, let self else { return }
            found.items.removeAll { WorkloadRules.isLeftOut($0, out) }
            self.list = found
            self.off.formIntersection(found.items.map(\.id))
            self.stage = .review
            self.task = nil
        }
    }

    private func tell(_ outcome: Outcome) { if let proposal { outcomes[proposal] = outcome } }

    private func decide(_ items: [WorkloadProposal.Item], _ brain: AssistantBrain?) async {
        func stop(_ why: String) { stage = .stopped(why + " Nothing was marked."); tell(.stopped) }
        guard await hooks.isItYou(items.count) else {
            (stage, note) = (.approve, "Not confirmed, so nothing was marked.")
            return
        }
        guard !Task.isCancelled else { return stop("Stopped.") }
        var passed = items, kept: [WorkloadProposal.Left] = []
        func keep(_ i: WorkloadProposal.Item, _ why: String) { kept.append(.init(id: i.id, program: i.program, pattern: i.pattern, why: why)) }
        if let brain {
            stage = .checking
            let answer: WorkloadCheck.Answer?
            do {
                let raw = try await brain.reply([AssistantTurn(role: .user, text: WorkloadCheck.prompt(words: [text], items: items), isQuestion: true)],
                                                instructions: WorkloadCheck.instructions) { _ in }
                try Task.checkCancellation()
                answer = WorkloadCheck.read(raw, count: items.count)
            } catch {
                return stop(error is CancellationError || Task.isCancelled ? "Stopped." : "The second check didn't finish: \(error.localizedDescription)")
            }
            guard let answer else { return stop("The second check gave no clear answer.") }
            if let trick = answer.trick {
                suspects = answer.suspects.sorted().compactMap { items.indices.contains($0 - 1) ? items[$0 - 1] : nil }
                concerns = Dictionary(answer.suspects.compactMap { n in
                    items.indices.contains(n - 1) ? answer.why[n].flatMap { $0.isEmpty ? nil : (items[n - 1].id, $0) } : nil
                }, uniquingKeysWith: { a, _ in a })
                return stop("The second check found a possible trick: \(trick)")
            }
            passed = []
            for (n, item) in items.enumerated() {
                if answer.passed.contains(n + 1) { passed.append(item) } else { keep(item, answer.why[n + 1].flatMap { $0.isEmpty ? nil : $0 } ?? "the second check didn't pass it") }
            }
        }
        // It took a while: a program may have been swapped, or a story opened, since the list was made.
        stage = .verifying
        let late = await hooks.refusals(passed.map(\.id))
        passed.removeAll { i in late[i.id].map { keep(i, $0); return true } ?? false }
        guard !Task.isCancelled else { return stop("Stopped.") }
        if !passed.isEmpty {
            wayBack = hooks.mark(passed.map(\.id), "for \(list.purpose), confirmed by you" + (brain == nil ? " in Pattern Composer" : " and checked twice"))
        }
        stage = .done(marked: passed.map(\.id), kept: kept)
        tell(.marked(passed.count))
    }
}
