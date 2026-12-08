import AppKit
import SwiftUI

/// The panel beside the agent graph: what the selected box did. A command's full line, what it started, where it
/// read, wrote and connected. A folder's files and the commands that opened them. A destination's ports and who
/// reached it. With Ask AI and the launch chain.
struct AgentGraphInspector: View {
    let graph: AgentGraph
    let session: AgentSession
    let actions: HUDActions
    let said: [String: String]
    @ObservedObject var words: CommandExplainer
    @ObservedObject var state: AgentsState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let id = state.graphSelection, let p = graph.prompt(id) {
                    prompt(p)
                } else if state.graphSelection == AgentGraph.ownID, let own = graph.own {
                    withoutPrompt(own)
                } else if let id = state.graphSelection, id != AgentGraph.agentID, let node = graph.node(id) {
                    details(node)
                } else {
                    agent
                }
            }
            .padding(.horizontal, DS.Space.l)
            .padding(.top, DS.Space.s)
            .padding(.bottom, DS.Space.hero)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: The agent

    private var agent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: DS.Space.m) {
                AgentBadge(agent: session.agent, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.agent.title).font(.headline)
                    Text(session.topic).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            fact("Started", session.started.formatted(date: .abbreviated, time: .shortened))
            if !session.cwd.isEmpty { fact("Folder", AgentActivity.shortPath(session.cwd), data: true) }
            if !session.branch.isEmpty { fact("Branch", session.branch, data: true) }
            fact("Did", "\(session.launches) commands · \(session.files) file opens · \(session.connections) connections")
            Text("Point at a box to light up its lines. Click it to see what it did here, and the rest of the graph dims. "
                 + "A prompt's lines go to the commands it led to.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Without a prompt

    @ViewBuilder private func withoutPrompt(_ own: AgentGraph.Own) -> some View {
        HStack(spacing: DS.Space.m) {
            SymbolTile(symbol: "gearshape.fill", color: .secondary, size: 22)
            Text("Without a prompt").font(.headline)
        }
        Text("What \(session.agent.short) ran or opened with no prompt behind it: its hooks, its status line, its own "
             + "checks of the project.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        fact("Joined to", "\(own.boxes) box\(own.boxes == 1 ? "" : "es") · \(own.calls) call\(own.calls == 1 ? "" : "s")")
    }

    // MARK: A prompt

    @ViewBuilder private func prompt(_ p: AgentGraph.Prompt) -> some View {
        HStack(spacing: DS.Space.m) {
            SymbolTile(symbol: "person.fill", color: .secondary, size: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text("You asked").font(.headline)
                Text(Date(timeIntervalSince1970: p.ts).formatted(date: .abbreviated, time: .standard))
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        Text(p.text).font(.callout).lineLimit(14).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        if !p.thinking.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Label("Its reasoning", systemImage: "brain").font(.caption).foregroundStyle(.secondary)
                Text(p.thinking).font(.callout).foregroundStyle(.secondary).lineLimit(12).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        let ran = graph.commands.filter { p.commands[$0.id] != nil }
        if !ran.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Led to").font(.caption).foregroundStyle(.secondary)
                ForEach(ran) { c in
                    Button { state.graphSelection = c.id } label: {
                        HStack(spacing: 6) {
                            Text(c.title).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 4)
                            if let n = p.commands[c.id], n > 1 { Text("×\(n)").font(.caption).monospacedDigit().foregroundStyle(.secondary) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Select \(c.title)")
                }
            }
        }
        HStack {
            Button { state.show(turn: p.turn) } label: { Label("Show in Trace", systemImage: "text.book.closed") }
                .help("This prompt in the trace, opened: every reply and call")
            Spacer(minLength: 0)
        }
        .buttonStyle(.glass).controlSize(.small)
    }

    // MARK: A box

    @ViewBuilder private func details(_ node: AgentGraph.Node) -> some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            AgentBox(node: node, selected: false, dimmed: false, active: false,
                     words: node.kind == .command && words.enabled ? CommandWords.lookup(node.title, said: said, made: words.made) : nil) {}
                .allowsHitTesting(false)
            Spacer(minLength: 0)
        }
        if node.flagged {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(node.reasons.sorted(), id: \.self) { reason in
                    Label(reason.prefix(1).uppercased() + reason.dropFirst(), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .symbolRenderingMode(.multicolor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Worth a look: " + node.reasons.sorted().joined(separator: ", "))
        }
        fact("Calls", node.count.formatted())
        if node.last > 0 { fact("Last", Date(timeIntervalSince1970: node.last).formatted(date: .omitted, time: .standard)) }
        switch node.kind {
        case .command, .program: command(node)
        case .folder: folder(node)
        default: destination(node)
        }
        buttons(node)
    }

    @ViewBuilder private func command(_ node: AgentGraph.Node) -> some View {
        if let root = node.parts.first {
            if node.kind == .command, !root.detail.isEmpty { fact("Command line", root.detail, data: true) }
            let started = root.children.filter { $0.kind == .command || $0.kind == .program }
            if !started.isEmpty {
                list("Started", started.prefix(10).map { ($0.title, $0.total, $0.flagged) }, more: started.count - 10)
            }
        }
        let asked = graph.prompts.filter { $0.commands[node.id] != nil }
        if !asked.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("For your prompt").font(.caption).foregroundStyle(.secondary)
                ForEach(asked) { p in
                    Button { state.graphSelection = p.id } label: {
                        Text(AgentGraph.flat(p.text)).font(.system(size: 12)).lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Select this prompt")
                }
            }
        }
        let out = graph.edges.filter { $0.from == node.id }
        let folders = out.compactMap { e in graph.folders.first { $0.id == e.to }.map { ($0.title, e.weight, e.flagged) } }
        let places = out.compactMap { e in graph.destinations.first { $0.id == e.to }.map { ($0.title, e.weight, e.flagged) } }
        if !folders.isEmpty { list("Files in", folders, more: 0) }
        if !places.isEmpty { list("Connected to", places, more: 0) }
    }

    @ViewBuilder private func folder(_ node: AgentGraph.Node) -> some View {
        if let path = node.parts.first?.detail { fact("Folder", path, data: true) }
        let rows = Self.files(node)
        list("Files", Array(rows.prefix(15)), more: rows.count - 15)
        touchedBy(node)
    }

    /// A file opened by several commands is one row, its opens added up, most opened first.
    static func files(_ node: AgentGraph.Node) -> [(String, Int, Bool)] {
        var files: [String: (Int, Bool, Bool)] = [:]
        for f in node.parts.flatMap(\.children) {
            let old = files[f.title] ?? (0, false, false)
            files[f.title] = (old.0 + f.count, old.1 || f.writes > 0, old.2 || f.flagged)
        }
        return files.sorted { $0.value.0 != $1.value.0 ? $0.value.0 > $1.value.0 : $0.key < $1.key }
            .map { ($0.key + ($0.value.1 ? "  (wrote)" : ""), $0.value.0, $0.value.2) }
    }

    @ViewBuilder private func destination(_ node: AgentGraph.Node) -> some View {
        if !node.subtitle.isEmpty { fact("Ports", node.subtitle, data: true) }
        touchedBy(node)
    }

    @ViewBuilder private func touchedBy(_ node: AgentGraph.Node) -> some View {
        let who = graph.allCommands.filter { node.touchedBy.contains($0.id) }
        let agentItself = node.touchedBy.contains(AgentGraph.agentID)
        if !who.isEmpty || agentItself {
            VStack(alignment: .leading, spacing: 4) {
                Text(node.kind == .folder ? "Opened by" : "Reached by").font(.caption).foregroundStyle(.secondary)
                if agentItself { Text(session.agent.title).font(.system(size: 12)) }
                ForEach(who.prefix(10)) { c in
                    Button { state.graphSelection = c.id } label: {
                        Text(c.title).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Select \(c.title)")
                }
                if who.count > 10 { Text("and \(who.count - 10) more").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private func buttons(_ node: AgentGraph.Node) -> some View {
        let event = node.parts.max { $0.last < $1.last }?.event
        return HStack(spacing: DS.Space.s) {
            if let event {
                Button { actions.askAI(event) } label: { Label("Ask AI…", systemImage: "sparkles") }
                    .help("Is this dangerous? The AI reads the latest call's evidence")
                if event.kind == .exec { Button("Launch Chain…") { actions.showLaunchChain(event) } }
            }
            Spacer(minLength: 0)
        }
        .buttonStyle(.glass)
        .controlSize(.small)
    }

    // MARK: Pieces

    private func fact(_ label: String, _ value: String, data: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 12, design: data ? .monospaced : .default)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func list(_ title: String, _ rows: [(String, Int, Bool)], more: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 6) {
                    Text(row.0).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 4)
                    if row.2 {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9)).foregroundStyle(DS.attention)
                            .accessibilityLabel("Worth a look")
                    }
                    Text(row.1.formatted()).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            if more > 0 { Text("and \(more) more").font(.caption).foregroundStyle(.secondary) }
        }
    }
}
