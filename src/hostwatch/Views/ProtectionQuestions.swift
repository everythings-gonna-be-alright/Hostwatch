import AppKit
import SwiftUI

// Protection's questions (a launch or a protected file, held until you answer), in the shared question window
// (QuestionInbox): a burst fills a list beside the card. They used to come one after another, each window rebuilt.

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
    override func icon(_ item: ProtectionAsk) -> NSImage { ProcessIcons.icon(item.event.proc) }
    override func answerOnce(_ ids: [Int], allow: Bool) { answer(ids, allow ? .allowOnce : .blockOnce) }

    override func card(_ item: ProtectionAsk) -> AnyView {
        AnyView(ProtectionPromptView(ask: item, chain: launchChain(item),
                                     place: item.group.flatMap { protection.placeTitle(group: $0) },
                                     fgHint: shellPaused(item)) { [weak self] choice in self?.answer([item.id], choice) })
    }
    override func several(_ items: [ProtectionAsk]) -> AnyView { AnyView(ProtectionSeveralView(questions: self, chosen: items)) }
    override func row(_ item: ProtectionAsk) -> AnyView { AnyView(ProtectionQuestionRow(ask: item)) }

    func launchChain(_ ask: ProtectionAsk) -> LaunchChainReport {
        if let known = chains[ask.id] { return known }
        let report = chain(ask.event)
        chains[ask.id] = report
        return report
    }

    /// Answers each one still waiting: an Always answer may already have settled others of the same pattern.
    func answer(_ ids: [Int], _ choice: ProtectionMonitor.PromptAnswer) {
        for id in ids where protection.prompts.contains(where: { $0.id == id }) {
            protection.respond(id, choice)
        }
        tidy()
    }

    override func tidy() {
        super.tidy()
        let live = Set(protection.prompts.map(\.id))
        chains = chains.filter { live.contains($0.key) }
    }

    /// Each question waits only until its deadline (macOS gives Endpoint Security a few seconds), shown in the card or
    /// only in the list. One timer, for the next one due.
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

private struct ProtectionQuestionRow: View {
    let ask: ProtectionAsk

    var body: some View {
        let what = ask.area == .launches ? "wants to run" : (ask.event.target as NSString).lastPathComponent
        QuestionRow(icon: ProcessIcons.icon(ask.event.proc), who: ask.event.name, what: what) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text("\(max(0, Int(ask.deadline.timeIntervalSince(context.date).rounded(.up)))) s")
            }
        }
        .help(ask.event.target)
    }
}

/// Several chosen in the list: the four answers for all of them.
private struct ProtectionSeveralView: View {
    @ObservedObject var questions: ProtectionQuestions
    let chosen: [ProtectionAsk]

    var body: some View {
        let ids = chosen.map(\.id)
        let launches = chosen.allSatisfy { $0.area == .launches }, files = chosen.allSatisfy { $0.area == .files }
        let title = launches ? "\(chosen.count) launches" : files ? "\(chosen.count) protected files" : "\(chosen.count) questions"
        VStack(alignment: .leading, spacing: 0) {
            QuestionBanner(kind: files ? .file : .exec, title: title) { EmptyView() }
            VStack(alignment: .leading, spacing: 12) {
                Text(Set(chosen.map(\.event.name)).sorted().joined(separator: ", ")).font(.title3.weight(.semibold))
                Text(chosen.map { $0.area == .launches ? $0.event.target : ($0.event.target as NSString).lastPathComponent }
                        .joined(separator: ", "))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(4)
                Text("Always Block stops each one and marks its pattern Dangerous, Always Allow marks each Safe. "
                     + "Once decides only this time.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: DS.Space.m)
                QuestionAnswers(alwaysBlock: { questions.answer(ids, .block) },
                                blockOnce: { questions.answer(ids, .blockOnce) },
                                allowOnce: { questions.answer(ids, .allowOnce) },
                                alwaysAllow: { questions.answer(ids, .alwaysAllow) },
                                blockOnceIsCancel: true,
                                help: ("Stop each one, and mark its pattern Dangerous: it's stopped every time",
                                       "Stop these this time. Next time you're asked again",
                                       "Let these go on this time. Next time you're asked again",
                                       "Let each one go on, and mark its pattern Safe"))
            }
            .padding(.horizontal, 22).padding(.top, 4).padding(.bottom, 22)
        }
        .frame(minHeight: 340, alignment: .top)
    }
}
