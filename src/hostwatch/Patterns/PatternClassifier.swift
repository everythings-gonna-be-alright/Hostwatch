import AppKit
import Combine
import Foundation

// MARK: - Batch classification with the strong model

@MainActor
final class PatternClassifier: ObservableObject {
    @Published private(set) var running = false {
        didSet { if oldValue && !running { DispatchQueue.main.async { [weak self] in self?.continueAll() } } }
    }

    /// "Classify with AI" for every New pattern: batches one after another, with progress.
    struct BulkRun: Equatable {
        var total: Int
        var done = 0
        var apply: Bool                 // apply the verdicts (never Safe for high risk or interpreters), or keep suggestions
        var attempted: Set<String> = []
        var batch: [String] = []
        /// Only these patterns (what the list shows, or what you selected); nil for every New pattern.
        var only: Set<String>? = nil
    }
    @Published private(set) var bulk: BulkRun?
    @Published private(set) var lastMessage = ""
    /// The last batch was cancelled or failed: a bulk run stops instead of failing every batch after it. Cleared when a
    /// new run starts (it was read from `lastMessage`, and "Cancelled." stopped the next Classify with AI before it began).
    private var halted = false
    /// The provider run that may still report: one you cancelled must not end the next.
    private var providerRun: UUID?
    @Published private(set) var totalCost: Double = 0
    @Published var autoClassify: Bool {
        didSet { UserDefaults.sealed.set(autoClassify, forKey: "autoClassifyPatterns") }
    }

    /// Which AI classifies new patterns (and answers Ask, see AIEngine.askEngine).
    @Published var engine: AIEngine {
        didSet { UserDefaults.sealed.set(engine.rawValue, forKey: AIEngine.key); leftForYou.removeAll() }
    }

    /// Who started a pattern's example (the app's recorded launches): added to every triage prompt.
    var context: ((SignatureEntry) -> TriageContext?)?
    /// Pattern by pattern, as it happens (Classify with AI ▸ the live list).
    let live = ClassifyLive()
    private let store: SignatureStore
    /// Tests inject a model; otherwise the one chosen in Settings, read at each use.
    private let injectedModel: LocalTriageModel?
    private var localModel: LocalTriageModel { injectedModel ?? LocalModelChoice.model() }
    private var timer: Timer?
    private var process: Process?
    private var localTask: Task<Void, Never>?
    /// Patterns the on-device pass already left for you (Claude off): not re-run every cycle.
    private var leftForYou = Set<String>()
    let batchSize = 40

    var localStatus: LocalModelStatus { localModel.status() }

    init(store: SignatureStore, localModel: LocalTriageModel? = nil) {
        self.store = store
        self.injectedModel = localModel
        autoClassify = UserDefaults.sealed.bool(forKey: "autoClassifyPatterns")
        engine = AIEngine.load()
        scheduleAutomatic()
    }

    /// Automatic suggestions are calls nobody asked for, on your Claude plan or key: one look every ten minutes, at a
    /// random extra one to three minutes, so they never come as a steady beat.
    nonisolated static let automaticEvery: TimeInterval = 600
    nonisolated static let automaticJitter: ClosedRange<TimeInterval> = 60...180
    nonisolated static func automaticDelay(jitter: TimeInterval = .random(in: automaticJitter)) -> TimeInterval {
        automaticEvery + min(max(jitter, automaticJitter.lowerBound), automaticJitter.upperBound)
    }

    private func scheduleAutomatic() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: Self.automaticDelay(), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.scheduleAutomatic()
                guard self.autoClassify, !self.running else { return }
                // Let new patterns settle for a minute so each batch is meaningful.
                let ready = self.store.unclassifiedForReview(limit: self.batchSize + self.leftForYou.count)
                    .filter { Date().timeIntervalSince($0.firstSeen) > 60 && !self.leftForYou.contains($0.id) }
                    .prefix(self.batchSize).map { $0 }
                if !ready.isEmpty { self.classify(ready) }
            }
        }
    }

    /// The local model's instructions, with the batch and the answer format: one prompt, so Claude and the local
    /// model judge on the same facts.
    nonisolated static var systemPrompt: String {
        TriagePrompt.instructions + "\n"
            + "You get a numbered list of patterns observed on one Mac, each with its facts. Classify each one: "
            + "SAFE, SUSPICIOUS, DANGEROUS, or UNKNOWN when the facts aren't enough.\n"
            + "Output ONLY a JSON array, no prose, no code fences:\n"
            + #"[{"id": <number>, "verdict": "SAFE|SUSPICIOUS|DANGEROUS|UNKNOWN", "reason": "<= 20 words naming the deciding fact"}]"#
    }

    /// New patterns nobody decided and no AI has looked at yet.
    var classifiable: [SignatureEntry] {
        store.allEntries.filter { store.status(forKey: $0.id) == .unclassified && $0.suggestion == nil && $0.reopened == nil
            && !leftForYou.contains($0.id) }
    }

    /// Patterns among `keys` that "Apply the Verdicts" changes: New ones the AI answers, plus those it already answered.
    /// Reopened patterns count: you asked for these, so the AI looks at them (told why they were reopened).
    func undecided(in keys: Set<String>) -> Int {
        keys.compactMap { store.entry($0) }.filter { store.status(forKey: $0.id) == .unclassified }.count
    }

    /// New patterns among `keys` that Classify with AI would take (all New patterns when nil). Automatic runs (nil)
    /// leave reopened patterns to you; an explicit scope includes them.
    func classifiable(in keys: Set<String>?) -> [SignatureEntry] {
        guard let keys else { return classifiable }
        return store.allEntries.filter { keys.contains($0.id) && store.status(forKey: $0.id) == .unclassified
            && $0.suggestion == nil }
    }

    /// Classifies New patterns, `batchSize` at a time (high-risk first, then most recent): every one, or only
    /// `only` (the patterns a list shows, or the ones you selected). Asking for them again retries what an earlier
    /// pass left for you.
    /// Applying the verdicts marks patterns Safe: it waits for Touch ID when you turned it on (ADR 0047).
    func classifyAll(apply: Bool, only: Set<String>? = nil, confirmed: Bool = false) {
        if apply, PresenceGate.live.waits("apply the AI's verdicts", confirmed: confirmed,
                                          then: { [weak self] in self?.classifyAll(apply: true, only: only, confirmed: true) }) { return }
        guard bulk == nil, !running else {
            lastMessage = "A classification is already running: wait for it, or cancel it."
            return
        }
        var accepted = 0
        if let only {
            leftForYou.subtract(only)
            // Patterns the AI already answered: applying uses that answer instead of asking again (they used to be
            // skipped, so applying to a selection of them changed nothing).
            // Apply the Verdicts is your decision: every AI answer applies, Safes for run-anything tools included.
            if apply { accepted = store.acceptSuggestions(keys: Array(only), yours: true) }
        }
        let todo = classifiable(in: only)
        guard !todo.isEmpty else {
            lastMessage = accepted > 0 ? "Applied \(accepted) earlier AI suggestion\(accepted == 1 ? "" : "s")."
                : only == nil ? "Nothing to classify." : "Nothing New to classify there."
            return
        }
        halted = false
        bulk = BulkRun(total: todo.count, apply: apply, only: only)
        live.start(engine: engineText)
        continueAll()
    }

    func cancelAll() {
        bulk = nil
        cancel()
        live.finishOpen(.left("cancelled"))
    }

    /// A Safe the app never takes from an AI.
    nonisolated static func staysYours(_ e: SignatureEntry) -> Bool { SignatureBuilder.aiSafeRefusal(e) != nil }

    /// Why an AI's Safe isn't applied to this pattern, in its own terms.
    nonisolated static func yoursBecause(_ e: SignatureEntry) -> String {
        (SignatureBuilder.aiSafeRefusal(e) ?? "it's yours to decide") + ", so only you can mark it Safe"
    }

    /// The live list's state for an answer, from what the store actually did with it. An AI answer is often kept as a
    /// suggestion and the pattern stays New (high-risk, sent back to you, a run-anything tool, or AI answers waiting
    /// for you): the list said "Safe" anyway, and the pattern looked decided, then New again. Now it says which, and why.
    private func liveState(_ status: SignatureStatus, _ e: SignatureEntry, by: String, _ reason: String) -> ClassifyLive.Step.State {
        // Apply the Verdicts is your decision: applied as the answer arrives (it used to wait for the next batch, so
        // the list showed a verdict the table didn't have yet).
        if bulk?.apply == true { store.acceptSuggestions(keys: [e.id], yours: true) }
        let now = store.status(forKey: e.id)
        if now != .unclassified {
            let yours = status == .safe && Self.staysYours(e) && bulk?.apply == true
            return .done(now, by: by, reason: reason + (yours ? " · applied as your decision" : ""))
        }
        return .yours(status, by: by, reason: reason, why: Self.whyItWaits(status, store.entry(e.id) ?? e, autoAccept: store.autoAcceptAI))
    }

    /// Why an AI's answer was kept as a suggestion and the pattern stays New. Pure.
    nonisolated static func whyItWaits(_ status: SignatureStatus, _ e: SignatureEntry, autoAccept: Bool) -> String {
        if status == .safe, staysYours(e) { return yoursBecause(e) }
        if e.risk == .high { return "it's high-risk, so only you decide it" }
        if let why = e.reopened { return "it came back to you (\(why)), so only you decide it" }
        if !autoAccept { return "AI answers wait for you to accept them in Needs You (Settings ▸ Checks and Suggestions can apply them by themselves)" }
        return "it's yours to decide"
    }

    /// "· 7 wait for you in Needs You": the answers in `batch` kept as suggestions, for the summary line.
    private func waiting(_ batch: [SignatureEntry]) -> String {
        let n = batch.filter { store.status(forKey: $0.id) == .unclassified && store.entry($0.id)?.suggestion != nil }.count
        return n == 0 ? "" : " · \(n) wait for you in Needs You"
    }

    /// Your decision from the live list (a pattern the AI may not decide): applied as yours.
    func decide(_ key: String, _ status: SignatureStatus) {
        store.set(status, keys: [key], note: "decided in Classify with AI")
        live.set(key, .done(status, by: "You", reason: ""))
    }

    /// The engine and its models in words, for the live list's header.
    var engineText: String {
        let local = (localModel as? any LocalAIModel)?.origin ?? "local model"
        let claude = AIProvider.current.strongName
        switch engine {
        case .onDevice: return "Local model: \(local)"
        case .claude: return claude
        case .hybrid: return "Local model first (\(local)), then \(claude)"
        }
    }

    private var localName: String { (localModel as? any LocalAIModel)?.origin ?? "local model" }

    private func continueAll() {
        guard var run = bulk, !running else { return }
        // You chose Apply the Verdicts: the AI's answers are applied as your decision (ADR 0013).
        if run.apply, !run.batch.isEmpty { store.acceptSuggestions(keys: run.batch, yours: true) }
        // Cancelled, or Claude unavailable or failing: stop rather than fail every remaining batch.
        if halted {
            bulk = nil
            return
        }
        run.done = min(run.total, run.attempted.count)
        let next = classifiable(in: run.only).filter { !run.attempted.contains($0.id) }
            .sorted { $0.risk != $1.risk ? $0.risk > $1.risk : $0.lastSeen > $1.lastSeen }
            .prefix(batchSize)
        guard !next.isEmpty else {
            lastMessage = "Classified \(run.attempted.count) patterns" + (run.apply ? ", verdicts applied." : ". See Patterns ▸ Needs You.")
            bulk = nil
            return
        }
        run.batch = next.map(\.id)
        run.attempted.formUnion(run.batch)
        bulk = run
        classify(Array(next))
        if !running { bulk = nil }       // nothing could run (no engine): stop instead of looping
    }

    func classifyNow() {
        leftForYou.removeAll()   // an explicit request retries everything
        let batch = store.unclassifiedForReview(limit: batchSize)
        guard !batch.isEmpty else { lastMessage = "Nothing to classify."; return }
        classify(batch)
    }

    func cancel() {
        localTask?.cancel()
        localTask = nil
        providerRun = nil
        process?.terminate()
        process = nil
        running = false
        halted = true
        lastMessage = "Cancelled."
    }

    /// On-device first pass when available, then Claude for the rest (each step optional).
    /// Baseline: the on-device model only (never Claude) for these patterns; whatever it can't settle,
    /// and anything high-risk, stays New for you.
    /// `applyAs`: during the learning day, a sure Safe is applied with this note (unless an AI may never allow the
    /// pattern alone, `aiSafeRefusal`); otherwise every answer is a suggestion.
    func triageOnDevice(keys: [String], applyAs note: String? = nil) {
        let model = localModel
        guard model.status().isReady else { return }
        let batch = keys.compactMap { store.entry($0) }
        let contexts = batch.map { context?($0) }
        let prompts = zip(batch, contexts).map { TriagePrompt.pattern($0, context: $1) }
        let warned = Dictionary(zip(batch, contexts).map { ($0.id, !TriagePrompt.warningSigns($0, context: $1).isEmpty) },
                                uniquingKeysWith: { a, _ in a })
        Task { [weak self] in
            for (entry, prompt) in zip(batch, prompts) {
                if Task.isCancelled { return }
                let verdict = try? await model.triage(prompt)
                guard let self else { return }
                if case .settle(let status, let why) = TriageRouter.route(risk: entry.risk, local: verdict, claudeEnabled: false, warned: warned[entry.id] ?? false) {
                    if let note, status == .safe, SignatureBuilder.aiSafeRefusal(entry) == nil {
                        self.store.set(.safe, keys: [entry.id], source: "on-device", note: note)
                    } else {
                        self.store.suggest(status, key: entry.id, source: "on-device", note: why)
                    }
                }
            }
        }
    }

    private func classify(_ batch: [SignatureEntry]) {
        guard !running else { return }
        let claudeOn = engine.usesClaude && AIProvider.current.problem == nil
        let local = localModel.status()
        guard engine.usesOnDevice && local.isReady else {
            if claudeOn { sendToClaude(batch) }
            else if engine == .onDevice { halted = true; lastMessage = local.label + " (Settings ▸ Models)." }
            else { halted = true; lastMessage = AIProvider.current.problem ?? "No cloud model is set up." }
            return
        }
        running = true
        lastMessage = "On-device triage of \(batch.count) patterns…"
        let model = localModel
        let asker = localName
        live.add(batch, as: .waiting("local model"))
        let contexts = batch.map { context?($0) }
        let prompts = zip(batch, contexts).map { TriagePrompt.pattern($0, context: $1) }
        let warned = Dictionary(zip(batch, contexts).map { ($0.id, !TriagePrompt.warningSigns($0, context: $1).isEmpty) },
                                uniquingKeysWith: { a, _ in a })
        localTask = Task { [weak self] in
            var escalate: [SignatureEntry] = []
            var settled = 0, flagged = 0, left = 0
            for (entry, prompt) in zip(batch, prompts) {
                if Task.isCancelled { return }
                self?.live.set(entry.id, .asking(asker))
                let verdict = try? await model.triage(prompt)
                guard let self else { return }
                switch TriageRouter.route(risk: entry.risk, local: verdict, claudeEnabled: claudeOn, warned: warned[entry.id] ?? false) {
                case .settle(let status, let note):
                    self.store.suggest(status, key: entry.id, source: "on-device", note: note)
                    self.live.set(entry.id, self.liveState(status, entry, by: "Local", note))
                    if status == .safe { settled += 1 } else { flagged += 1 }
                case .escalate:
                    escalate.append(entry)
                    self.live.set(entry.id, .waiting("Claude next" + (verdict.map { ": local said \($0.verdict.rawValue.lowercased()), \($0.confidence.rawValue) confidence" } ?? "")))
                case .leave:
                    self.leftForYou.insert(entry.id)
                    self.live.set(entry.id, .left(verdict.map { "local model: \($0.verdict.rawValue.lowercased()), \($0.reason)" } ?? "the local model didn't answer"))
                    left += 1
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.running = false
            self.localTask = nil
            var parts = ["On-device: \(settled) safe"]
            if flagged > 0 { parts.append("\(flagged) flagged") }
            if left > 0 { parts.append("\(left) left for you") }
            if !escalate.isEmpty { parts.append("\(escalate.count) sent to \(AIProvider.current.name)") }
            self.lastMessage = parts.joined(separator: ", ") + self.waiting(batch)
            if !escalate.isEmpty { self.sendToClaude(escalate, prefix: self.lastMessage) }
        }
    }

    private func sendToClaude(_ batch: [SignatureEntry], prefix: String = "") {
        guard !running else { return }
        let provider = AIProvider.current
        if provider != .claudeCode { return sendToProvider(batch, provider, prefix: prefix) }
        guard let claude = ClaudeLocator.path else {
            halted = true
            lastMessage = "Claude Code CLI not found."
            return
        }
        running = true
        lastMessage = (prefix.isEmpty ? "" : prefix + " · ") + "Classifying \(batch.count) patterns with Claude…"
        live.add(batch, as: .waiting("Claude"))
        let who = ClaudeModelChoice.current == .cliDefault ? "Claude" : "Claude \(ClaudeModelChoice.current.rawValue.capitalized)"
        for e in batch { live.set(e.id, .asking(who)) }

        let prompt = Self.prompt(for: batch, contexts: batch.map { context?($0) })
        run(claude: claude, prompt: prompt, batch: batch)
    }

    private func run(claude: String, prompt: String, batch: [SignatureEntry]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: claude)
        process.currentDirectoryURL = AppPaths.support
        process.arguments = ["-p", "--output-format", "json", "--no-session-persistence",
                             "--setting-sources", "", "--strict-mcp-config", "--tools", "",
                             "--system-prompt", Self.systemPrompt] + ClaudeModelChoice.arguments
        process.environment = ClaudeLocator.environment
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        process.terminationHandler = { proc in
            let out = stdout.fileHandleForReading.readDataToEndOfFile()
            let err = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let status = proc.terminationStatus
            let ended = ObjectIdentifier(proc)
            DispatchQueue.main.async { self.finish(out: out, err: err, status: status, batch: batch, from: ended) }
        }
        do { try process.run() } catch {
            running = false
            halted = true
            lastMessage = "Cannot start claude: \(error.localizedDescription)"
            live.finishOpen(.failed("Claude didn't start"))
            return
        }
        self.process = process
        DispatchQueue.global().async {
            stdin.fileHandleForWriting.write(Data(Secrets.mask(prompt).utf8))   // never send a secret
            try? stdin.fileHandleForWriting.close()
        }
    }

    private func finish(out: Data, err: String, status: Int32, batch: [SignatureEntry], from ended: ObjectIdentifier) {
        // Only the current run's Claude: one you cancelled reports in after it's killed, and ended the run you started next.
        guard running, process.map(ObjectIdentifier.init) == ended else { return }
        running = false
        process = nil
        let parsed = try? JSONSerialization.jsonObject(with: out) as? [String: Any]
        if let parsed { MainActor.assumeIsolated { ClaudeUsage.shared.add(result: parsed, .classify) } }
        guard status == 0,
              let obj = parsed,
              let text = obj["result"] as? String
        else {
            halted = true
            lastMessage = "Claude failed: " + String(err.trimmingCharacters(in: .whitespacesAndNewlines).suffix(200))
            live.finishOpen(.failed("Claude failed"))
            return
        }
        totalCost += obj["total_cost_usd"] as? Double ?? 0
        guard let classified = apply(text, batch: batch, by: "Claude") else { return }
        lastMessage = classified + String(format: " · total $%.3f", totalCost)
    }

    /// Codex, Gemini or an API: the same prompt and answer as Claude's, through `StrongAI`.
    private func sendToProvider(_ batch: [SignatureEntry], _ provider: AIProvider, prefix: String) {
        running = true
        let name = provider.name
        lastMessage = (prefix.isEmpty ? "" : prefix + " · ") + "Classifying \(batch.count) patterns with \(name)…"
        live.add(batch, as: .waiting(name))
        for e in batch { live.set(e.id, .asking(name)) }
        let prompt = Self.prompt(for: batch, contexts: batch.map { context?($0) })
        let run = UUID()
        providerRun = run
        localTask = Task { [weak self] in
            let result: Result<String, Error>
            do { result = .success(try await StrongAI.complete(system: Self.systemPrompt, prompt: prompt, provider: provider)) }
            catch { result = .failure(error) }
            guard let self, !Task.isCancelled, self.providerRun == run else { return }
            self.running = false
            self.localTask = nil
            switch result {
            case .success(let text):
                if let classified = self.apply(text, batch: batch, by: name) { self.lastMessage = classified }
            case .failure(let error):
                self.halted = true
                self.lastMessage = error.localizedDescription
                self.live.finishOpen(.failed("\(name) failed"))
            }
        }
    }

    /// The verdicts in a strong model's answer, as suggestions. Nil, with the reason shown, when it can't be read.
    private func apply(_ text: String, batch: [SignatureEntry], by name: String) -> String? {
        guard let start = text.firstIndex(of: "["), let end = text.lastIndex(of: "]"),
              let data = String(text[start...end]).data(using: .utf8),
              let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else {
            halted = true
            lastMessage = "Could not parse \(name)'s answer."
            live.finishOpen(.failed("\(name)'s answer couldn't be read"))
            return nil
        }
        var tally: [SignatureStatus: Int] = [:]
        for item in items {
            guard let id = (item["id"] as? NSNumber)?.intValue, id >= 1, id <= batch.count,
                  let word = (item["verdict"] as? String)?.uppercased(),
                  let verdict = Verdict(rawValue: word) else { continue }
            let status = SignatureStatus(verdict: verdict)
            store.suggest(status, key: batch[id - 1].id, source: "claude", note: item["reason"] as? String)
            live.set(batch[id - 1].id, liveState(status, batch[id - 1], by: name, item["reason"] as? String ?? ""))
            tally[status, default: 0] += 1
        }
        let summary = SignatureStatus.allCases.compactMap { s in tally[s].map { "\($0) \(s.rawValue)" } }
        for e in batch { if case .asking? = live.steps.first(where: { $0.id == e.id })?.state { live.set(e.id, .left("\(name) gave no answer for it")) } }
        return "\(name) classified \(items.count): " + summary.joined(separator: ", ") + waiting(batch)
    }

    private static func prompt(for batch: [SignatureEntry], contexts: [TriageContext?]) -> String {
        var blocks = ["Classify these \(batch.count) patterns:"]
        for (i, (e, c)) in zip(batch, contexts).enumerated() {
            blocks.append("\(i + 1).\n" + TriagePrompt.pattern(e, context: c))
        }
        return blocks.joined(separator: "\n\n")
    }

}
