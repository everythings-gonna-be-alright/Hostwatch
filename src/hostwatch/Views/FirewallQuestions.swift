import AppKit
import SwiftUI

// The firewall's questions in one window. One question: today's card, nothing else. A second: the window grows on both
// sides, staying centred, and a list of every waiting question slides in beside the card at its height. Back to one: the
// list folds away. A burst (npm install, a build) used to open a window per question, ten at a time.

/// What the question window shows: the questions it may ask now, the one open, the list's selection.
@MainActor final class FirewallQuestions: ObservableObject {
    let firewall: FirewallMonitor
    /// Programs whose launch you're being asked about: their connections wait for that answer.
    @Published var held: Set<Int> = []
    /// Chosen in the list: one opens its card, several are answered together.
    @Published var selection: Set<UUID> = []
    /// The list is in the window. It stays while it folds, so it can be seen going.
    @Published var showList = false
    /// The clear window's width. The card is laid out at this width and draws its glass inside it: the window's own
    /// alignment isn't animated, and a panel aligned by it jumped when the list folded.
    @Published var room: CGFloat = QuestionCard.width
    /// Who started a program, worked out once per question (it reads the history).
    var chain: (ActivityEvent) -> LaunchChainReport? = { _ in nil }
    private var chains: [UUID: LaunchChainReport] = [:]

    init(firewall: FirewallMonitor) {
        self.firewall = firewall
    }

    /// Oldest first, as they came.
    var waiting: [FirewallPrompt] { Self.waiting(firewall.prompts, held: held) }

    static func waiting(_ prompts: [FirewallPrompt], held: Set<Int>) -> [FirewallPrompt] {
        prompts.filter { !held.contains($0.event.pid) }
    }

    /// The card's question: the one chosen in the list, else the oldest.
    static func shown(_ waiting: [FirewallPrompt], selection: Set<UUID>) -> FirewallPrompt? {
        waiting.first { selection.contains($0.id) } ?? waiting.first
    }

    /// The same program's waiting connections, the shown one first: a burst is usually one program fetching a lot.
    static func sameProgram(as prompt: FirewallPrompt, in waiting: [FirewallPrompt]) -> [FirewallPrompt] {
        waiting.filter { $0.event.proc == prompt.event.proc }
    }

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
    func tidy() {
        let live = Set(firewall.prompts.map(\.id))
        if !selection.isSubset(of: live) { selection.formIntersection(live) }
        chains = chains.filter { live.contains($0.key) }
    }
}

// MARK: The window

/// One question window for the firewall. The motion is SwiftUI's alone: the glass card grows inside a clear window that
/// is made big enough just before (invisibly, the new area is clear) and trimmed after a fold. Animating the window's
/// frame instead left the glass a frame behind: square corners and content jumping.
@MainActor final class FirewallQuestionsPanel {
    let questions: FirewallQuestions
    private(set) var panel: NSPanel?
    /// While the list comes or goes the window keeps its size: each answered question sends its own update, and a late
    /// one saw the list gone and trimmed the window mid-fold.
    private var moving = false
    private var count = 0
    static let motion = Animation.smooth(duration: 0.42)

    init(questions: FirewallQuestions) {
        self.questions = questions
    }

    /// After any change to the questions or to what's held: show, grow, fold or close.
    func refresh() {
        questions.tidy()
        let waiting = questions.waiting
        defer { count = waiting.count }
        guard !waiting.isEmpty else { close(); return }
        guard let panel else { open(); return }
        if waiting.count > count { NSSound(named: "Tink")?.play() }
        guard !moving else { return }
        let inbox = waiting.count > 1
        if inbox, questions.selection.isEmpty, let first = waiting.first { questions.selection = [first.id] }
        if inbox && !questions.showList {
            resize(panel, to: measure(list: true))
            moving = true
            DispatchQueue.main.async { [weak self] in
                withAnimation(Self.motion) { self?.questions.showList = true } completion: { [weak self] in
                    self?.moving = false
                    self?.refresh()                              // anything that came meanwhile
                }
            }
        } else if !inbox && questions.showList {
            moving = true
            // On the next turn: in the same update as the answered questions leaving, only part of it animated.
            DispatchQueue.main.async { [weak self] in
                withAnimation(Self.motion) { self?.questions.showList = false } completion: { [weak self] in
                    guard let self else { return }
                    self.moving = false
                    if let panel = self.panel { self.resize(panel, to: self.measure()) }
                    self.refresh()
                }
            }
        } else {
            resize(panel, to: measure())                         // another question shown: its card's own height
        }
    }

    private func open() {
        questions.showList = false
        questions.selection = []
        let host = NSHostingController(rootView: FirewallQuestionsView(questions: questions, live: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
            .hostwatchStyle())
        host.sizingOptions = []
        let p = QuestionPanel.window(host)
        let size = measure()
        questions.room = size.width
        let mouse = NSEvent.mouseLocation
        let screen = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .zero
        p.setFrame(NSRect(x: (screen.midX - size.width / 2).rounded(), y: (screen.midY - size.height / 2).rounded(),
                          width: size.width, height: size.height), display: true)
        panel = p
        p.orderFrontRegardless()                     // not key: it takes no keystrokes until you click it (QuestionPanel.show)
        NSSound(named: "Tink")?.play()
        if questions.waiting.count > 1 { DispatchQueue.main.async { [weak self] in self?.refresh() } }
    }

    private func close() {
        panel?.orderOut(nil)
        panel = nil
        moving = false
        questions.showList = false
        questions.selection = []
    }

    /// The content's own size, with the list or without.
    private func measure(list: Bool? = nil) -> NSSize {
        NSHostingController(rootView: FirewallQuestionsView(questions: questions, list: list).hostwatchStyle()).view.fittingSize
    }

    /// The centre stays put, like every question window's: the card and the list are centred in it, so changing the
    /// window moves nothing you can see, and the glass slides to keep the whole centred as the list comes or goes.
    private func resize(_ p: NSPanel, to size: NSSize) {
        let f = p.frame
        guard f.size != size else { return }
        questions.room = size.width
        p.setFrame(NSRect(x: (f.midX - size.width / 2).rounded(), y: (f.midY - size.height / 2).rounded(),
                          width: size.width, height: size.height), display: true)
        DispatchQueue.main.async { p.invalidateShadow() }    // the clear window's shadow follows the card's new size
    }
}

// MARK: The view

/// Today's firewall card, and beside it, when more are waiting, the list of them.
struct FirewallQuestionsView: View {
    @ObservedObject var questions: FirewallQuestions
    @ObservedObject var firewall: FirewallMonitor
    /// Measuring: the size with the list or without, whatever the window shows now.
    var list: Bool?
    /// In the window: the glass is drawn here, inside a frame as wide as the window.
    var live: Bool

    static let listWidth: CGFloat = 340

    init(questions: FirewallQuestions, list: Bool? = nil, live: Bool = false) {
        self.questions = questions
        self.firewall = questions.firewall
        self.list = list
        self.live = live
    }

    var body: some View {
        if live {
            let shape = RoundedRectangle(cornerRadius: QuestionPanel.corner, style: .continuous)
            panel
                .clipShape(shape)
                .glassEffect(.regular, in: shape)
                .frame(width: questions.room, alignment: .top)       // centred, as the window is on screen
        } else {
            panel
        }
    }

    private var panel: some View {
        let waiting = questions.waiting
        let showList = list ?? questions.showList
        let chosen = waiting.filter { questions.selection.contains($0.id) }
        return card(waiting, chosen, showList)
            .frame(width: QuestionCard.width)
            // An animated width with the card at its trailing edge: the glass and the card move together.
            .frame(width: QuestionCard.width + (showList ? Self.listWidth : 0), alignment: .trailing)
            // The list takes the card's height: one question's window is exactly the card, the list never sizes it.
            .background(alignment: .leading) {
                if showList {
                    FirewallQuestionList(questions: questions, waiting: waiting)
                        .frame(width: Self.listWidth)
                        .frame(maxHeight: .infinity)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
    }

    @ViewBuilder private func card(_ waiting: [FirewallPrompt], _ chosen: [FirewallPrompt], _ showList: Bool) -> some View {
        if chosen.count > 1 {
            FirewallSeveralView(questions: questions, chosen: chosen)
        } else if let shown = FirewallQuestions.shown(waiting, selection: questions.selection) {
            VStack(spacing: 0) {
                FirewallPromptView(firewall: firewall, id: shown.id, chain: questions.launchChain(shown))
                if showList { FirewallSameProgram(questions: questions, shown: shown, waiting: waiting) }
            }
        }
    }
}

/// Every waiting question, oldest first. Shift or Command click chooses several.
private struct FirewallQuestionList: View {
    @ObservedObject var questions: FirewallQuestions
    let waiting: [FirewallPrompt]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: DS.Space.hairline) {
                Text("\(waiting.count) waiting").font(.headline)
                Text("⇧ or ⌘ click to answer several").font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
            List(waiting, selection: $questions.selection) { prompt in
                FirewallQuestionRow(prompt: prompt).tag(prompt.id)
            }
            .scrollContentBackground(.hidden)
        }
        .background(DS.insetFill)
        .overlay(alignment: .trailing) { Divider() }
    }
}

private struct FirewallQuestionRow: View {
    let prompt: FirewallPrompt

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Image(nsImage: ProcessIcons.icon(prompt.event.proc)).resizable().frame(width: 16, height: 16)
                .accessibilityHidden(true)
            Text(prompt.who).font(.callout.weight(.semibold)).lineLimit(1)
            Text("\(prompt.destination):\(prompt.event.remotePort)")
                .font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: DS.Space.xs)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(FirewallPromptView.waited(context.date.timeIntervalSince(prompt.since)))
                    .font(.caption.monospacedDigit()).foregroundStyle(.orange)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The rest from the same program, answered together.
private struct FirewallSameProgram: View {
    @ObservedObject var questions: FirewallQuestions
    let shown: FirewallPrompt
    let waiting: [FirewallPrompt]

    var body: some View {
        let same = FirewallQuestions.sameProgram(as: shown, in: waiting)
        if same.count > 1 {
            Divider()
            HStack(spacing: DS.Space.s) {
                Image(nsImage: ProcessIcons.icon(shown.event.proc)).resizable().frame(width: 22, height: 22)
                    .accessibilityHidden(true)
                Text("All \(same.count) from \(shown.who)").font(.callout.weight(.semibold))
                Spacer()
                Button("Block All Once") { questions.answer(same.map(\.id), allow: false, once: true) }
                    .help("Block these connections. Next time you're asked again")
                Button("Allow All Once") { questions.answer(same.map(\.id), allow: true, once: true) }
                    .help("Let these connections through. Next time you're asked again")
            }
            .buttonStyle(.glass)
            .padding(.horizontal, 22).padding(.vertical, 14)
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
                Text("Always Block blocks each program → destination from now on, Always Allow allows each pattern. "
                     + "Once decides only these connections.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: DS.Space.m)
                QuestionAnswers(alwaysBlock: { questions.answer(ids, allow: false, once: false) },
                                blockOnce: { questions.answer(ids, allow: false, once: true) },
                                allowOnce: { questions.answer(ids, allow: true, once: true) },
                                alwaysAllow: { questions.answer(ids, allow: true, once: false) },
                                blockOnceIsCancel: true,
                                help: ("Block each one's destination for its program from now on",
                                       "Block these connections. Next time you're asked again",
                                       "Let these connections through. Next time you're asked again",
                                       "Allow each one, and every connection of its pattern from now on"))
            }
            .padding(.horizontal, 22).padding(.top, 4).padding(.bottom, 22)
        }
        .frame(minHeight: 340, alignment: .top)
    }
}
