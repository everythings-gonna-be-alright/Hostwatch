import AppKit
import SwiftUI

// The firewall's questions, in the shared question window (QuestionInbox): a burst of connections fills a list beside
// the card, not a window each.

typealias FirewallQuestionsPanel = QuestionInboxPanel<FirewallPrompt, FirewallQuestions>
typealias FirewallQuestionsView = QuestionInboxView<FirewallPrompt, FirewallQuestions>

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
    override func icon(_ item: FirewallPrompt) -> NSImage { ProcessIcons.icon(item.event.proc) }
    override func answerOnce(_ ids: [UUID], allow: Bool) { answer(ids, allow: allow, once: true) }

    override func card(_ item: FirewallPrompt) -> AnyView {
        AnyView(FirewallPromptView(firewall: firewall, id: item.id, chain: launchChain(item)))
    }
    override func several(_ items: [FirewallPrompt]) -> AnyView { AnyView(FirewallSeveralView(questions: self, chosen: items)) }
    override func row(_ item: FirewallPrompt) -> AnyView { AnyView(FirewallQuestionRow(prompt: item)) }

    func launchChain(_ prompt: FirewallPrompt) -> LaunchChainReport? {
        if let known = chains[prompt.id] { return known }
        let report = chain(prompt.event)
        chains[prompt.id] = report
        return report
    }

    /// Answers each one the firewall still asks: an earlier answer in the same batch may have answered it already
    /// (Once and Always decide a pattern, Always Block a destination).
    func answer(_ ids: [UUID], allow: Bool, once: Bool) {
        for id in ids where firewall.prompts.contains(where: { $0.id == id }) {
            firewall.resolve(id, allow: allow, once: once)
        }
        tidy()
    }

    /// Forgets what was answered: the selection and the remembered launch chains.
    override func tidy() {
        super.tidy()
        let live = Set(firewall.prompts.map(\.id))
        chains = chains.filter { live.contains($0.key) }
    }
}

private struct FirewallQuestionRow: View {
    let prompt: FirewallPrompt

    var body: some View {
        QuestionRow(icon: ProcessIcons.icon(prompt.event.proc), who: prompt.who,
                    what: "\(prompt.destination):\(prompt.event.remotePort)") {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(FirewallPromptView.waited(context.date.timeIntervalSince(prompt.since)))
            }
        }
    }
}

/// Several chosen in the list: the four answers for all of them.
private struct FirewallSeveralView: View {
    @ObservedObject var questions: FirewallQuestions
    let chosen: [FirewallPrompt]

    var body: some View {
        let ids = chosen.map(\.id)
        VStack(alignment: .leading, spacing: 0) {
            QuestionBanner(kind: .net, title: "\(chosen.count) connections") { EmptyView() }
            VStack(alignment: .leading, spacing: 12) {
                Text(Set(chosen.map(\.who)).sorted().joined(separator: ", ")).font(.title3.weight(.semibold))
                Text(chosen.map(\.destination).joined(separator: ", "))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(4)
                Spacer(minLength: DS.Space.m)
                QuestionAnswers(alwaysBlock: { questions.answer(ids, allow: false, once: false) },
                                blockOnce: { questions.answer(ids, allow: false, once: true) },
                                allowOnce: { questions.answer(ids, allow: true, once: true) },
                                alwaysAllow: { questions.answer(ids, allow: true, once: false) },
                                blockOnceIsCancel: true,
                                help: ("Block each one's destination for its program from now on",
                                       "Block these connections. Next time you're asked again",
                                       "Let these connections through. Next time you're asked again",
                                       "Allow each one, and every connection of its pattern from now on"),
                                scope: Self.scope(chosen))
            }
            .padding(.horizontal, 22).padding(.top, 4).padding(.bottom, 22)
        }
        .frame(minHeight: 340, alignment: .top)
    }

    /// Several at once: a word only when one of them would be allowed widely, or some can only be allowed once.
    static func scope(_ chosen: [FirewallPrompt]) -> AnswerScope.Lines {
        let named = chosen.filter { !$0.isUnknownProgram }
        let wide = named.map { AnswerScope.place($0.patternKey.split(separator: "|").last.map(String.init) ?? "") }.filter(\.wide)
        guard !named.isEmpty else { return AnswerScope.Lines(allow: AnswerScope.unknownAllow, allowIsWide: false, allowOffered: false) }
        var notes = wide.first.map { ["Some may reach \($0.text)"] } ?? []
        if named.count < chosen.count { notes.append("Unnamed programs only once") }
        return AnswerScope.Lines(allow: notes.isEmpty ? nil : notes.joined(separator: ". "), allowIsWide: !wide.isEmpty, allowOffered: true)
    }
}
