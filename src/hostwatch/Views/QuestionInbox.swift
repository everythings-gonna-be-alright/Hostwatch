import AppKit
import SwiftUI

// Questions in one window, for the firewall and for Protection's launches and files alike, as a deck: one question
// in front, the edges of the others behind it, and a footer to step through them and to answer a program's together.
// A burst (npm install, a build, a script reading many files) used to open a window per question, then a list beside
// the card that doubled the window's width.

/// What a question window asks about. A subclass names the questions waiting now and draws a question's card: the
/// window, the deck and stepping through it are the same for every kind.
@MainActor class QuestionInbox<Item: Identifiable>: ObservableObject where Item.ID: Hashable {
    /// The question in front. Answered, the one after it takes its place.
    @Published private(set) var current: Item.ID?
    /// Where the front question was in the deck, so the next one comes forward when it's answered.
    private(set) var position = 0
    /// Several have waited since the window opened: the footer and the room for the deck's edges stay until it closes,
    /// and the front card's height never shrinks. Stepping to a shorter question, or the footer folding as the last
    /// but one was answered, moved the answers from under your pointer.
    @Published private(set) var stacked = false
    @Published var floor: CGFloat = 0
    /// The card's own height changed (Claude's advice streaming in, another question in front): the window follows it.
    var heightChanged: ((CGFloat) -> Void)?

    /// The questions to ask now, oldest first.
    var waiting: [Item] { [] }
    /// The program a question is about: its questions are answered together in the footer ("curl asks twice").
    func program(_ item: Item) -> String { "" }
    func who(_ item: Item) -> String { "" }
    /// What it asks, for the footer's "Next:" line.
    func title(_ item: Item) -> String { "" }
    /// Block Once or Allow Once for each of these still waiting.
    func answerOnce(_ ids: [Item.ID], allow: Bool) {}
    func card(_ item: Item) -> AnyView { AnyView(EmptyView()) }

    /// The question in front: the one you stepped to, else the one that took the answered one's place.
    static func shown(_ waiting: [Item], current: Item.ID?, position: Int) -> Item? {
        if let current, let hit = waiting.first(where: { $0.id == current }) { return hit }
        return waiting.isEmpty ? nil : waiting[min(max(0, position), waiting.count - 1)]
    }

    var shown: Item? { Self.shown(waiting, current: current, position: position) }

    /// Holds on to the front question, or the one that came forward when it was answered.
    func tidy() {
        let waiting = waiting
        if waiting.count > 1, !stacked { stacked = true }
        guard let front = Self.shown(waiting, current: current, position: position) else {
            if current != nil { current = nil }
            position = 0
            return
        }
        if current != front.id { current = front.id }
        position = waiting.firstIndex { $0.id == front.id } ?? 0
    }

    /// The previous or next question, round the deck.
    func step(_ by: Int) {
        let waiting = waiting
        guard waiting.count > 1, let front = shown, let i = waiting.firstIndex(where: { $0.id == front.id }) else { return }
        position = ((i + by) % waiting.count + waiting.count) % waiting.count
        current = waiting[position].id
    }

    /// The same program's waiting questions: a burst is usually one program doing a lot.
    func sameProgram(as item: Item, in waiting: [Item]) -> [Item] {
        waiting.filter { program($0) == program(item) }
    }

    /// Waiting questions one answer settles, in the footer: a program's ("curl asks 3 times"), or for Protection a
    /// folder's (ADR 0049). `folder` names the folder its Allow lets them into.
    struct Batch {
        var ids: [Item.ID]
        var words: String
        var block: String
        var allow: String
        var blockHelp = "Block every one of these. Next time you're asked again"
        var allowHelp = "Let every one of these go on. Next time you're asked again"
        var folder: String? = nil
    }

    func batch(for item: Item, in waiting: [Item]) -> Batch? {
        let same = sameProgram(as: item, in: waiting)
        guard same.count > 1 else { return nil }
        let n = same.count, who = who(item)
        return Batch(ids: same.map(\.id), words: n == 2 ? "\(who) asks twice" : "\(who) asks \(n) times",
                     block: n == 2 ? "Block Both Once" : "Block All \(n) Once",
                     allow: n == 2 ? "Allow Both Once" : "Allow All \(n) Once")
    }

    func answerBatch(_ batch: Batch, allow: Bool) { answerOnce(batch.ids, allow: allow) }

    /// The window closed: the next burst starts from its oldest question, at its own height.
    func reset() {
        current = nil
        position = 0
        stacked = false
        floor = 0
    }
}

// MARK: The window

/// One question window: a clear borderless window, the glass card inside it, the height following the card.
@MainActor final class QuestionInboxPanel<Item: Identifiable, Inbox: QuestionInbox<Item>> where Item.ID: Hashable {
    let questions: Inbox
    private(set) var panel: NSPanel?
    private var count = 0

    init(questions: Inbox) {
        self.questions = questions
    }

    /// After any change to the questions: show, update or close.
    func refresh() {
        questions.tidy()
        questions.objectWillChange.send()                    // the card and the footer follow the questions
        let waiting = questions.waiting
        defer { count = waiting.count }
        guard !waiting.isEmpty else { close(); return }
        guard let panel else { open(); return }
        if waiting.count > count { AlertSound.play("Tink") }
        fit(panel, to: measure())
    }

    private func open() {
        questions.reset()
        questions.tidy()
        let host = NSHostingController(rootView: QuestionInboxView<Item, Inbox>(questions: questions, live: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
            .hostwatchStyle())
        host.sizingOptions = []
        let p = QuestionPanel.window(host)
        let screen = QuestionPanel.screen()
        p.setFrame(QuestionPanel.frame(measure(), centre: NSPoint(x: screen.midX, y: screen.midY), in: screen), display: true)
        panel = p
        questions.heightChanged = { [weak self] h in
            DispatchQueue.main.async {
                guard let self, let p = self.panel else { return }
                self.fit(p, to: NSSize(width: p.frame.width, height: h + 2 * DS.floatingRoom))
            }
        }
        p.orderFrontRegardless()                     // not key: it takes no keystrokes until you click it (QuestionPanel.show)
        AlertSound.play("Tink")
    }

    private func close() {
        questions.heightChanged = nil
        panel?.orderOut(nil)
        panel = nil
        questions.reset()
    }

    /// The window's size: the content's own, with the glass's room around it.
    private func measure() -> NSSize {
        let s = NSHostingController(rootView: QuestionInboxView<Item, Inbox>(questions: questions).hostwatchStyle())
            .view.fittingSize
        return NSSize(width: s.width + 2 * DS.floatingRoom, height: s.height + 2 * DS.floatingRoom)
    }

    /// The centre stays put, like every question window's, and the window stays whole on the screen: a grown card
    /// went past the top and bottom, its answers out of reach.
    private func fit(_ p: NSPanel, to size: NSSize) {
        let f = p.frame
        guard abs(f.height - size.height) > 1 || abs(f.width - size.width) > 1 else { return }
        p.setFrame(QuestionPanel.frame(size, centre: NSPoint(x: f.midX, y: f.midY), in: QuestionPanel.screen()), display: true)
    }
}

// MARK: The view

/// The front question's card, and when more wait, the deck: their edges behind it and the footer (`stacked`).
struct QuestionInboxView<Item: Identifiable, Inbox: QuestionInbox<Item>>: View where Item.ID: Hashable {
    @ObservedObject var questions: Inbox
    /// In the window: the glass is drawn and its height reported. Measuring: the same layout.
    var live = false

    /// How far each card behind shows under the one in front.
    static var deckStep: CGFloat { 7 }

    var body: some View {
        let waiting = questions.waiting
        let deck = questions.stacked || waiting.count > 1
        let shape = RoundedRectangle(cornerRadius: QuestionPanel.corner, style: .continuous)
        let front = VStack(spacing: 0) {
            if let shown = Inbox.shown(waiting, current: questions.current, position: questions.position) {
                questions.card(shown)
                    .frame(minHeight: questions.floor, alignment: .top)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                        // Only grows while several wait (async: not during the view's own update).
                        guard live, deck, h > questions.floor + 0.5 else { return }
                        DispatchQueue.main.async { questions.floor = max(questions.floor, h) }
                    }
                if deck { QuestionDeckFooter<Item, Inbox>(questions: questions, shown: shown, waiting: waiting) }
            }
        }
        .frame(width: QuestionCard.width)
        .clipShape(shape)
        .glassEffect(.regular, in: shape)
        .background(alignment: .bottom) { if waiting.count > 1 { edges(waiting.count) } }
        .padding(.bottom, deck ? 2 * Self.deckStep : 0)
        .fixedSize(horizontal: false, vertical: true)                   // its own height: the window follows it
        if live {
            front
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { questions.heightChanged?($0) }
                .padding(DS.floatingRoom)
        } else {
            front
        }
    }

    /// The edges of the cards behind: one for a second question, two for more, each narrower and fainter, showing
    /// only below the front card (glass behind glass showed through it as a band).
    private func edges(_ count: Int) -> some View {
        let corner = QuestionPanel.corner
        return ZStack(alignment: .bottom) {
            ForEach(Array((1...(count > 2 ? 2 : 1)).reversed()), id: \.self) { depth in
                let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
                Color.clear
                    .glassEffect(.regular, in: shape)
                    .frame(height: 2 * corner)
                    .mask(alignment: .bottom) { Rectangle().frame(height: Self.deckStep) }
                    .opacity(depth == 1 ? 0.85 : 0.6)
                    .padding(.horizontal, CGFloat(depth) * 2 * corner)
                    .offset(y: CGFloat(depth) * Self.deckStep)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Under the front question: "1 of 3" with the arrows, the next one's question, and, when the same program asks
/// again, its questions answered together. Down to the last, "1 of 1".
private struct QuestionDeckFooter<Item: Identifiable, Inbox: QuestionInbox<Item>>: View where Item.ID: Hashable {
    @ObservedObject var questions: Inbox
    let shown: Item
    let waiting: [Item]

    var body: some View {
        let index = waiting.firstIndex { $0.id == shown.id } ?? 0
        let next = waiting.count > 1 ? waiting[(index + 1) % waiting.count] : nil
        let batch = questions.batch(for: shown, in: waiting)
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: DS.Space.m) {
                HStack(spacing: DS.Space.s) {
                    Button { questions.step(-1) } label: { Image(systemName: "chevron.left") }
                        .keyboardShortcut("[", modifiers: .command)
                        .help("The previous question (⌘[)")
                        .accessibilityLabel("Previous question")
                    Text("\(index + 1) of \(waiting.count)").font(.callout.monospacedDigit())
                    Button { questions.step(1) } label: { Image(systemName: "chevron.right") }
                        .keyboardShortcut("]", modifiers: .command)
                        .help("The next question (⌘])")
                        .accessibilityLabel("Next question")
                }
                .buttonBorderShape(.circle)
                .disabled(next == nil)
                .fixedSize()
                if let next {
                    Text("Next: \(questions.title(next))")
                        .font(.callout).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.tail)
                }
                Spacer(minLength: DS.Space.s)
                if let batch {
                    Text(batch.words)
                        .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        .layoutPriority(1)
                    Button(batch.block) { questions.answerBatch(batch, allow: false) }
                        .help(batch.blockHelp)
                        .fixedSize()
                    Button(batch.allow) { questions.answerBatch(batch, allow: true) }
                        .help(batch.allowHelp)
                        .fixedSize()
                } else {
                    // Its height kept: the footer shrank as the last of a program's was answered, and the answers
                    // above it moved.
                    Button("Allow Once") {}.hidden().accessibilityHidden(true)
                }
            }
            .buttonStyle(.glass)
            .padding(.horizontal, 22).padding(.vertical, DS.Space.m)
        }
    }
}
