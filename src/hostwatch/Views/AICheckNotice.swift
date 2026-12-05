import AppKit
import SwiftUI

/// "Checking curl with AI": what the AI is looking at right now (a launch, a file access or a connection, each waiting),
/// then the outcome for a moment: allowed this time, or yours to answer. A small glass notice at the top right, where
/// macOS shows notifications, on every Space and over full-screen apps, whether or not a Hostwatch window is open. It
/// never takes focus or clicks: the program waits, you don't have to.
@MainActor
final class AICheckNotices: ObservableObject {
    struct Item: Identifiable, Equatable {
        typealias Kind = AINoticePreference.Kind
        enum State: Equatable { case checking, allowed(String), needsYou(String) }
        let id: String
        let kind: Kind
        let name: String
        /// The program, for its icon.
        let path: String
        /// What waits: the command, the file, the destination.
        let subject: String
        var state: State
        /// When the check began: the bar drains from here over LiveAICheck.timeLimit.
        var started = Date()

        var eventKind: EventKind { kind == .launch ? .exec : kind == .file ? .file : .net }
        var verb: String { kind == .launch ? "run" : kind == .file ? "open" : "connect to" }

        static func ask(_ ask: ProtectionAsk) -> Item {
            let e = ask.event
            return Item(id: "p\(ask.id)", kind: ask.area == .launches ? .launch : .file, name: e.name, path: e.proc,
                        subject: ask.area == .launches ? (e.args.isEmpty ? e.target : e.args)
                            : (e.target as NSString).abbreviatingWithTildeInPath, state: .checking)
        }

        static func connection(_ p: FirewallPrompt) -> Item {
            Item(id: "n\(p.id.uuidString)", kind: .connection, name: p.who, path: p.event.proc,
                 subject: "\(p.destination):\(p.event.remotePort)", state: .checking)
        }
    }

    @Published private(set) var items: [Item] = []
    private var panel: NSPanel?
    /// Where your choice of notices is kept (Settings ▸ AI): read at every change, so a new choice applies at once.
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    static let outcomeSeconds: TimeInterval = 4

    /// What the AI concluded, in one line for "needs you".
    static func summary(_ verdict: LocalVerdict?, _ note: String?) -> String {
        guard let v = verdict else { return note ?? "The AI couldn't clear it." }
        let said: String
        switch v.verdict {
        case .safe: said = "The AI thinks it's safe"
        case .suspicious: said = "The AI thinks it's suspicious"
        case .dangerous: said = "The AI thinks it's dangerous"
        case .unknown: said = "The AI isn't sure"
        }
        return said + ", \(v.confidence.rawValue) confidence." + (v.reason.isEmpty ? "" : " " + v.reason)
    }

    /// The one line of every check running: "Checking curl", "Checking curl and python3", "Checking curl, python3
    /// and 2 more". A program checked twice is named once.
    nonisolated static func checkingLine(_ names: [String]) -> String {
        var seen = Set<String>()
        let unique = names.filter { seen.insert($0).inserted }
        switch unique.count {
        case 0: return "Checking"
        case 1: return "Checking \(unique[0])"
        case 2: return "Checking \(unique[0]) and \(unique[1])"
        default: return "Checking \(unique[0]), \(unique[1]) and \(unique.count - 2) more"
        }
    }

    /// Which AI is looking, for the notice.
    var engine: String { LocalModelChoice.current == .apple ? "On-device AI" : "Your AI server" }

    /// The checks going on now for these kinds. One that stopped checking and now waits for you (`waiting`: its id and
    /// what the AI said) says so for a moment. One allowed already says so (`allowed`). Any other just goes.
    func update(_ kinds: Set<Item.Kind>, checking: [Item], waiting: [String: String]) {
        let shown = AINoticePreference.load(defaults)
        let checking = checking.filter { shown.shows($0.kind) }
        var next: [Item] = []
        for item in items {
            guard shown.shows(item.kind) else { continue }       // turned off meanwhile: gone now, not at its end
            guard kinds.contains(item.kind), item.state == .checking else { next.append(item); continue }
            if let now = checking.first(where: { $0.id == item.id }) { var kept = now; kept.started = item.started; next.append(kept); continue }
            if let note = waiting[item.id] {
                var done = item
                done.state = .needsYou(note)
                next.append(done)
                expire(item.id)
            }
        }
        for item in checking where !next.contains(where: { $0.id == item.id }) { next.append(item) }
        items = next
        show()
    }

    /// The AI let one go on: say so for a few seconds.
    func allowed(_ item: Item, note: String) {
        guard AINoticePreference.load(defaults).shows(item.kind) else {
            items.removeAll { $0.id == item.id }
            show()
            return
        }
        var done = items.first { $0.id == item.id } ?? item
        done.state = .allowed(note)
        items.removeAll { $0.id == item.id }
        items.append(done)
        show()
        expire(item.id)
    }

    private func expire(_ id: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.outcomeSeconds) { [weak self] in
            self?.items.removeAll { $0.id == id && $0.state != .checking }
            self?.show()
        }
    }

    /// The panel is a fixed column down the right of the screen, as tall as it, so cards come and go inside it: sized
    /// to its content, it was resized before the list's animation ended, and cards and the glass's soft edge were cut
    /// off at its border. It never takes clicks, so the empty part covers nothing.
    private func show() {
        guard !items.isEmpty else {
            // After the last card has slid out, not before: hidden at once, its exit was cut off.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                if self?.items.isEmpty == true { self?.panel?.orderOut(nil) }
            }
            return
        }
        let panel = self.panel ?? Self.makePanel(self)
        self.panel = panel
        if let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            let frame = NSRect(x: screen.maxX - Self.columnWidth, y: screen.minY, width: Self.columnWidth, height: screen.height)
            if panel.frame != frame { panel.setFrame(frame, display: false) }
        }
        panel.orderFrontRegardless()
    }

    /// A card's width and the room around it for the glass's edge.
    static let cardWidth: CGFloat = 360
    static let margin = DS.floatingRoom
    static var columnWidth: CGFloat { cardWidth + 2 * margin }
    /// Cards side by side at most. More than this: the last one becomes a stack, the rest behind it.
    static let shownAtOnce = 3

    private static func makePanel(_ notices: AICheckNotices) -> NSPanel {
        let host = NSHostingView(rootView: AICheckNoticeView(notices: notices).hostwatchStyle())
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: columnWidth, height: 600),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }
}

struct AICheckNoticeView: View {
    @ObservedObject var notices: AICheckNotices
    @AppStorage(AINoticePreference.styleKey) private var style = AINoticePreference.Style.cards.rawValue

    var body: some View {
        if style == AINoticePreference.Style.compact.rawValue {
            CompactNotices(items: notices.items, engine: notices.engine)
        } else {
            cards
        }
    }

    @ViewBuilder private var cards: some View {
        // Newest first, three at most: a burst of checks made a column taller than the screen. The rest wait behind
        // the third card as a stack, the way macOS groups notifications, and come forward as the ones in front end.
        let newest = Array(notices.items.reversed())
        let shown = Array(newest.prefix(AICheckNotices.shownAtOnce))
        let behind = newest.count - shown.count
        VStack(alignment: .trailing, spacing: DS.Space.s) {
            ForEach(shown) { item in
                let stacked = behind > 0 && item.id == shown.last?.id
                AICheckCard(item: item, engine: notices.engine)
                    .overlay(alignment: .bottom) {
                        if stacked { StackedBehind(count: behind).offset(y: StackedBehind.depth(behind)) }
                    }
                    .padding(.bottom, stacked ? StackedBehind.depth(behind) : 0)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            if behind > 0 {
                Label("\(behind) more being checked", systemImage: "square.stack")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    .padding(.horizontal, DS.Space.m).padding(.vertical, 5)
                    .glassEffect(.regular, in: Capsule())
                    .contentTransition(.numericText())
                    .transition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .padding(AICheckNotices.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .animation(.snappy(duration: 0.3), value: notices.items)
    }
}

/// Settings ▸ AI ▸ Notices ▸ One line: every check running as one small capsule ("Checking curl and python3"), and
/// each outcome as one line for a moment. For when a card per check is too much.
private struct CompactNotices: View {
    let items: [AICheckNotices.Item]
    let engine: String

    var body: some View {
        let checking = items.filter { $0.state == .checking }
        let done = items.filter { $0.state != .checking }.reversed()
        VStack(alignment: .trailing, spacing: DS.Space.s) {
            if let first = checking.first {
                HStack(spacing: DS.Space.s) {
                    Icons(paths: checking.map(\.path))
                    Text(AICheckNotices.checkingLine(checking.map(\.name)))
                        .font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    SecondsLeft(started: first.started)
                }
                .padding(.leading, 6).padding(.trailing, 6).padding(.vertical, 5)
                .glassEffect(.regular, in: Capsule())
                .overlay { AIWorkingGlow(cornerRadius: .infinity) }
                .help("\(engine) is looking")
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            ForEach(Array(done)) { item in
                let allowed = { if case .allowed = item.state { return true } else { return false } }()
                HStack(spacing: DS.Space.s) {
                    Image(nsImage: ProcessIcons.icon(item.path)).resizable().frame(width: 20, height: 20)
                    Text(allowed ? "\(item.name) allowed this time" : "\(item.name) needs you")
                        .font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Image(systemName: allowed ? "checkmark.circle.fill" : "hand.raised.circle.fill")
                        .font(.system(size: 16)).foregroundStyle(allowed ? Color.green : DS.attention)
                }
                .padding(.leading, 6).padding(.trailing, 8).padding(.vertical, 5)
                .glassEffect(.regular, in: Capsule())
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            Spacer(minLength: 0)
        }
        .padding(AICheckNotices.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .animation(.snappy(duration: 0.3), value: items)
        .accessibilityElement(children: .combine)
    }

    /// Up to three programs' icons, overlapping like a stack of cards.
    private struct Icons: View {
        let paths: [String]

        var body: some View {
            let shown = Array(NSOrderedSet(array: paths).array.compactMap { $0 as? String }.prefix(3))
            HStack(spacing: -8) {
                ForEach(shown, id: \.self) { Image(nsImage: ProcessIcons.icon($0)).resizable().frame(width: 20, height: 20) }
            }
            .accessibilityHidden(true)
        }
    }
}

/// The edges of the cards waiting behind the last one: one or two rounded lips below it, each narrower, as macOS
/// draws a group of notifications. Only the part below the card is drawn: whole plates behind it showed through
/// its glass.
private struct StackedBehind: View {
    let count: Int
    static let step: CGFloat = 8
    static func depth(_ count: Int) -> CGFloat { CGFloat(min(count, 2)) * step }

    var body: some View {
        let levels = min(count, 2)
        VStack(spacing: 0) {
            ForEach(1...levels, id: \.self) { level in
                Lip(level: level).frame(width: AICheckNotices.cardWidth - CGFloat(level) * 56, height: Self.step)
            }
        }
        .frame(height: Self.depth(count), alignment: .top)
        .accessibilityHidden(true)
    }

    /// The bottom of a card: a full notice shape shown only along its last few points, so its corners stay round.
    private struct Lip: View {
        let level: Int

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: DS.Radius.notice, style: .continuous)
            shape.fill(Color.primary.opacity(level == 1 ? 0.12 : 0.07))
                .overlay(shape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5))
                .glassEffect(.regular, in: shape)
                .frame(height: DS.Radius.notice * 2)
                .frame(height: StackedBehind.step, alignment: .bottom)
                .clipped()
                .opacity(level == 1 ? 1 : 0.7)
        }
    }
}

/// One check: the program and what it waits to do, which AI looks, and the time left, then the outcome.
private struct AICheckCard: View {
    let item: AICheckNotices.Item
    let engine: String

    private var title: String {
        switch item.state {
        case .checking: item.name
        case .allowed: "\(item.name) allowed this time"
        case .needsYou: "\(item.name) needs you"
        }
    }

    private var tint: Color {
        switch item.state {
        case .checking: item.eventKind.color
        case .allowed: .green
        case .needsYou: DS.attention
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: DS.Radius.notice, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s + 2) {
            HStack(alignment: .center, spacing: DS.Space.m) {
                ProgramBadge(path: item.path, kind: item.eventKind)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    EngineChip(engine: engine, state: item.state)
                }
                Spacer(minLength: DS.Space.s)
                switch item.state {
                case .checking: SecondsLeft(started: item.started)
                case .allowed:
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(.green)
                        .symbolEffect(.bounce, value: item.state)
                case .needsYou:
                    Image(systemName: "hand.raised.circle.fill").font(.system(size: 24)).foregroundStyle(DS.attention)
                        .symbolEffect(.bounce, value: item.state)
                }
            }
            switch item.state {
            case .checking:
                // What waits, quietly inset: the command, the file or the destination.
                HStack(spacing: 6) {
                    Text("Wants to \(item.verb)").foregroundStyle(.secondary)
                    Text(item.subject).font(.system(size: 11, design: .monospaced))
                        .lineLimit(1).truncationMode(.middle)
                }
                .font(.system(size: 11))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
            case .allowed(let note), .needsYou(let note):
                Text(note).font(.system(size: 11)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                if case .needsYou = item.state {
                    Text("Answer it in the question window.").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, DS.Space.l).padding(.top, 14).padding(.bottom, 16)
        .frame(width: AICheckNotices.cardWidth, alignment: .leading)
        .background {
            // The kind's colour, or the outcome's, as a faint wash from the leading edge: the glass picks it up.
            LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.05), .clear], startPoint: .leading, endPoint: .trailing)
                .clipShape(shape)
        }
        .glassEffect(.regular, in: shape)
        .overlay {
            // While the AI looks: the light round the edge (the seconds are in the corner, a line under them said it twice).
            if item.state == .checking { AIWorkingGlow(cornerRadius: DS.Radius.notice).transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.5), value: item.state == .checking)
        .accessibilityElement(children: .combine)
    }
}

/// Which AI looks, as a small chip: the engine, and "just this once" for what it let go on.
private struct EngineChip: View {
    let engine: String
    let state: AICheckNotices.Item.State

    var body: some View {
        let text: String = switch state {
        case .checking: "\(engine) is looking"
        case .allowed: "\(engine) · just this once"
        case .needsYou: engine
        }
        Label(text, systemImage: "sparkles")
            .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon).lineLimit(1)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(DS.insetFill, in: Capsule())
    }
}

/// The program's icon with its kind as a small badge on the corner (launch, file, network), in the questions' colours.
private struct ProgramBadge: View {
    let path: String
    let kind: EventKind

    var body: some View {
        Image(nsImage: ProcessIcons.icon(path)).resizable().frame(width: 34, height: 34)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 16, height: 16)
                    .background(kind.color.gradient, in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1))
                    .offset(x: 4, y: 4)
            }
            .accessibilityHidden(true)
    }
}

/// The seconds left, once a second (a ring redrawn 30 times a second cost a frame each, for one number).
private struct SecondsLeft: View {
    let started: Date

    var body: some View {
        TimelineView(.periodic(from: started, by: 1)) { context in
            let left = max(0, LiveAICheck.timeLimit - context.date.timeIntervalSince(started))
            Text("\(Int(left.rounded(.up))) s")
                .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(DS.insetFill, in: Capsule())
                .contentTransition(.numericText(countsDown: true))
        }
        .accessibilityLabel("Checking with AI")
    }
}
