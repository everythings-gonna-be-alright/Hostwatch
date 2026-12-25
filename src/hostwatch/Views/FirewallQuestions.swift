import AppKit
import SwiftUI

// The firewall's questions, in the shared question window (QuestionInbox): a burst of connections is a deck of
// cards, not a window each.

typealias FirewallQuestionsPanel = QuestionInboxPanel<FirewallPrompt, FirewallQuestions>

/// The connections waiting for an answer, for the question window.
@MainActor final class FirewallQuestions: QuestionInbox<FirewallPrompt> {
    let firewall: FirewallMonitor
    /// Programs whose launch you're being asked about: their connections wait for that answer.
    @Published var held: Set<Int> = []
    /// Who started a program, worked out once per question (it reads the history).
    var chain: (ActivityEvent) -> LaunchChainReport? = { _ in nil }
    private var chains: [UUID: LaunchChainReport] = [:]

    init(firewall: FirewallMonitor) {
        self.firewall = firewall
    }

    /// Oldest first, as they came.
    override var waiting: [FirewallPrompt] { Self.waiting(firewall.prompts, held: held) }

    static func waiting(_ prompts: [FirewallPrompt], held: Set<Int>) -> [FirewallPrompt] {
        prompts.filter { !held.contains($0.event.pid) && !$0.checking }        // the AI is still looking: a notice
    }

    /// The same program's waiting connections, the shown one first: a burst is usually one program fetching a lot.
    static func sameProgram(as prompt: FirewallPrompt, in waiting: [FirewallPrompt]) -> [FirewallPrompt] {
        waiting.filter { $0.event.proc == prompt.event.proc }
    }

    override func program(_ item: FirewallPrompt) -> String { item.event.proc }
    override func who(_ item: FirewallPrompt) -> String { item.who }
    override func title(_ item: FirewallPrompt) -> String { FirewallPromptView.title(item) }
    override func answerOnce(_ ids: [UUID], allow: Bool) { answer(ids, allow: allow, once: true) }

    override func card(_ item: FirewallPrompt) -> AnyView {
        AnyView(FirewallPromptView(firewall: firewall, id: item.id, chain: launchChain(item)))
    }

    func launchChain(_ prompt: FirewallPrompt) -> LaunchChainReport? {
        if let known = chains[prompt.id] { return known }
        let report = chain(prompt.event)
        chains[prompt.id] = report
        return report
    }

    /// Answers each one the firewall still asks: an earlier answer in the same batch may have answered it already
    /// (Once and Always decide a pattern, Always Block a destination).
    /// Several allowed together ask for Touch ID once, not once each.
    func answer(_ ids: [UUID], allow: Bool, once: Bool) {
        let run: @MainActor (Bool) -> Void = { [weak self] confirmed in
            guard let self else { return }
            for id in ids where firewall.prompts.contains(where: { $0.id == id }) {
                firewall.resolve(id, allow: allow, once: once, confirmed: confirmed)
            }
            tidy()
        }
        guard allow, ids.count > 1 else { run(false); return }
        firewall.presence.then("let \(ids.count) connections through") { run(true) }
    }

    /// Forgets what was answered: the remembered launch chains, and the front card moves on.
    override func tidy() {
        super.tidy()
        let live = Set(firewall.prompts.map(\.id))
        chains = chains.filter { live.contains($0.key) }
    }
}
