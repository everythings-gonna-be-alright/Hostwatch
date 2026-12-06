import AppKit
import SwiftUI

// Events ▸ Agents ▸ Graph: the agent, its commands and what they touched, in the Network map's design. Click a box
// and its lines light up while the rest dims, and the panel on the right says what it did.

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
    @ObservedObject var state: AgentsState

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            Group {
                if let all = state.allOf {
                    AgentGraphList(graph: graph, column: all, state: state)
                } else {
                    ScrollView { canvas.padding(DS.Space.l) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .listCard()
            AgentGraphInspector(graph: graph, session: session, actions: actions, state: state)
                .frame(width: 290)
        }
    }

    private var related: Set<String>? { state.graphSelection.map { graph.related(to: $0) } }

    // MARK: Columns

    private var canvas: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 36) {
                header("Agent").frame(width: 130, alignment: .leading)
                header("Commands").frame(maxWidth: .infinity, alignment: .leading)
                header("What they touched").frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(alignment: .top, spacing: 36) {
                agentBox.frame(width: 130)
                column([("", graph.commands, graph.moreCommands, "commands", "commands")])
                    .frame(maxWidth: .infinity, alignment: .leading)
                column([("Files", graph.folders, graph.moreFolders, "folders", "folders"),
                        ("Network", graph.destinations, graph.moreDestinations, "destinations", "destinations")])
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .backgroundPreferenceValue(AgentBoxFrames.self) { anchors in
            GeometryReader { proxy in
                Canvas { context, _ in
                    let busy = graph.edges.count > 30
                    for edge in graph.edges {
                        guard let a = anchors[edge.from], let b = anchors[edge.to] else { continue }
                        let from = proxy[a], to = proxy[b]
                        let start = CGPoint(x: from.maxX, y: from.midY), end = CGPoint(x: to.minX, y: to.midY)
                        var path = Path()
                        path.move(to: start)
                        let mid = (start.x + end.x) / 2
                        path.addCurve(to: end, control1: CGPoint(x: mid, y: start.y), control2: CGPoint(x: mid, y: end.y))
                        let dim = related.map { !($0.contains(edge.from) && $0.contains(edge.to)) } ?? false
                        let lit = related != nil && !dim
                        let width = min(3.5, 1 + log2(max(1, Double(edge.weight))) / 2.5) + (lit ? 0.5 : 0)
                        let color = edge.flagged ? DS.attention : Color.secondary
                        let strength = lit ? 0.95 : edge.flagged ? 0.85 : busy ? 0.35 : 0.55
                        context.stroke(path, with: .color(color.opacity(dim ? 0.10 : strength)),
                                       style: StrokeStyle(lineWidth: width, lineCap: .round))
                    }
                }
            }
            .accessibilityHidden(true)
        }
        .animation(.snappy(duration: 0.25), value: state.graphSelection)
    }

    private func header(_ text: String) -> some View {
        Text(text.uppercased()).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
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
                                 active: now - node.last < 15 && node.last > 0) { select(node.id) }
                            .anchorPreference(key: AgentBoxFrames.self, value: .bounds) { [node.id: $0] }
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

/// A light tile on the card, darker than what is behind it in either appearance, as the map's tiles are.
enum BoxFill {
    static func fill(selected: Bool) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(white: 0, alpha: selected ? 0.24 : 0.14) : NSColor(white: 0, alpha: selected ? 0.12 : 0.06)
        })
    }
}

/// One box: its kind's tile, the command or place, the commands it started small beneath, and its calls.
struct AgentBox: View {
    let node: AgentGraph.Node
    let selected: Bool
    let dimmed: Bool
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 8) {
                tile.padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.title).font(.system(size: 12, weight: selected ? .semibold : .medium, design: .monospaced))
                        .lineLimit(1).truncationMode(.middle)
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
                    }
                    if node.writes > 0 {
                        Image(systemName: "pencil").font(.system(size: 9)).foregroundStyle(.secondary).help("Wrote here")
                    }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).fill(BoxFill.fill(selected: selected)))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous)
                .strokeBorder(selected ? Color.primary.opacity(0.8) : node.flagged ? DS.attention.opacity(0.6) : Color.primary.opacity(0.2),
                              lineWidth: selected || node.flagged ? 1.5 : 0.5))
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.inset))
        }
        .buttonStyle(.plain)
        .opacity(dimmed ? 0.4 : 1)
        .help(node.title)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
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
                                Text(n.title).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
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
