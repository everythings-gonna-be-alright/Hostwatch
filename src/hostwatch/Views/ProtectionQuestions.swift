import AppKit
import SwiftUI

// Protection's questions (a launch or a protected file, held until you answer), in the shared question window
// (QuestionInbox): a burst is a deck of cards. They used to come one after another, each window rebuilt.

typealias ProtectionQuestionsPanel = QuestionInboxPanel<ProtectionAsk, ProtectionQuestions>

/// The launches and file accesses waiting for an answer, for the question window.
@MainActor final class ProtectionQuestions: QuestionInbox<ProtectionAsk> {
    let protection: ProtectionMonitor
    /// Who started a program, worked out once per question (it reads the history).
    let chain: (ActivityEvent) -> LaunchChainReport
    /// Paused the Ctrl+Z way from your shell: the card says how to bring it back after Allow.
    var shellPaused: (ProtectionAsk) -> Bool = { _ in false }
    private var chains: [Int: LaunchChainReport] = [:]
    private var expiry: Timer?

    init(protection: ProtectionMonitor, chain: @escaping (ActivityEvent) -> LaunchChainReport) {
        self.protection = protection
        self.chain = chain
    }

    /// Oldest first. What the AI is still checking isn't a question yet: it shows as a notice.
    override var waiting: [ProtectionAsk] { protection.prompts.filter { !$0.checking } }

    override func program(_ item: ProtectionAsk) -> String { item.event.proc }
    override func who(_ item: ProtectionAsk) -> String { item.event.name }
    override func title(_ item: ProtectionAsk) -> String {
        ProtectionPromptView.title(item, place: item.group.flatMap { protection.placeTitle(group: $0) })
    }
    override func answerOnce(_ ids: [Int], allow: Bool) { answer(ids, allow ? .allowOnce : .blockOnce) }

    override func card(_ item: ProtectionAsk) -> AnyView {
        AnyView(ProtectionPromptView(ask: item, chain: launchChain(item),
                                     place: item.group.flatMap { protection.placeTitle(group: $0) },
                                     fgHint: shellPaused(item), folders: protection.folderChoices(item)) { [weak self] choice in self?.answer([item.id], choice) })
    }

    func launchChain(_ ask: ProtectionAsk) -> LaunchChainReport {
        if let known = chains[ask.id] { return known }
        let report = chain(ask.event)
        chains[ask.id] = report
        return report
    }

    /// Answers each one still waiting: an Always answer may already have settled others of the same pattern.
    /// Several allowed together ask for Touch ID once, not once each.
    func answer(_ ids: [Int], _ choice: ProtectionMonitor.PromptAnswer) {
        let run: @MainActor (Bool) -> Void = { [weak self] confirmed in
            guard let self else { return }
            for id in ids where protection.prompts.contains(where: { $0.id == id }) {
                protection.respond(id, choice, confirmed: confirmed)
            }
            tidy()
        }
        guard choice.allows, ids.count > 1 else { run(false); return }
        protection.presence.then("let \(ids.count) programs go on") { run(true) }
    }

    override func tidy() {
        super.tidy()
        let live = Set(protection.prompts.map(\.id))
        chains = chains.filter { live.contains($0.key) }
    }

    /// Each question waits only until its deadline (macOS gives Endpoint Security a few seconds), in front or behind
    /// it. One timer, for the next one due.
    func scheduleExpiry() {
        expiry?.invalidate()
        expiry = nil
        guard let next = waiting.map(\.deadline).min() else { return }
        expiry = Timer.scheduledTimer(withTimeInterval: max(0.05, next.timeIntervalSinceNow), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.expireDue() }
        }
    }

    func expireDue(now: Date = Date()) {
        let due = waiting.filter { $0.deadline <= now }.map(\.id)
        for id in due { protection.expire(id) }                // each one calls back: the window and the timer follow
        if due.isEmpty { scheduleExpiry() }
    }
}
