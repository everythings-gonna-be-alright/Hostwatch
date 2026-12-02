import AppKit
import SwiftUI

/// "Checking curl with AI": what the AI is looking at right now (a launch, a file access or a connection, each waiting),
/// then the outcome for a moment: allowed this time, or yours to answer. A small glass notice at the top right, where
/// macOS shows notifications, on every Space and over full-screen apps, whether or not a Hostwatch window is open. It
/// never takes focus or clicks: the program waits, you don't have to.
@MainActor
final class AICheckNotices: ObservableObject {
    struct Item: Identifiable, Equatable {
        enum Kind: Equatable, Sendable { case launch, file, connection }
        enum State: Equatable { case checking, allowed(String), needsYou(String) }
        let id: String
        let kind: Kind
        let name: String
        /// The program, for its icon.
        let path: String
        /// What waits: the command, the file, the destination.
        let subject: String
        var state: State
        /// When the check began: the ring counts down from here over LiveAICheck.timeLimit.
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

    /// Which AI is looking, for the notice.
    var engine: String { LocalModelChoice.current == .apple ? "On-device AI" : "Your AI server" }

    /// The checks going on now for these kinds. One that stopped checking and now waits for you (`waiting`: its id and
    /// what the AI said) says so for a moment. One allowed already says so (`allowed`). Any other just goes.
    func update(_ kinds: Set<Item.Kind>, checking: [Item], waiting: [String: String]) {
        var next: [Item] = []
        for item in items {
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

    private func show() {
        guard !items.isEmpty else { panel?.orderOut(nil); return }
        let panel = self.panel ?? Self.makePanel(self)
        self.panel = panel
        panel.setContentSize(panel.contentView?.fittingSize ?? NSSize(width: 360, height: 80))
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - panel.frame.width - 12, y: screen.maxY - 12))
        }
        panel.orderFrontRegardless()
    }

    private static func makePanel(_ notices: AICheckNotices) -> NSPanel {
        let host = NSHostingView(rootView: AICheckNoticeView(notices: notices).hostwatchStyle())
        host.sizingOptions = [.intrinsicContentSize]
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize),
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

    var body: some View {
        VStack(alignment: .trailing, spacing: DS.Space.s) {
            ForEach(notices.items) { item in AICheckCard(item: item, engine: notices.engine) }
        }
        .padding(6)
        .animation(.snappy(duration: 0.25), value: notices.items)
    }
}

/// One check: the program with its kind, what waits, which AI looks, and the time left, then the outcome.
private struct AICheckCard: View {
    let item: AICheckNotices.Item
    let engine: String

    private var title: String {
        switch item.state {
        case .checking: "Checking \(item.name)"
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

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            ProgramBadge(path: item.path, kind: item.eventKind)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                switch item.state {
                case .checking:
                    Text("Wants to \(item.verb) \(item.subject)")
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                    Label("\(engine) is looking. It waits a moment.", systemImage: "sparkles")
                        .font(.system(size: 11)).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
                case .allowed(let note):
                    Text(note).font(.system(size: 11)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text("\(engine). Only this time: the pattern stays New for you.")
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                case .needsYou(let note):
                    Text(note).font(.system(size: 11)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text("Answer it in the question window.").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 250, alignment: .leading)
            Spacer(minLength: 0)
            switch item.state {
            case .checking: CountdownRing(started: item.started)
            case .allowed:
                Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(.green)
                    .symbolEffect(.bounce, value: item.state)
            case .needsYou:
                Image(systemName: "hand.raised.circle.fill").font(.system(size: 22)).foregroundStyle(DS.attention)
                    .symbolEffect(.bounce, value: item.state)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(width: 360)
        .background {
            // The kind's colour, or the outcome's, as a faint wash from the leading edge: the glass picks it up.
            LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.04), .clear], startPoint: .leading, endPoint: .trailing)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The program's icon with its kind as a small badge on the corner (launch, file, network), in the questions' colours.
private struct ProgramBadge: View {
    let path: String
    let kind: EventKind

    var body: some View {
        Image(nsImage: ProcessIcons.icon(path)).resizable().frame(width: 30, height: 30)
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

/// How long the AI may still take: a ring emptying over LiveAICheck.timeLimit with the seconds left inside it.
private struct CountdownRing: View {
    let started: Date

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let gone = context.date.timeIntervalSince(started)
            let left = max(0, LiveAICheck.timeLimit - gone)
            ZStack {
                Circle().stroke(Color.primary.opacity(0.12), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: max(0.02, left / LiveAICheck.timeLimit))
                    // Green, not the accent colour: a graphite accent made it grey, and the check leads to "allowed".
                    .stroke(Color.green, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(left.rounded(.up)))")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
            }
            .frame(width: 28, height: 28)
        }
        .accessibilityLabel("Checking with AI")
    }
}
