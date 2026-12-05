import AppKit
import SwiftUI

// Questions in one window, for the firewall and for Protection's launches and files alike. One question: its card,
// nothing else. A second: the window grows on both sides, staying centred, and a list of every waiting question slides
// in beside the card at its height. It stays until the last is answered, so the buttons never move. A burst (npm
// install, a build, a script reading many files) used to open a window per question, or one after another.

/// What a question window asks about. A subclass names the questions waiting now and draws their card, list row and
/// "several chosen" view: the window, the list, the selection and the motion are the same for every kind.
@MainActor class QuestionInbox<Item: Identifiable>: ObservableObject where Item.ID: Hashable {
    /// Chosen in the list: one opens its card, several are answered together.
    @Published var selection: Set<Item.ID> = []
    /// The list is in the window. Once in, it stays until the window closes.
    @Published var showList = false
    /// The clear window's width. The card is laid out at this width and draws its glass inside it: the window's own
    /// alignment isn't animated, and a panel aligned by it jumped when the list moved.
    @Published var room: CGFloat = QuestionCard.width
    /// The card's own height changed (Claude's advice streaming in): the window follows it.
    var heightChanged: ((CGFloat) -> Void)?

    /// The questions to ask now, oldest first.
    var waiting: [Item] { [] }
    /// The program a question is about: its questions are answered together under the card ("All 5 from curl").
    func program(_ item: Item) -> String { "" }
    func who(_ item: Item) -> String { "" }
    func icon(_ item: Item) -> NSImage { NSImage() }
    /// Block Once or Allow Once for each of these still waiting.
    func answerOnce(_ ids: [Item.ID], allow: Bool) {}
    func card(_ item: Item) -> AnyView { AnyView(EmptyView()) }
    func several(_ items: [Item]) -> AnyView { AnyView(EmptyView()) }
    func row(_ item: Item) -> AnyView { AnyView(EmptyView()) }

    /// Forgets the choice of questions already answered.
    func tidy() {
        let live = Set(waiting.map(\.id))
        if !selection.isSubset(of: live) { selection.formIntersection(live) }
    }

    /// The card's question: the one chosen in the list, else the oldest.
    static func shown(_ waiting: [Item], selection: Set<Item.ID>) -> Item? {
        waiting.first { selection.contains($0.id) } ?? waiting.first
    }

    /// The same program's waiting questions, the shown one first: a burst is usually one program doing a lot.
    func sameProgram(as item: Item, in waiting: [Item]) -> [Item] {
        waiting.filter { program($0) == program(item) }
    }
}

// MARK: The window

/// One question window. The motion is SwiftUI's alone: the glass card grows inside a clear window that is made big
/// enough just before (invisibly, the new area is clear). Animating the window's frame instead left the glass a frame
/// behind: square corners and content jumping.
@MainActor final class QuestionInboxPanel<Item: Identifiable, Inbox: QuestionInbox<Item>> where Item.ID: Hashable {
    let questions: Inbox
    private(set) var panel: NSPanel?
    /// While the list comes in the window keeps its size: questions arriving meanwhile wait for the motion to end.
    private var moving = false
    private var count = 0
    static var motion: Animation { .smooth(duration: 0.42) }

    init(questions: Inbox) {
        self.questions = questions
    }

    /// After any change to the questions: show, grow or close. Once the list is in, it stays until the window closes:
    /// folding it as the last but one was answered moved the buttons from under your pointer.
    func refresh() {
        questions.tidy()
        questions.objectWillChange.send()                    // the list and the card follow the questions
        let waiting = questions.waiting
        defer { count = waiting.count }
        guard !waiting.isEmpty else { close(); return }
        guard let panel else { open(); return }
        if waiting.count > count { AlertSound.play("Tink") }
        guard !moving else { return }
        let inbox = waiting.count > 1
        if inbox || questions.showList, questions.selection.isEmpty, let first = waiting.first {
            questions.selection = [first.id]
        }
        if inbox && !questions.showList {
            resize(panel, to: measure(list: true))
            moving = true
            DispatchQueue.main.async { [weak self] in
                withAnimation(Self.motion) { self?.questions.showList = true } completion: { [weak self] in
                    self?.moving = false
                    self?.refresh()                              // anything that came meanwhile
                }
            }
        } else {
            resize(panel, to: measure())                         // another question shown: its card's own height
        }
    }

    private func open() {
        questions.showList = false
        questions.selection = []
        let host = NSHostingController(rootView: QuestionInboxView<Item, Inbox>(questions: questions, live: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
            .hostwatchStyle())
        host.sizingOptions = []
        let p = QuestionPanel.window(host)
        let size = measure()
        questions.room = size.width - 2 * DS.floatingRoom
        let screen = QuestionPanel.screen()
        p.setFrame(QuestionPanel.frame(size, centre: NSPoint(x: screen.midX, y: screen.midY), in: screen), display: true)
        panel = p
        questions.heightChanged = { [weak self] h in DispatchQueue.main.async { self?.fit(height: h) } }
        p.orderFrontRegardless()                     // not key: it takes no keystrokes until you click it (QuestionPanel.show)
        AlertSound.play("Tink")
        if questions.waiting.count > 1 { DispatchQueue.main.async { [weak self] in self?.refresh() } }
    }

    private func close() {
        questions.heightChanged = nil
        panel?.orderOut(nil)
        panel = nil
        moving = false
        questions.showList = false
        questions.selection = []
    }

    /// The window's size: the content's own, with the list or without, and the glass's room around it.
    private func measure(list: Bool? = nil) -> NSSize {
        let s = NSHostingController(rootView: QuestionInboxView<Item, Inbox>(questions: questions, list: list).hostwatchStyle())
            .view.fittingSize
        return NSSize(width: s.width + 2 * DS.floatingRoom, height: s.height + 2 * DS.floatingRoom)
    }

    /// The centre stays put, like every question window's: the card and the list are centred in it, so changing the
    /// window moves nothing you can see, and the glass slides to keep the whole centred as the list comes in.
    private func resize(_ p: NSPanel, to size: NSSize) {
        let f = p.frame
        guard f.size != size else { return }
        questions.room = size.width - 2 * DS.floatingRoom
        p.setFrame(QuestionPanel.frame(size, centre: NSPoint(x: f.midX, y: f.midY), in: QuestionPanel.screen()), display: true)
    }

    /// The card grew or shrank by itself (Claude's advice coming in): the window takes its height, on screen. The
    /// window used to keep its size, and the grown card was cut at both ends, its answers out of view.
    private func fit(height: CGFloat) {
        guard let p = panel, !moving else { return }
        let size = NSSize(width: p.frame.width, height: height + 2 * DS.floatingRoom)
        guard abs(p.frame.height - size.height) > 1 else { return }
        p.setFrame(QuestionPanel.frame(size, centre: NSPoint(x: p.frame.midX, y: p.frame.midY), in: QuestionPanel.screen()), display: true)
    }
}

// MARK: The view

/// The shown question's card, and beside it, when more are waiting, the list of them.
struct QuestionInboxView<Item: Identifiable, Inbox: QuestionInbox<Item>>: View where Item.ID: Hashable {
    @ObservedObject var questions: Inbox
    /// Measuring: the size with the list or without, whatever the window shows now.
    var list: Bool?
    /// In the window: the glass is drawn here, inside a frame as wide as the window.
    var live = false

    static var listWidth: CGFloat { 340 }

    var body: some View {
        if live {
            let shape = RoundedRectangle(cornerRadius: QuestionPanel.corner, style: .continuous)
            panel
                .clipShape(shape)
                .glassEffect(.regular, in: shape)
                .fixedSize(horizontal: false, vertical: true)        // its own height: the window follows it
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { questions.heightChanged?($0) }
                .frame(width: questions.room, alignment: .top)       // centred, as the window is on screen
                .padding(DS.floatingRoom)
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
                    QuestionInboxList<Item, Inbox>(questions: questions, waiting: waiting)
                        .frame(width: Self.listWidth)
                        .frame(maxHeight: .infinity)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
    }

    @ViewBuilder private func card(_ waiting: [Item], _ chosen: [Item], _ showList: Bool) -> some View {
        if chosen.count > 1 {
            questions.several(chosen)
        } else if let shown = Inbox.shown(waiting, selection: questions.selection) {
            VStack(spacing: 0) {
                questions.card(shown)
                if showList { QuestionSameProgram<Item, Inbox>(questions: questions, shown: shown, waiting: waiting) }
            }
        }
    }
}

/// Every waiting question, oldest first. Shift or Command click chooses several.
private struct QuestionInboxList<Item: Identifiable, Inbox: QuestionInbox<Item>>: View where Item.ID: Hashable {
    @ObservedObject var questions: Inbox
    let waiting: [Item]

    var body: some View {
        // The rule beside the card is a Divider in an HStack: alone (an overlay) a Divider is horizontal, and drew a line
        // across the middle of the list.
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: DS.Space.hairline) {
                    Text("\(waiting.count) waiting").font(.headline)
                    Text("⇧ or ⌘ click to answer several").font(.caption).foregroundStyle(.secondary)
                }
                .padding(14)
                List(waiting, selection: $questions.selection) { item in
                    questions.row(item).tag(item.id)
                }
                .scrollContentBackground(.hidden)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.insetFill)
            Divider()
        }
    }
}

/// A list row's shape, shared: the program's icon and name, what it's about, and the time on the right.
struct QuestionRow<Trailing: View>: View {
    let icon: NSImage
    let who: String
    let what: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Image(nsImage: icon).resizable().frame(width: 16, height: 16).accessibilityHidden(true)
            Text(who).font(.callout.weight(.semibold)).lineLimit(1)
            Text(what)
                .font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: DS.Space.xs)
            trailing.font(.caption.monospacedDigit()).foregroundStyle(.orange)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The rest from the same program, answered together.
private struct QuestionSameProgram<Item: Identifiable, Inbox: QuestionInbox<Item>>: View where Item.ID: Hashable {
    @ObservedObject var questions: Inbox
    let shown: Item
    let waiting: [Item]

    var body: some View {
        let same = questions.sameProgram(as: shown, in: waiting)
        if same.count > 1 {
            Divider()
            HStack(spacing: DS.Space.s) {
                Image(nsImage: questions.icon(shown)).resizable().frame(width: 22, height: 22)
                    .accessibilityHidden(true)
                Text("All \(same.count) from \(questions.who(shown))").font(.callout.weight(.semibold))
                Spacer()
                Button("Block All Once") { questions.answerOnce(same.map(\.id), allow: false) }
                    .help("Block all of these. Next time you're asked again")
                Button("Allow All Once") { questions.answerOnce(same.map(\.id), allow: true) }
                    .help("Let all of these go on. Next time you're asked again")
            }
            .buttonStyle(.glass)
            .padding(.horizontal, 22).padding(.vertical, 14)
        }
    }
}
