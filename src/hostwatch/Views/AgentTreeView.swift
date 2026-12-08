import AppKit
import SwiftUI

// Events ▸ Agents: one session's calls as a tree, drawn as a graph. Lines join each call to what started it, a
// chevron folds a branch, repeated calls show once with a count, and what moved in the last seconds pulses.

/// What is open, the grouping and the selected session (no @State macro with the command line tools).
@MainActor
final class AgentsState: ObservableObject {
    @Published var selected: Int?
    @Published var mode: AgentActivity.Mode = .process
    /// Top-level rows start open, deeper ones closed: you see the commands, then open what they did.
    @Published var opened: Set<String> = []
    @Published var closed: Set<String> = []
    @Published var rowSelection: String?
    /// Trace, timeline, graph or tree: the trace tells what the agent meant and what followed, the timeline when,
    /// the graph what joins what, the tree reads long lines.
    @Published var view: Shown = .trace
    enum Shown: Hashable { case trace, timeline, graph, tree }
    /// The trace: what is open (texts and a call's activity), what it shows, and the call to bring into view.
    @Published var traceOpen: Set<String> = []
    @Published var showReasoning = true
    @Published var showReplies = true
    @Published var onlyWorthALook = false
    @Published var traceFocus: String?
    /// What a click on the timeline asked the trace to find, bumped per jump, and the events it was, marked there.
    @Published var traceTarget: [ActivityEvent] = []
    @Published var traceJump = 0
    @Published var traceMarked: Set<UUID> = []
    /// A prompt to open in the trace (from the graph).
    @Published var traceTurn: String?

    func show(inTrace events: [ActivityEvent]) {
        traceTarget = events
        traceJump += 1
        view = .trace
    }

    func show(turn: String) {
        traceTurn = turn
        traceJump += 1
        view = .trace
    }
    /// Key steps (what changed, reached or needs a look, the routine folded) or every step.
    @Published var traceEverything = false
    /// Prompt cards opened or folded by hand. Untouched, the newest and those worth a look are open.
    @Published var turnsOpen: Set<String> = []
    @Published var turnsClosed: Set<String> = []

    func isOpen(_ turn: TraceTurn, newest: Bool) -> Bool {
        if turnsClosed.contains(turn.id) { return false }
        if turnsOpen.contains(turn.id) { return true }
        return newest || turn.flagged
    }

    /// Whether any of these prompts (the session on screen) is open: what Fold All and Open All go by.
    func anyTurnOpen(_ turns: [TraceTurn]) -> Bool {
        turns.contains { isOpen($0, newest: $0.id == turns.last?.id) }
    }

    /// Folds or opens these prompts, leaving other sessions' as they were.
    func setTurns(_ turns: [TraceTurn], open: Bool) {
        let ids = Set(turns.map(\.id))
        if open { turnsClosed.subtract(ids); turnsOpen.formUnion(ids) } else { turnsOpen.subtract(ids); turnsClosed.formUnion(ids) }
    }

    func toggleTurn(_ turn: TraceTurn, newest: Bool) {
        if isOpen(turn, newest: newest) {
            turnsOpen.remove(turn.id); turnsClosed.insert(turn.id)
        } else {
            turnsClosed.remove(turn.id); turnsOpen.insert(turn.id)
        }
    }
    let transcript = TranscriptReader()
    let traceMemo = ViewMemo<[TraceTurn]>()
    let saidMemo = ViewMemo<[String: String]>()
    /// Bumped once events stop pouring in, for the redraw that shows the latest.
    @Published var settle = 0

    func toggleTrace(_ id: String) {
        if traceOpen.contains(id) { traceOpen.remove(id) } else { traceOpen.insert(id) }
    }
    /// The timeline's names column, as you dragged it: kept for the next launch (a viewer's convenience, so plain
    /// defaults, a missing value is the standard width).
    @Published var timelineLabelWidth: CGFloat = {
        let w = UserDefaults.standard.double(forKey: AgentsState.labelWidthKey)
        return w > 0 ? CGFloat(w) : AgentTimelineView.labelWidth
    }() {
        didSet { UserDefaults.standard.set(Double(timelineLabelWidth), forKey: Self.labelWidthKey) }
    }
    static let labelWidthKey = "agentTimelineLabelWidth"
    /// The timeline's span, its open lanes, and the call clicked (kept in the strip below the lanes).
    @Published var range: AgentTimeline.Range = .fifteen
    @Published var lanesOpen: Set<String> = []
    @Published var pinned: ActivityEvent?
    @Published var pinnedLane = ""
    /// Where you moved the timeline's right edge to, nil while it follows now.
    @Published var windowEdge: Double?
    let timelineMemo = ViewMemo<[AgentLane]>()
    /// The graph's selected box, and the column listed in full ("commands", "folders", "destinations").
    @Published var graphSelection: String?
    /// The panel beside the graph: hide it for room.
    @Published var graphPanel = true
    /// The box under the pointer: its lines light up until you click one. Its own object: a hover redraws the graph,
    /// not the whole Agents view.
    let graphHover = GraphHover()
    /// Each command in plain words, shared by the graph, the tree and the timeline.
    let words = CommandExplainer()
    @Published var allOf: String?
    let memo = ViewMemo<[AgentNode]>()
    let graphMemo = ViewMemo<AgentGraph>()

    func isOpen(_ node: AgentNode, depth: Int) -> Bool {
        depth == 0 ? !closed.contains(node.id) : opened.contains(node.id)
    }

    func toggle(_ node: AgentNode, depth: Int) {
        let open = isOpen(node, depth: depth)
        if depth == 0 {
            if open { closed.insert(node.id) } else { closed.remove(node.id) }
        } else if open {
            opened.remove(node.id)
        } else {
            opened.insert(node.id)
        }
    }

    func expandAll(_ nodes: [AgentNode]) {
        var ids: Set<String> = []
        func walk(_ n: AgentNode) { if !n.children.isEmpty { ids.insert(n.id); n.children.forEach(walk) } }
        nodes.forEach(walk)
        opened = ids
        closed = []
    }

    func collapseAll(_ nodes: [AgentNode]) {
        opened = []
        closed = Set(nodes.map(\.id))
    }

    /// Anything of this tree open beyond the first level: the button then offers to fold it all. Asked of the tree on
    /// screen: the sets hold every session's, and one folded or opened elsewhere set the button wrong here.
    func anythingOpen(_ nodes: [AgentNode]) -> Bool {
        guard !opened.isEmpty else { return false }
        func walk(_ n: AgentNode) -> Bool { opened.contains(n.id) || n.children.contains(where: walk) }
        return nodes.contains(where: walk)
    }
}

@MainActor
final class GraphHover: ObservableObject {
    @Published var id: String?
}

/// One visible line of the tree, with what the connector lines need: which ancestors still have siblings below.
struct AgentTreeLine: Identifiable {
    let node: AgentNode
    let depth: Int
    /// For each level above this one: draw its vertical line through this row.
    let rails: [Bool]
    let isLast: Bool
    let open: Bool
    var id: String { node.id }

    /// The open branches as lines. While searching, everything that matched is open.
    @MainActor static func lines(_ nodes: [AgentNode], state: AgentsState, allOpen: Bool) -> [AgentTreeLine] {
        var out: [AgentTreeLine] = []
        func walk(_ list: [AgentNode], depth: Int, rails: [Bool]) {
            for (i, n) in list.enumerated() {
                let last = i == list.count - 1
                let open = !n.children.isEmpty && (allOpen || state.isOpen(n, depth: depth))
                out.append(AgentTreeLine(node: n, depth: depth, rails: rails, isLast: last, open: open))
                if open { walk(n.children, depth: depth + 1, rails: rails + [!last]) }
            }
        }
        walk(nodes, depth: 0, rails: [])
        return out
    }

    /// The nodes whose words match, with the branches that lead to them.
    static func filter(_ nodes: [AgentNode], _ query: String) -> [AgentNode] {
        let q = query.lowercased()
        return nodes.compactMap { n in
            if n.title.lowercased().contains(q) || n.detail.lowercased().contains(q) { return n }
            let kids = filter(n.children, query)
            guard !kids.isEmpty else { return nil }
            var copy = n
            copy.children = kids
            return copy
        }
    }
}

struct AgentTreeRow: View {
    let line: AgentTreeLine
    @ObservedObject var state: AgentsState
    /// The command in plain words, when known.
    var words: (text: String, byAI: Bool)? = nil
    let actions: HUDActions
    /// The newest moment in the session: what moved within seconds of it pulses.
    let now: Double
    @StateObject private var hover = ExpandState()

    static let indent: CGFloat = 20
    private var node: AgentNode { line.node }
    private var selected: Bool { state.rowSelection == node.id }
    /// A command that did something in the last seconds: lit. Its files and places keep the dot only, so a busy tree
    /// doesn't light up whole.
    private var working: Bool { node.eventKind == .exec && node.last > 0 && now - node.last < 15 }

    var body: some View {
        HStack(spacing: 0) {
            rails
            chevron
            HStack(spacing: DS.Space.s) {
                icon
                title
                Spacer(minLength: DS.Space.s)
                badges
            }
            .padding(.vertical, 5)
            .padding(.horizontal, DS.Space.s)
            .background {
                RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous)
                    .fill(selected ? DS.selectionFill : hover.open ? DS.insetFill : .clear)
            }
            .liveGlow(working)
        }
        .frame(height: 30)
        .contentShape(Rectangle())
        .onHover { hover.open = $0 }
        .onTapGesture(count: 2) { if let e = node.event { actions.askAI(e) } }
        .onTapGesture {
            state.rowSelection = node.id
            if !node.children.isEmpty { withAnimation(.snappy(duration: 0.22)) { state.toggle(node, depth: line.depth) } }
        }
        .contextMenu { menu }
        .help(node.detail.isEmpty ? node.title : node.detail)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel(accessibilityText)
    }

    // MARK: Connector lines

    /// The graph's lines: a rail for each ancestor with siblings still below, and an elbow into this row.
    private var rails: some View {
        HStack(spacing: 0) {
            ForEach(Array(line.rails.enumerated()), id: \.offset) { _, on in
                Rail(kind: on ? .through : .none).frame(width: Self.indent)
            }
            if line.depth > 0 { Rail(kind: line.isLast ? .elbow : .tee).frame(width: Self.indent) }
        }
        .foregroundStyle(Color.secondary.opacity(0.35))
        .accessibilityHidden(true)
    }

    private struct Rail: View {
        enum Kind { case none, through, tee, elbow }
        let kind: Kind

        var body: some View {
            Canvas { ctx, size in
                guard kind != .none else { return }
                let x = size.width / 2, mid = size.height / 2
                var p = Path()
                p.move(to: CGPoint(x: x, y: 0))
                p.addLine(to: CGPoint(x: x, y: kind == .elbow ? mid - 5 : size.height))
                if kind != .through {
                    // A rounded elbow into the row, as a graph's edge rather than a box drawing.
                    p.move(to: CGPoint(x: x, y: kind == .elbow ? mid - 5 : mid))
                    if kind == .elbow {
                        p.addQuadCurve(to: CGPoint(x: x + 5, y: mid), control: CGPoint(x: x, y: mid))
                    } else {
                        p.move(to: CGPoint(x: x, y: mid))
                        p.addLine(to: CGPoint(x: x + 5, y: mid))
                    }
                    p.addLine(to: CGPoint(x: size.width, y: mid))
                }
                ctx.stroke(p, with: .style(.foreground), lineWidth: 1.2)
            }
        }
    }

    @ViewBuilder private var chevron: some View {
        if node.children.isEmpty {
            Color.clear.frame(width: 16)
        } else {
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(line.open ? 90 : 0))
                .animation(.snappy(duration: 0.22), value: line.open)
                .frame(width: 16)
                .accessibilityLabel(line.open ? "Collapse" : "Expand")
        }
    }

    // MARK: Content

    @ViewBuilder private var icon: some View {
        switch node.kind {
        case .section: KindTile(kind: node.eventKind ?? .exec, size: 20)
        case .command: KindTile(kind: .exec, size: 18)
        case .file: KindTile(kind: .file, size: 18)
        case .destination: KindTile(kind: .net, size: 18)
        case .program: SymbolTile(symbol: "square.stack.3d.up.fill", color: EventKind.exec.color)
        case .folder: SymbolTile(symbol: "folder.fill", color: EventKind.file.color)
        }
    }

    private var title: some View {
        HStack(spacing: 6) {
            if node.kind == .section {
                Text(node.title).font(.headline)
            } else {
                // Commands, paths and destinations are data: monospaced.
                Text(node.title).font(.system(size: 12, design: .monospaced))
                    .fontWeight(node.kind == .program ? .semibold : .regular)
                    .lineLimit(1).truncationMode(.middle)
            }
            if node.kind == .destination || node.kind == .program, !node.detail.isEmpty {
                Text(node.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).fixedSize()
            }
            if let words {
                Text(words.text).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .help(words.byAI ? "Written by the AI from the command" : "The agent's own words for it")
            }
        }
    }

    private var badges: some View {
        HStack(spacing: 6) {
            if node.flagged {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(DS.attention)
                    .help("Worth a look: " + node.allReasons.sorted().joined(separator: ", "))
                    .accessibilityLabel("Worth a look")
            }
            if node.writes > 0 {
                Label("wrote", systemImage: "pencil").font(.caption).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
            }
            if node.total > 1 || !node.children.isEmpty {
                Text(node.children.isEmpty ? "×\(node.total.formatted())" : "\(node.total.formatted()) calls")
                    .font(.system(size: 11)).monospacedDigit()
                    .padding(.horizontal, 7).padding(.vertical, 1)
                    .background(Capsule().fill(.quaternary.opacity(0.6)))
                    .foregroundStyle(.secondary)
            }
            if now - node.last < 15, node.last > 0 { PulseDot(color: (node.eventKind ?? kindColor)) }
            if node.last > 0 {
                Text(Date(timeIntervalSince1970: node.last), style: .relative)
                    .font(.caption).monospacedDigit().foregroundStyle(.tertiary)
                    .frame(width: 70, alignment: .trailing)
                    .lineLimit(1)
            }
        }
    }

    private var kindColor: EventKind {
        switch node.kind {
        case .file, .folder: .file
        case .destination: .net
        default: .exec
        }
    }

    @ViewBuilder private var menu: some View {
        if let e = node.event {
            Button("Ask AI: Is This Dangerous?…") { actions.askAI(e) }
            if e.kind == .exec { Button("Show Launch Chain") { actions.showLaunchChain(e) } }
            Button("Watch Closely…") { actions.watch(e) }
        }
        if !node.children.isEmpty {
            Divider()
            Button("Expand All Below") { state.expandAll([node]); state.closed.remove(node.id) }
        }
        Divider()
        Button("Copy") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(node.detail.isEmpty ? node.title : node.detail, forType: .string)
        }
    }

    private var accessibilityText: String {
        var words = [node.title]
        if node.total > 1 { words.append("\(node.total) calls") }
        if node.writes > 0 { words.append("wrote") }
        if node.flagged { words.append("worth a look") }
        if !node.children.isEmpty { words.append(line.open ? "expanded" : "collapsed") }
        return words.joined(separator: ", ")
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

/// What moved in the last seconds: a dot that breathes, in the kind's colour.
struct PulseDot: View {
    let color: EventKind

    var body: some View {
        Image(systemName: "circle.fill")
            .font(.system(size: 7))
            .foregroundStyle(color.color)
            .symbolEffect(.pulse, options: .repeating)
            .help("Active in the last seconds")
            .accessibilityLabel("Active now")
    }
}
