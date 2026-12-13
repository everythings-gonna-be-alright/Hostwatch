import AppKit
import SwiftUI

/// Holds unsaved text being typed (avoids @State, which needs SwiftUI macro plugins).
final class EditorDraft: ObservableObject {
    @Published var text = ""
}

/// Read or write as an icon instead of "r" / "w": an eye for reading, a pencil for writing, both for both.
struct FileModeIcon: View {
    let mode: String

    private var writes: Bool { mode.contains("w") }
    private var reads: Bool { mode.contains("r") || !writes }

    /// "Read and write", "Write" or "Read", for tooltips.
    static func title(_ mode: String) -> String {
        let writes = mode.contains("w"), reads = mode.contains("r") || !writes
        return reads && writes ? "Read and write" : writes ? "Write" : "Read"
    }

    var body: some View {
        Image(systemName: reads && writes ? "square.and.pencil" : writes ? "pencil" : "eye")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(writes ? Color.orange : Color.secondary)
            .frame(width: 14)
            .help(Self.title(mode))
            .accessibilityLabel(Self.title(mode))
    }
}

/// TCP or UDP as a small tag instead of a word in the text.
struct ProtocolTag: View {
    let proto: String

    var body: some View {
        let udp = proto.uppercased().hasPrefix("UDP")
        Text(proto.uppercased())
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(udp ? Color.teal : Color.blue)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Capsule().fill((udp ? Color.teal : Color.blue).opacity(0.14)))
            .overlay(Capsule().strokeBorder((udp ? Color.teal : Color.blue).opacity(0.35), lineWidth: 0.5))
            .help(udp ? "UDP: connectionless (DNS, QUIC, streaming…)" : "TCP connection")
            .accessibilityLabel(proto)
    }
}

/// "⛔ KNOWN BAD" on a row whose connection or program is on a threat list.
/// The Status column for an event on a threat list: same shape as `StatusPill`, red.
struct KnownBadPill: View {
    var body: some View {
        Label {
            Text("Known bad").foregroundStyle(.primary)
        } icon: {
            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        }
        .font(.system(size: 11, weight: .semibold))
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.red.opacity(0.16)))
        .overlay(Capsule().strokeBorder(Color.red.opacity(0.45), lineWidth: 0.5))
        .lineLimit(1)
        .fixedSize()
        .accessibilityLabel("Known bad")
    }
}

struct KnownBadTag: View {
    let detail: String

    var body: some View {
        Label("KNOWN BAD", systemImage: "xmark.octagon.fill")
            .labelStyle(.titleAndIcon)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Capsule().fill(Color.red))
            .help(detail)
            .accessibilityLabel("Known bad: \(detail)")
    }
}

/// "Classify with AI": every New pattern, in batches, with progress. A popover says how many, which AI and
/// roughly what it costs, and whether to apply the verdicts or keep them as suggestions.
struct ClassifyAllButton: View {
    @ObservedObject var classifier: PatternClassifier
    @ObservedObject var signatures: SignatureStore
    /// The patterns the list shows (its filter and search): Classify with AI takes only those.
    var shown: (() -> Set<String>)? = nil
    /// The selected rows' patterns: when you selected some, Classify with AI takes those instead of the whole list.
    var selected: (() -> Set<String>)? = nil
    /// Nothing selected: selects every row the list shows, so the screen shows what is being classified.
    var selectShown: (() -> Void)? = nil
    /// The tab is in front: only then does the live list open by itself (hidden tabs stay alive).
    var active = true
    @StateObject private var ui = ClassifyAllState()

    var body: some View {
        Group {
            if let run = classifier.bulk {
                // As wide as the idle buttons, near enough: a wider row ran under Pattern Composer and cut Cancel off.
                HStack(spacing: 6) {
                    ClassifyListButton(help: "Which patterns are being classified, live") { ui.live.toggle() }
                    HStack(spacing: DS.Space.s) {
                        ProgressView(value: Double(run.done), total: Double(max(run.total, 1))).frame(width: 64)
                        Text("\(run.done.formatted()) of \(run.total.formatted())").font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary).lineLimit(1)
                    }
                    .help("Classifying with AI")
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Classifying \(run.done.formatted()) of \(run.total.formatted())")
                    Button("Cancel") { classifier.cancelAll() }.buttonStyle(CapsuleActionStyle())
                        .help("Stop classifying. What was decided so far stays")
                }
                .fixedSize()
            } else {
                HStack(spacing: 6) {
                    LastRunButton(live: classifier.live) { ui.live = true }
                    AIGlowButton(title: "Classify with AI") { ui.show = true }
                        .disabled(classifier.running)
                        .help("Ask AI about every New pattern")
                        .popover(isPresented: $ui.show, arrowEdge: .bottom) { confirm }
                }
            }
        }
        // On the whole control: it stays open when the button turns into the progress bar and back.
        .popover(isPresented: $ui.live, arrowEdge: .bottom) {
            ClassifyLiveView(live: classifier.live, classifier: classifier)
        }
        // A run started (here or from a right-click menu): you see it work.
        .onChange(of: classifier.bulk != nil) { _, started in
            if started, active, !ui.show { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { ui.live = classifier.bulk != nil } }
        }
    }

    private var confirm: some View {
        let _ = signatures.revision
        let picked = selected?() ?? []
        let scope = picked.isEmpty ? shown?() : picked
        let count = scope.map { classifier.undecided(in: $0) } ?? classifier.classifiable.count
        let place = picked.isEmpty ? "in this list" : "you selected"
        let batches = (count + classifier.batchSize - 1) / classifier.batchSize
        let engine = classifier.engine
        return VStack(alignment: .leading, spacing: 12) {
            Text("Classify \(count.formatted()) new pattern\(count == 1 ? "" : "s")\(scope == nil ? "" : " " + place) with AI")
                .font(.headline)
            if scope != nil {
                Text(picked.isEmpty ? "Everything the list shows now, with its filter and search: those rows get selected. Select rows first to classify just those."
                     : "Only the New patterns of the rows you selected. Clear the selection to take the whole list.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Label(engine.title, systemImage: engine == .onDevice ? "lock.laptopcomputer" : "sparkles")
                .font(.callout)
            Text(engine == .onDevice ? "Free and private: nothing leaves this Mac. What it can't settle stays New."
                 : engine == .claude ? "About $\(String(format: "%.2f", Double(batches) * 0.03)) with Claude (\(batches) batches of \(classifier.batchSize)). Pattern summaries are sent, secrets masked."
                 : "On-device first (free, private); only what it can't settle goes to Claude, at most about $\(String(format: "%.2f", Double(batches) * 0.03)).")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker("", selection: $ui.apply) {
                Text("Apply the verdicts").tag(true)
                Text("Suggest only, I’ll decide in Patterns ▸ Needs You").tag(false)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            Text(ui.apply ? "Never Safe for high-risk patterns, python, bash and the like: those stay for you."
                 : "You accept them in Patterns ▸ Needs You.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Engine: Settings ▸ Models").font(.caption).foregroundStyle(.tertiary)
                Spacer()
                Button("Cancel") { ui.show = false }.keyboardShortcut(.cancelAction)
                Button("Classify") {
                    ui.show = false
                    if picked.isEmpty { selectShown?() }
                    classifier.classifyAll(apply: ui.apply, only: scope)
                    // You asked to see it: the live list opens once the confirmation has closed.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { ui.live = classifier.bulk != nil }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(count == 0)
            }
        }
        .padding(16)
        .frame(width: 380)
    }
}

final class ClassifyAllState: ObservableObject {
    @Published var show = false
    @Published var live = false
    @Published var apply = true
}

/// The Time Travel list's derived rows, kept between renders. Not observed: SwiftUI re-renders the window for
/// the playhead, hover and progress many times a second, and re-filtering ~20,000 events each time was the lag.
final class TravelRowsCache: ObservableObject {
    struct Key: Equatable {
        var revision: Int
        var showingSearch: Bool
        var kinds: Set<EventKind>
        var filter: SignatureFilter
        var search: String
        var only: Set<Int>?
        var exclusions: String
        var signatures: Int
        var order: [KeyPathComparator<EventItem>]
        var grouping = EventGrouping.none
        var sessions = 0            // a stamp of the sessions the grouping used
    }

    struct Result {
        var rows: [EventItem] = []
        var counts: [SignatureFilter: Int] = [:]
        /// Counts up each time the rows are rebuilt: the AppKit list reloads only then.
        var version = 0
    }

    private var key: Key?
    private var cached = Result()
    private var builds = 0

    func result(for key: Key, _ make: () -> Result) -> Result {
        result(for: key) { _, _ in make() }
    }

    /// `make` also gets the previous rows and their key, to reuse what a new batch didn't change.
    func result(for key: Key, _ make: (Result?, Key?) -> Result) -> Result {
        if key != self.key {
            builds += 1
            let previous = self.key == nil ? nil : cached
            cached = make(previous, self.key)
            cached.version = builds
            self.key = key
        }
        return cached
    }
}

/// Which group rows are folded. Groups open when shown (a grouping you chose is there to be read, not unfolded
/// one by one); a group you fold stays folded while the window lives.
@MainActor final class GroupExpansion: ObservableObject {
    @Published private var closed: Set<AnyHashable> = []

    func isOpen(_ id: some Hashable) -> Binding<Bool> {
        let key = AnyHashable(id)
        return Binding(get: { !self.closed.contains(key) },
                       set: { open in if open { self.closed.remove(key) } else { self.closed.insert(key) } })
    }
}

/// A group row's heading. It is drawn in the outline column and left to run over the empty cells beside it, on a
/// tinted band the width of the table: a SwiftUI Table has no row background of its own, and a group should read
/// as a section heading, not as one more row.
struct GroupHeader: View {
    let title: String
    var facts = ""
    var agent: CodingAgent?
    /// A program group's icon (By Process), when there is no agent.
    var icon: NSImage?
    var dimmed = false

    var body: some View {
        HStack(spacing: 8) {
            if let agent {
                AgentBadge(agent: agent, size: 16)
            } else if let icon {
                Image(nsImage: icon).resizable().frame(width: 16, height: 16)
            } else {
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.quaternary).frame(width: 16, height: 16)
            }
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(dimmed ? .secondary : .primary)
            if !facts.isEmpty { Text(facts).font(.system(size: 12)).foregroundStyle(.secondary) }
        }
        .fixedSize()
        .padding(.leading, 2)
    }
}

/// Draws the rows of a SwiftUI Table the way the Events list draws its own: a rounded zebra stripe on every other
/// row, nothing below the last row, and a group row's band (SwiftUI content laid across the whole row, past the
/// disclosure triangle, no colour of its own). SwiftUI's Table can't be told any of this, but AppKit's row view is there
/// behind it. Every row carries one (groups with content, the rest without) because AppKit reuses row views.
struct RowBand: NSViewRepresentable {
    var content: AnyView?
    /// The assistant points at this row.
    var lit = false

    static let groundID = NSUserInterfaceItemIdentifier("rowbandground")

    /// The lists' ground: the table colour, see-through enough that the card around a list shows. Resolved per
    /// appearance on every draw: `controlBackgroundColor.withAlphaComponent` kept the look it was made in, so a list
    /// made in Dark Mode stayed dark grey in light. Light is the more solid sheet, for contrast with the page.
    static let ground = NSColor(name: NSColor.Name("hostwatch.list.ground")) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 0.118, alpha: 0.55) : NSColor(white: 1, alpha: 0.78)
    }

    /// The Events list's ground (AppKit's table background), behind a SwiftUI table that draws none of its own.
    final class GroundView: NSView {
        override func draw(_ dirtyRect: NSRect) { RowBand.ground.setFill(); dirtyRect.fill() }
    }

    /// The ground under the whole scroll view, once: the room kept for the ask bar and a swipe's overscroll lie past
    /// the table's frame, and a ground drawn only by the table ended there in a seam.
    static func groundUnder(_ scroll: NSScrollView) {
        guard !scroll.subviews.contains(where: { $0.identifier == groundID }) else { return }
        let ground = GroundView(frame: scroll.bounds)
        ground.identifier = groundID
        ground.autoresizingMask = [.width, .height]
        scroll.addSubview(ground, positioned: .below, relativeTo: scroll.contentView)
    }

    /// The band's outline: inset and rounded the way the inset table style draws its alternating rows.
    static func shape(in bounds: NSRect) -> NSBezierPath {
        NSBezierPath(roundedRect: bounds.insetBy(dx: 10, dy: 0), xRadius: 5, yRadius: 5)
    }

    func makeNSView(context: Context) -> BandView { BandView() }
    func updateNSView(_ view: BandView, context: Context) { view.content = content; view.lit = lit; view.apply() }

    final class BandView: NSView {
        var content: AnyView?
        var lit = false
        private static let lightID = NSUserInterfaceItemIdentifier("rowspotlight")
        private var trailing: NSLayoutConstraint?
        private static let bandID = NSUserInterfaceItemIdentifier("rowband")
        private static let tintID = NSUserInterfaceItemIdentifier("rowbandtint")

        /// A stripe or a band, drawn (not layered) so it follows the appearance. Which one is decided as it draws:
        /// when the cell is attached the row has no index yet.
        final class TintView: NSView {
            /// The stripe depends on the row's place in the table. A sorted list (Running Now, every 3 s) moves row
            /// views to other places without touching their cells, so the stripe is redrawn whenever its row moves:
            /// otherwise the old stripes stayed and the zebra no longer matched the rows.
            weak var row: NSTableRowView? {
                didSet {
                    guard row !== oldValue else { return }
                    if let moved { NotificationCenter.default.removeObserver(moved) }
                    moved = nil
                    guard let row else { return }
                    row.postsFrameChangedNotifications = true
                    moved = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: row,
                                                                   queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated { self?.needsDisplay = true }
                    }
                }
            }
            weak var table: NSTableView?
            var isBand = false { didSet { needsDisplay = true } }
            private var moved: NSObjectProtocol?

            isolated deinit { if let moved { NotificationCenter.default.removeObserver(moved) } }   // a view: on the main thread

            override func draw(_ dirtyRect: NSRect) {
                // SwiftUI re-clears the table's background on every update, which leaves the window's lighter
                // material under the rows: the Events list's ground is put back as the rows draw.
                if let scroll = table?.enclosingScrollView { RowBand.groundUnder(scroll) }
                // Group rows take part in the zebra like any other row: their heading sets them apart.
                guard let row, let table, table.row(for: row) % 2 == 1 else { return }
                NSColor.alternatingContentBackgroundColors[1].setFill()
                RowBand.shape(in: bounds).fill()
            }
        }

        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); apply() }
        override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); apply() }

        func apply() {
            var v = superview
            while let s = v, !(s is NSTableRowView) { v = s.superview }
            guard let row = v as? NSTableRowView else { return }
            var t: NSView? = row
            while let s = t, !(s is NSTableView) { t = s.superview }
            let table = t as? NSTableView
            // The zebra is ours from here on: AppKit's would also stripe the space below the last row.
            if table?.usesAlternatingRowBackgroundColors == true { table?.usesAlternatingRowBackgroundColors = false }

            let tint = (row.subviews.first { $0.identifier == Self.tintID } as? TintView) ?? {
                let view = TintView()
                view.row = row
                view.table = table
                view.identifier = Self.tintID
                view.translatesAutoresizingMaskIntoConstraints = false
                row.addSubview(view, positioned: .below, relativeTo: nil)
                NSLayoutConstraint.activate([
                    view.leadingAnchor.constraint(equalTo: row.leadingAnchor), view.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                    view.topAnchor.constraint(equalTo: row.topAnchor), view.bottomAnchor.constraint(equalTo: row.bottomAnchor),
                ])
                return view
            }()
            light(row)
            let existing = row.subviews.first { $0.identifier == Self.bandID } as? NSHostingView<AnyView>
            tint.table = table
            tint.needsDisplay = true
            // A flat table with rows of varying height (Patterns in two lines) gets a filled background on every
            // row from SwiftUI, which hid the zebra: every row looked striped. The stripes are ours, so rows are clear.
            if row.backgroundColor != .clear { row.backgroundColor = .clear }
            // SwiftUI's row view draws a separator line under each row: the Events list has none.
            for sub in row.subviews where String(describing: type(of: sub)).contains("SeparatorDrawing") { sub.isHidden = true }
            guard let content else {
                existing?.removeFromSuperview()
                tint.isBand = false
                return
            }
            tint.isBand = true
            let host: NSHostingView<AnyView>
            if let existing {
                existing.rootView = AnyView(content.hostwatchStyle())
                host = existing
            } else {
                host = NSHostingView(rootView: AnyView(content.hostwatchStyle()))
                host.identifier = Self.bandID
                host.translatesAutoresizingMaskIntoConstraints = false
                row.addSubview(host)
                NSLayoutConstraint.activate([
                    host.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 22),   // past the triangle
                    host.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                ])
            }
            // The right end sits 22 pt inside the visible width (a table wider than its window would carry it
            // off-screen). A width, not a position: tying the band to the clip view's edge made Auto Layout solve
            // it again on every scroll step, and the list shook. The scroll view is there only once the row is
            // placed, so the relation is checked on every pass.
            let edge: NSView = row.enclosingScrollView?.contentView ?? row
            if trailing?.secondItem !== edge {
                trailing?.isActive = false
                trailing = host.widthAnchor.constraint(equalTo: edge.widthAnchor, constant: -44)
                trailing?.priority = .defaultHigh
                trailing?.isActive = true
            }
            Self.centreDisclosure(in: row)
        }

        /// The assistant's light across the whole row. It belongs to the row view, which AppKit reuses, so every row
        /// says on each pass whether it is lit.
        private func light(_ row: NSTableRowView) {
            let now = row.subviews.first { $0.identifier == Self.lightID }
            guard lit else { now?.removeFromSuperview(); return }
            guard now == nil else { return }
            let host = NSHostingView(rootView: SpotlightGlow(radius: 6).hostwatchStyle())
            host.identifier = Self.lightID
            host.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(host, positioned: .below, relativeTo: nil)
            NSLayoutConstraint.activate([
                host.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 10), host.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -10),
                host.topAnchor.constraint(equalTo: row.topAnchor), host.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            ])
        }

        /// SwiftUI puts the disclosure triangle at the top of a row taller than its text: the band is centred.
        static func centreDisclosure(in row: NSTableRowView) {
            func visit(_ view: NSView) {
                for sub in view.subviews {
                    // SwiftUI's own disclosure control is a small button at the row's left edge.
                    if let button = sub as? NSButton, button.frame.width <= 24 && button.frame.minX < 40
                        || String(describing: type(of: sub)).lowercased().contains("disclosure") {
                        // Only when it is off: setting a frame while scrolling asks for another layout pass.
                        var frame = button.frame
                        let rowFrame = button.superview!.convert(row.bounds, from: row)
                        let y = (rowFrame.midY - frame.height / 2).rounded()
                        if abs(frame.origin.y - y) > 0.5 { frame.origin.y = y; button.frame = frame }
                    } else {
                        visit(sub)
                    }
                }
            }
            visit(row)
        }
    }
}

/// A link in a group's band ("Only this session", "Mark all Safe…").
struct BandLink {
    let title: String
    let action: () -> Void
}

/// The one band every grouped list draws for a group row (Events, Patterns, Running Now): the heading on the
/// left, then links, notes, the worst status and the count on the right.
struct GroupBand: View {
    var title: String
    var facts = ""
    var agent: CodingAgent?
    var icon: NSImage?
    var dimmed = false
    var links: [BandLink] = []
    var notes: [String] = []
    var newCount = 0
    var status: SignatureStatus?
    var count: Int
    var noun: String

    var body: some View {
        HStack(spacing: 12) {
            GroupHeader(title: title, facts: facts, agent: agent, icon: icon, dimmed: dimmed)
            Spacer(minLength: 12)
            HStack(spacing: 14) {
                ForEach(links.indices, id: \.self) { i in
                    Button(links[i].title, action: links[i].action).buttonStyle(.glass).controlSize(.small).font(.system(size: 11.5))
                }
                ForEach(notes, id: \.self) { Text($0).font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary) }
                if newCount > 0 { Text("\(newCount) New").font(.system(size: 11)).foregroundStyle(.orange) }
                if let status { StatusPill(status: status).help("The most serious status in this group") }
                CountCapsule(count: count, noun: noun)
            }
        }
        .frame(height: 32)
    }
}

/// "2,341 events" (or "1 event"): a group row's count, as a quiet capsule.
/// An event kind as a small tinted tile (the glyph in its colour on a soft square of it), as macOS draws icons
/// in Settings and sidebars. Used in the lists; the toolbar counters keep the bare glyph.
struct KindTile: View {
    let kind: EventKind
    var size: CGFloat = 16

    var body: some View {
        Image(systemName: kind.symbol)
            .font(.system(size: size * 0.56, weight: .semibold))
            .foregroundStyle(kind.color)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(kind.color.opacity(0.18)))
            .help(kind.title)
            .accessibilityLabel(kind.title)
    }
}

/// A small tile for a symbol in a kind's colour, as `KindTile` draws the kinds.
struct SymbolTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 18

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(color.opacity(0.18)))
            .accessibilityHidden(true)
    }
}

struct CountCapsule: View {
    let count: Int
    let noun: String

    var body: some View {
        Text("\(count.formatted()) \(noun)\(count == 1 ? "" : "s")")
            .font(.system(size: 11)).monospacedDigit()
            .padding(.horizontal, 7).padding(.vertical, 1)
            .background(Capsule().fill(.quaternary.opacity(0.6)))
            .foregroundStyle(.secondary)
    }
}

/// Under the toolbar while the search field filters the list: what it's filtered by, in the accent color, and Clear.
/// `accessory` adds controls (Time Travel's search scope).
struct SearchActiveBar<Accessory: View>: View {
    @Binding var text: String
    @ViewBuilder var accessory: Accessory

    init(text: Binding<String>, @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        _text = text
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal.decrease.circle.fill").foregroundStyle(.tint)
            Text("Showing only matches for").foregroundStyle(.secondary)
            Text(text.trimmingCharacters(in: .whitespaces))
                .fontWeight(.semibold)
                .foregroundStyle(.tint)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Capsule().fill(Color.accentColor.opacity(0.16)))
                .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 0.5))
            accessory
            Spacer(minLength: 8)
            Button("Clear Search") { text = "" }
                .help("Show everything again")
        }
        .font(.system(size: 12))
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color.accentColor.opacity(0.10))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Filtered by search: \(text)")
    }
}

/// Finder-style scope while traveling with a search: everything recorded, or only the shown window.
struct HistorySearchScopeBar: View {
    @ObservedObject var travel: TimeTravel
    @Binding var text: String

    var body: some View {
        SearchActiveBar(text: $text) {
            Text("in").foregroundStyle(.secondary)
            Picker("Search", selection: $travel.searchAll) {
                Text("All History").tag(true)
                Text("This Window").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("All History searches everything recorded (newest first, up to \(TimeTravel.maxSearchHits.formatted()) matches) · This Window filters the shown slice")
            if travel.searchAll {
                if travel.searching { ProgressView().controlSize(.small) }
                Text(status).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
        }
    }

    private var status: String {
        let n = travel.searchHits.count
        let matches = n == 1 ? "1 match" : "\(n.formatted()) matches"
        let back = travel.searchReachedBack.map {
            $0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
        }
        if travel.searching { return back.map { "\(matches) · searching, back to \($0)…" } ?? "Searching…" }
        if travel.searchCapped {
            return "Newest \(matches), back to \(back ?? "–"). Refine the search to reach older ones."
        }
        return n == 0 ? "No matches in recorded history" : "\(matches) in all recorded history · double-click one to open its moment"
    }
}

/// A page's section as a card (`cardSurface`), the way Stories and Protection draw theirs: a seal in the section's colour, the
/// title and a line of what it covers, then the content. The colour is a faint wash from the corner, never the text.
/// Lists inside sit in `InsetPanel` (no card on card).
struct GlassSection<Content: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    var subtitle: String = ""
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                SectionSeal(symbol: symbol, tint: tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.title3.weight(.semibold))
                    if !subtitle.isEmpty { Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sectionWash(tint, radius: DS.Radius.section)
        .cardSurface(DS.Radius.section)
    }
}

/// A section's seal: its symbol in white on a circle of its colour, the first thing the eye finds in the card.
struct SectionSeal: View {
    let symbol: String
    let tint: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(tint.gradient, in: Circle())
            .shadow(color: tint.opacity(0.35), radius: 5, y: 2)
            .accessibilityHidden(true)
    }
}

extension View {
    /// A section's colour as light from its top left corner, fading before the middle: which section this is,
    /// at a glance, without colouring its content.
    func sectionWash(_ tint: Color, radius: CGFloat) -> some View {
        background {
            LinearGradient(colors: [tint.opacity(0.12), tint.opacity(0.03), .clear],
                           startPoint: .topLeading, endPoint: UnitPoint(x: 0.5, y: 0.6))
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .allowsHitTesting(false)
        }
    }
}

/// A quiet panel inside a card: rows, a note, a running task. A plain fill, never a second card or glass.
struct InsetPanel<Content: View>: View {
    var padding: EdgeInsets = EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12)
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).fill(DS.insetFill))
    }
}

/// Soft pools of colour behind a page, for its glass to pick up (DESIGN.md: Liquid Glass): top left, middle right,
/// bottom left. Without them glass over a plain window reads as grey boxes.
struct SoftBackdrop: View {
    let colors: [Color]

    private static let places: [(UnitPoint, CGFloat)] = [(UnitPoint(x: 0.3, y: 0.15), 520), (UnitPoint(x: 0.75, y: 0.5), 480),
                                                          (UnitPoint(x: 0.05, y: 0.95), 520)]

    var body: some View {
        ZStack {
            ForEach(Array(zip(colors, Self.places).enumerated()), id: \.offset) { _, pool in
                RadialGradient(colors: [pool.0, .clear], center: pool.1.0, startRadius: 0, endRadius: pool.1.1)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The quiet columns of the tables (time, PIDs, parent, user, seen), a step stronger than the system's secondary text
/// (55% to 70% in dark, 50% to 62% in light): dense rows of small grey text were hard to read. Tables only, the rest
/// of the app keeps the system's.
enum TableInk {
    static let nsSecondary = NSColor(name: NSColor.Name("hostwatch.table.secondary")) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.70) : NSColor(white: 0, alpha: 0.68)
    }
    static let secondary = Color(nsColor: nsSecondary)
}
