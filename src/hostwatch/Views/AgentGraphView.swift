import AppKit
import SwiftUI

// Events ▸ Agents ▸ Graph: the agent and your prompts, the commands they led to and what those touched, in the
// Network map's design. Each command says what it does in plain words (the agent's own, else the local AI's). Point
// at a box and its lines light up, click it to keep them lit while the rest dims, and the panel says what it did.

/// Where each box is drawn, for the lines between them.
private struct AgentBoxFrames: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

struct AgentGraphView: View {
    let graph: AgentGraph
    let session: AgentSession
    /// The newest moment in the session: what moved within seconds of it pulses.
    let now: Double
    let actions: HUDActions
    /// What the agent said each command was for (Claude Code's transcript), by command.
    let said: [String: String]
    @ObservedObject var words: CommandExplainer
    @ObservedObject var state: AgentsState
    @ObservedObject var hover: GraphHover

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            Group {
                if let all = state.allOf {
                    AgentGraphList(graph: graph, column: all, said: said, words: words, state: state)
                } else {
                    // Both ways: narrower than its columns need, the graph scrolls sideways instead of squeezing.
                    GeometryReader { geo in
                        ScrollView([.horizontal, .vertical]) {
                            canvas.padding(DS.Space.l)
                                .frame(width: max(geo.size.width, minWidth), alignment: .topLeading)
                                .frame(minHeight: geo.size.height, alignment: .top)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .listCard()
            FoldingPanel(title: "Details", width: 300, shown: $state.graphPanel) {
                AgentGraphInspector(graph: graph, session: session, actions: actions, said: said, words: words, state: state)
            }
        }
        .task(id: graph.commands.map(\.title)) {
            // The commands on screen get their words: those the agent didn't explain are asked of the AI.
            words.request(graph.commands.filter { $0.kind == .command }.map(\.title), said: said)
        }
    }

    /// The selected box and its neighbours, else the one under the pointer and its: the rest of the graph dims.
    private var related: Set<String>? { (state.graphSelection ?? hover.id).map { graph.related(to: $0) } }

    // MARK: Columns

    /// The first column: the agent alone, or wide enough to read your prompts under it.
    private var firstWidth: CGFloat { graph.prompts.isEmpty ? 120 : 220 }
    private var minWidth: CGFloat { firstWidth + 340 + 220 + 2 * 36 + 2 * DS.Space.l }

    private var canvas: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 36) {
                header(graph.prompts.isEmpty ? "Agent" : "Agent and prompts").frame(width: firstWidth, alignment: .leading)
                // The switch floats over the row: taller than the titles, it pushed this one below the others.
                header("Commands")
                    .frame(minWidth: 340, maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .trailing) { plainWordsSwitch }
                    .layoutPriority(1)
                header("What they touched").frame(minWidth: 220, maxWidth: 380, alignment: .leading)
            }
            HStack(alignment: .top, spacing: 36) {
                VStack(alignment: .leading, spacing: 6) {
                    agentBox
                    prompts
                }
                .frame(width: firstWidth)
                column([("", graph.commands, graph.moreCommands, "commands", "commands")])
                    .frame(minWidth: 340, maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)
                column([("Files", graph.folders, graph.moreFolders, "folders", "folders"),
                        ("Network", graph.destinations, graph.moreDestinations, "destinations", "destinations")])
                    .frame(minWidth: 220, maxWidth: 380, alignment: .leading)
            }
        }
        .backgroundPreferenceValue(AgentBoxFrames.self) { anchors in
            GeometryReader { proxy in
                Canvas { context, _ in
                    let busy = graph.edges.count > 30
                    for edge in graph.edges {
                        guard let a = anchors[edge.from], let b = anchors[edge.to] else { continue }
                        let from = proxy[a], to = proxy[b]
                        // The agent to its prompts, beneath it: a tree's branch down its left side.
                        let branch = edge.from == AgentGraph.agentID && to.minY > from.maxY
                        var path = Path()
                        if branch {
                            let x = from.minX + Self.indent / 2, r: CGFloat = 6
                            path.move(to: CGPoint(x: x, y: from.maxY))
                            path.addLine(to: CGPoint(x: x, y: to.midY - r))
                            path.addQuadCurve(to: CGPoint(x: x + r, y: to.midY), control: CGPoint(x: x, y: to.midY))
                            path.addLine(to: CGPoint(x: to.minX, y: to.midY))
                        } else {
                            let start = CGPoint(x: from.maxX, y: from.midY), end = CGPoint(x: to.minX, y: to.midY)
                            path.move(to: start)
                            let mid = (start.x + end.x) / 2
                            path.addCurve(to: end, control1: CGPoint(x: mid, y: start.y), control2: CGPoint(x: mid, y: end.y))
                        }
                        let focus = state.graphSelection ?? hover.id
                        let lit = focus.map { edge.from == $0 || edge.to == $0 } ?? false
                        let dim = focus != nil && !lit
                        let width = (branch ? 1.25 : min(3.5, 1 + log2(max(1, Double(edge.weight))) / 2.5)) + (lit ? 0.75 : 0)
                        let color = edge.flagged ? DS.attention : lit ? Color.primary : Color.secondary
                        let strength = lit ? 0.95 : edge.flagged ? 0.85 : busy ? 0.35 : 0.55
                        context.stroke(path, with: .color(color.opacity(dim ? 0.10 : strength)),
                                       style: StrokeStyle(lineWidth: width, lineCap: .round))
                    }
                    // Boxes are see-through tiles: a line passing under one (the agent's own reads, crossing the
                    // commands) is cut out, so no line shows over a box.
                    context.blendMode = .clear
                    for a in anchors.values {
                        context.fill(Path(roundedRect: proxy[a], cornerRadius: DS.Radius.inset, style: .continuous), with: .color(.black))
                    }
                }
            }
            .accessibilityHidden(true)
        }
        // The lines are drawn where the boxes end up: boxes that slid there (a selection, words arriving, the panel)
        // left the lines above or below them meanwhile. Only the dimming fades.
        .transaction { $0.animation = nil }
    }

    /// How far the prompts sit in from the agent: room for the branch that joins them to it.
    static let indent: CGFloat = 20

    /// Your prompts under the agent, newest first, each with the reasoning that opened it, then what no prompt asked
    /// for: every command hangs from one of them, and they from the agent.
    @ViewBuilder private var prompts: some View {
        if !graph.prompts.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Prompts").font(.caption).foregroundStyle(.secondary).padding(.top, 6)
                ForEach(graph.prompts) { p in
                    PromptBox(prompt: p, selected: state.graphSelection == p.id,
                              dimmed: related.map { !$0.contains(p.id) } ?? false) { select(p.id) }
                        .anchorPreference(key: AgentBoxFrames.self, value: .bounds) { [p.id: $0] }
                        .onHover { inside in
                            if inside { hover.id = p.id } else if hover.id == p.id { hover.id = nil }
                        }
                }
                if let own = graph.own {
                    OwnBox(own: own, selected: state.graphSelection == AgentGraph.ownID,
                           dimmed: related.map { !$0.contains(AgentGraph.ownID) } ?? false) { select(AgentGraph.ownID) }
                        .anchorPreference(key: AgentBoxFrames.self, value: .bounds) { [AgentGraph.ownID: $0] }
                        .onHover { inside in
                            if inside { hover.id = AgentGraph.ownID } else if hover.id == AgentGraph.ownID { hover.id = nil }
                        }
                        .padding(.top, 4)
                }
            }
            .padding(.leading, Self.indent)
        }
    }

    private func header(_ text: String) -> some View {
        Text(text.uppercased()).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
    }

    private var plainWordsSwitch: some View {
        PlainWordsSwitch(words: words) { words.request(graph.commands.filter { $0.kind == .command }.map(\.title), said: said) }
    }

    private var agentBox: some View {
        let selected = state.graphSelection == AgentGraph.agentID
        return Button { select(AgentGraph.agentID) } label: {
            VStack(spacing: 6) {
                AgentBadge(agent: session.agent, size: 30)
                Text(session.agent.short).font(.system(size: 13, weight: .semibold))
                Text(session.project.isEmpty ? "pid \(session.id)" : session.project)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if session.isLive {
                    Label("Live", systemImage: "circle.fill").font(.caption2.weight(.semibold))
                        .symbolEffect(.pulse, options: .repeating)
                }
            }
            .padding(.vertical, DS.Space.m).padding(.horizontal, DS.Space.s)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).fill(BoxFill.fill(selected: selected)))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous)
                .strokeBorder(selected ? Color.primary.opacity(0.8) : Color.primary.opacity(0.2), lineWidth: selected ? 1.5 : 0.5))
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.inset))
        }
        .buttonStyle(.plain)
        .anchorPreference(key: AgentBoxFrames.self, value: .bounds) { [AgentGraph.agentID: $0] }
        .accessibilityLabel("\(session.agent.title), \(session.topic)")
    }

    private func column(_ sections: [(title: String, nodes: [AgentGraph.Node], more: Int, key: String, noun: String)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(sections, id: \.key) { section in
                if !section.nodes.isEmpty {
                    if !section.title.isEmpty {
                        Text(section.title).font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                    }
                    ForEach(section.nodes) { node in
                        AgentBox(node: node, selected: state.graphSelection == node.id,
                                 dimmed: related.map { !$0.contains(node.id) } ?? false,
                                 active: now - node.last < 15 && node.last > 0, now: now,
                                 words: words.enabled && node.kind == .command
                                    ? CommandWords.lookup(node.title, said: said, made: words.made) : nil) { select(node.id) }
                            .anchorPreference(key: AgentBoxFrames.self, value: .bounds) { [node.id: $0] }
                            .onHover { inside in
                                if inside { hover.id = node.id } else if hover.id == node.id { hover.id = nil }
                            }
                    }
                    if section.more > 0 {
                        Button { state.allOf = section.key } label: {
                            HStack(spacing: 3) {
                                Text("and \(section.more) more \(section.noun)")
                                Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold))
                            }
                            .font(.caption).foregroundStyle(.secondary).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("All \(section.noun), in a list")
                        .accessibilityLabel("Show all \(section.noun)")
                    }
                }
            }
            if sections.allSatisfy({ $0.nodes.isEmpty }) {
                Text("Nothing yet").font(.caption).foregroundStyle(.tertiary)
            }
        }
    }

    private func select(_ id: String) {
        state.graphSelection = state.graphSelection == id ? nil : id
    }
}

/// Plain words for each command, on or off: on by default where the commands stay on this Mac. `turnedOn` asks for
/// the words of what is on screen at once.
struct PlainWordsSwitch: View {
    @ObservedObject var words: CommandExplainer
    let turnedOn: () -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { words.enabled }, set: { on in
            words.enabled = on
            if on { turnedOn() }
        })) {
            HStack(spacing: 4) {
                if words.working { ProgressView().controlSize(.mini) } else { Image(systemName: "text.bubble") }
                Text("Plain Words")
            }
        }
        .toggleStyle(.button).buttonStyle(.glass).controlSize(.small)
        .help(words.problem.map { "Plain words for each command. \($0)" }
              ?? "Plain words for each command: the agent's own first, the rest written by \(words.origin), secrets masked")
        .accessibilityLabel("Plain words for each command")
    }
}

/// One of your prompts: when, its first words, and the reasoning that opened it.
struct PromptBox: View {
    let prompt: AgentGraph.Prompt
    let selected: Bool
    let dimmed: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    SymbolTile(symbol: "person.fill", color: .secondary, size: 16)
                    Text(Date(timeIntervalSince1970: prompt.ts).formatted(date: .omitted, time: .shortened))
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    if prompt.flagged {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(DS.attention)
                            .accessibilityLabel("Worth a look")
                    }
                }
                Text(AgentGraph.flat(prompt.text))
                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                if !prompt.thinking.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "brain").font(.system(size: 9)).foregroundStyle(.tertiary).accessibilityLabel("Reasoning")
                        Text(AgentGraph.flat(prompt.thinking)).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).fill(BoxFill.fill(selected: selected)))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous)
                .strokeBorder(selected ? Color.primary.opacity(0.8) : prompt.flagged ? DS.attention.opacity(0.6) : Color.primary.opacity(0.2),
                              lineWidth: selected || prompt.flagged ? 1.5 : 0.5))
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.inset))
        }
        .buttonStyle(.plain)
        .opacity(dimmed ? 0.35 : 1)
        .animation(.snappy(duration: 0.2), value: dimmed)
        .help("You asked: " + prompt.text.prefix(400) + (prompt.thinking.isEmpty ? "" : "\n\nIts reasoning: " + prompt.thinking.prefix(400)))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// What no prompt asked for, beside the prompts: the agent's hooks, its status line, its own checks of the project.
struct OwnBox: View {
    let own: AgentGraph.Own
    let selected: Bool
    let dimmed: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    SymbolTile(symbol: "gearshape.fill", color: .secondary, size: 16)
                    Text("Without a prompt").font(.system(size: 12, weight: selected ? .semibold : .medium))
                    Spacer(minLength: 4)
                    if own.flagged {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(DS.attention)
                            .accessibilityLabel("Worth a look")
                    }
                }
                Text("Hooks, the status line, its own checks").font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).fill(BoxFill.fill(selected: selected)))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous)
                .strokeBorder(selected ? Color.primary.opacity(0.8) : own.flagged ? DS.attention.opacity(0.6) : Color.primary.opacity(0.2),
                              lineWidth: selected || own.flagged ? 1.5 : 0.5))
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.inset))
        }
        .buttonStyle(.plain)
        .opacity(dimmed ? 0.35 : 1)
        .animation(.snappy(duration: 0.2), value: dimmed)
        .help("What the agent ran or opened with no prompt behind it: its hooks, its status line, its own checks of the project")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// A light tile on the card, darker than what is behind it in either appearance, as the map's tiles are.
enum BoxFill {
    static func fill(selected: Bool) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(white: 0, alpha: selected ? 0.24 : 0.14) : NSColor(white: 0, alpha: selected ? 0.12 : 0.06)
        })
    }
}

/// One box: its kind's tile, what it does in plain words, the command or place, the commands it started small
/// beneath, its calls and how long ago.
struct AgentBox: View {
    let node: AgentGraph.Node
    let selected: Bool
    let dimmed: Bool
    let active: Bool
    var now: Double = 0
    /// A command in plain words, and whether the AI wrote them (else the agent did).
    var words: (text: String, byAI: Bool)? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 8) {
                tile.padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    if let words {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(words.text).font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            Image(systemName: words.byAI ? "sparkles" : "quote.bubble")
                                .font(.system(size: 8.5)).foregroundStyle(.tertiary)
                                .help(words.byAI ? "Written by the AI from the command" : "The agent's own words for it")
                                .accessibilityLabel(words.byAI ? "Written by AI" : "The agent's words")
                        }
                    }
                    Text(node.title)
                        .font(.system(size: words == nil ? 12 : 11, weight: words == nil ? (selected ? .semibold : .medium) : .regular,
                                      design: .monospaced))
                        .foregroundStyle(words == nil ? Color.primary : Color.secondary)
                        .lineLimit(2).truncationMode(.middle)
                        .fixedSize(horizontal: false, vertical: true)
                    if !node.subtitle.isEmpty {
                        Text(node.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    ForEach(node.nested.prefix(3), id: \.self) { child in
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.turn.down.right").font(.system(size: 8)).foregroundStyle(.tertiary)
                            Text(child).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle)
                        }
                    }
                    if node.nested.count > 3 {
                        Text("+\(node.nested.count - 3) more").font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 3) {
                    HStack(spacing: 4) {
                        if active { PulseDot(color: kind) }
                        if node.flagged {
                            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(DS.attention)
                                .accessibilityLabel("Worth a look")
                        }
                        Text(node.count.formatted()).font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                            .help("\(node.count) calls")
                    }
                    if node.writes > 0 {
                        Image(systemName: "pencil").font(.system(size: 9)).foregroundStyle(.secondary).help("Wrote here")
                    }
                    if now > 0, node.last > 0 {
                        Text(Self.ago(now - node.last)).font(.caption2).monospacedDigit().foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).fill(BoxFill.fill(selected: selected)))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous)
                .strokeBorder(selected ? Color.primary.opacity(0.8) : node.flagged ? DS.attention.opacity(0.6) : Color.primary.opacity(0.2),
                              lineWidth: selected || node.flagged ? 1.5 : 0.5))
            .liveGlow(active && !node.flagged, radius: DS.Radius.inset)
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.inset))
        }
        .buttonStyle(.plain)
        .opacity(dimmed ? 0.35 : 1)
        .animation(.snappy(duration: 0.2), value: dimmed)
        .help(words.map { "\($0.text)\n\(node.title)" } ?? node.title)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    /// "now", "40 s", "3 min", "2 h": how long ago it last did something.
    static func ago(_ s: Double) -> String {
        s < 5 ? "now" : s < 60 ? "\(Int(s)) s" : s < 3600 ? "\(Int(s / 60)) min" : "\(Int(s / 3600)) h"
    }

    private var kind: EventKind {
        switch node.kind {
        case .folder, .file: .file
        case .destination: .net
        default: .exec
        }
    }

    @ViewBuilder private var tile: some View {
        switch node.kind {
        case .program: SymbolTile(symbol: "square.stack.3d.up.fill", color: EventKind.exec.color)
        case .folder: SymbolTile(symbol: "folder.fill", color: EventKind.file.color)
        default: KindTile(kind: kind, size: 18)
        }
    }
}

// MARK: - The full list

/// Everything in one column, behind "and N more": a row each, newest first, the selection shown in the panel.
private struct AgentGraphList: View {
    let graph: AgentGraph
    let column: String
    let said: [String: String]
    @ObservedObject var words: CommandExplainer
    @ObservedObject var state: AgentsState

    private var nodes: [AgentGraph.Node] {
        switch column {
        case "folders": graph.allFolders
        case "destinations": graph.allDestinations
        default: graph.allCommands
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("All \(nodes.count) \(column)").font(.headline)
                Spacer()
                Button("Graph") { state.allOf = nil }
                    .buttonStyle(.glass).controlSize(.small)
                    .help("Back to the graph")
            }
            .padding(DS.Space.m)
            Divider()
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(nodes) { n in
                        Button { state.graphSelection = n.id } label: {
                            HStack(spacing: DS.Space.s) {
                                VStack(alignment: .leading, spacing: 1) {
                                    if words.enabled, n.kind == .command, let w = CommandWords.lookup(n.title, said: said, made: words.made) {
                                        Text(w.text).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                    }
                                    Text(n.title).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                                }
                                if !n.subtitle.isEmpty { Text(n.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                                Spacer(minLength: DS.Space.s)
                                if n.flagged {
                                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(DS.attention)
                                        .accessibilityLabel("Worth a look")
                                }
                                Text(n.count.formatted()).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                Text(Date(timeIntervalSince1970: n.last), style: .relative).font(.caption).monospacedDigit()
                                    .foregroundStyle(.tertiary).frame(width: 70, alignment: .trailing)
                            }
                            .padding(.horizontal, DS.Space.s).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous)
                                .fill(state.graphSelection == n.id ? DS.selectionFill : .clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(state.graphSelection == n.id ? .isSelected : [])
                    }
                }
                .padding(DS.Space.s)
            }
        }
    }
}
