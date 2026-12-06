import Accessibility
import Charts
import SwiftUI

/// Events · Running Now · Agents: the Events tab's switch. Running Now keeps a flame and a count while something
/// runs heavy, Agents an orange count of the sessions with something worth a look. Its own view, following the
/// sessions, so a count that moves redraws the switch and not the window.
struct EventsPaneSwitch: View {
    @ObservedObject var running: RunningProcesses
    @ObservedObject var sessions: AgentSessions
    let heavyCount: Int
    let traveling: Bool
    let compact: Bool

    var body: some View {
        let warned = sessions.sessions.filter { ($0.warnings ?? 0) > 0 }.count
        IconSegments(selection: Binding(get: { running.agentsShowing ? 2 : running.showing ? 1 : 0 },
                                        set: { running.showing = $0 == 1; running.agentsShowing = $0 == 2 }), items: [
            .init(value: 0, title: "Events", symbol: "list.bullet"),
            .init(value: 1, title: heavyCount > 0 ? "Running Now  \(heavyCount)" : "Running Now",
                  symbol: heavyCount > 0 ? "flame.fill" : "cpu"),
            .init(value: 2, title: warned > 0 ? "Agents  \(warned)" : "Agents",
                  symbol: warned > 0 ? "exclamationmark.triangle.fill" : "sparkles",
                  help: warned > 0 ? "\(warned) agent session\(warned == 1 ? "" : "s") did something worth a look" : nil),
        ], compact: compact)
        .help(traveling ? "Events: what happened in the window · Running Now: what was running at the playhead (⌥⌘R) · Agents: what each coding agent did (⌥⌘G)"
              : "Events: what happened · Running Now: every process running at this moment (⌥⌘R) · Agents: what each coding agent does (⌥⌘G)")
    }
}

/// Events ▸ Agents in the window: follows the live list and the sessions itself, so the window doesn't redraw on
/// every batch, or Time Travel's window and the sessions replayed from it.
struct AgentsPane: View {
    @ObservedObject var feed: LiveFeed
    @ObservedObject var store: AgentSessions
    @ObservedObject var travel: TimeTravel
    let traveling: Bool
    let replayed: () -> [AgentSession]
    let search: String
    let actions: HUDActions
    @ObservedObject var state: AgentsState
    let showEvents: (AgentSession) -> Void

    var body: some View {
        let history = feed.history
        AgentsView(sessions: traveling ? replayed() : store.sessions,
                   events: traveling ? travel.listed : history,
                   belongs: traveling ? { e, s in s.pids.contains(e.pid) } : { e, s in e.session == s.id },
                   revision: traveling ? travel.revision : max(history.first?.seq ?? 0, history.last?.seq ?? 0),
                   traveling: traveling, search: search, actions: actions, showEvents: showEvents, state: state)
    }
}

/// Events ▸ Agents: every coding-agent session on the left, and what the selected one does on the right. Its header
/// says what it is doing now, a chart shows its last half hour minute by minute, and a tree shows each command with
/// what it started, read, wrote and reached, folded where calls repeat.
struct AgentsView: View {
    let sessions: [AgentSession]
    /// The events to read from: the live list, or Time Travel's window.
    let events: [ActivityEvent]
    /// Whether an event is a session's (live: its session id, Time Travel: its pids).
    let belongs: (ActivityEvent, AgentSession) -> Bool
    /// The list's revision: the tree is made again only when it changes.
    let revision: Int
    let traveling: Bool
    let search: String
    let actions: HUDActions
    /// Events filtered to this session.
    let showEvents: (AgentSession) -> Void
    @ObservedObject var state: AgentsState

    private var current: AgentSession? {
        sessions.first { $0.id == state.selected } ?? sessions.first
    }

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            sessionList
                .frame(width: 270)
            if let current {
                SessionDetail(session: current, events: events.filter { belongs($0, current) }, revision: revision,
                              traveling: traveling, search: search, actions: actions, showEvents: { showEvents(current) },
                              state: state)
            } else {
                empty.frame(maxWidth: .infinity, maxHeight: .infinity).listCard()
            }
        }
        .padding(.bottom, DS.Space.m)
    }

    // MARK: Sessions

    private var sessionList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                HStack {
                    Text("Agents").font(.headline)
                    Spacer()
                    if !sessions.isEmpty { CountCapsule(count: sessions.filter(\.isLive).count, noun: "live session") }
                }
                .padding(.horizontal, DS.Space.xs)
                Text(traveling ? "Sessions in the Time Travel window." : "Sessions running now, and ended ones for half an hour.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, DS.Space.xs)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(ordered) { s in
                    SessionCard(session: s, selected: s.id == current?.id) {
                        state.selected = s.id
                        state.rowSelection = nil
                        state.graphSelection = nil
                        state.allOf = nil
                    }
                }
            }
            .padding(DS.Space.m)
        }
        .sidePanel()
    }

    /// Live first, the newest on top.
    private var ordered: [AgentSession] {
        sessions.sorted { ($0.isLive ? 1 : 0, $0.lastSeen) > ($1.isLive ? 1 : 0, $1.lastSeen) }
    }

    private var empty: some View {
        VStack(spacing: DS.Space.m) {
            Image(systemName: "sparkles").font(.system(size: 22, weight: .medium)).foregroundStyle(.secondary)
                .frame(width: 52, height: 52)
                .glassEffect(.regular, in: Circle())
                .accessibilityHidden(true)
            Text(traveling ? "No coding agents in this window" : "No coding agents yet").font(.headline)
            Text("When Claude Code, Codex, Cursor agent or Gemini CLI runs on this Mac, it shows here with the commands it "
                 + "runs, the files it reads and writes, and where it connects.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .padding(DS.Space.xl)
    }
}

/// One session in the list: its maker's mark, topic, project and age, and what it did by kind.
private struct SessionCard: View {
    let session: AgentSession
    let selected: Bool
    let select: () -> Void
    @StateObject private var hover = ExpandState()

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: DS.Space.s) {
                    AgentBadge(agent: session.agent, size: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.topic).font(.body.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
                        Text(session.groupFacts).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if session.isLive {
                        Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(.primary)
                            .symbolEffect(.pulse, options: .repeating)
                            .help("Running now").accessibilityLabel("Running now")
                    }
                }
                HStack(spacing: DS.Space.m) {
                    figure(.exec, session.launches)
                    figure(.file, session.files)
                    figure(.net, session.connections)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous)
                    .fill(selected ? DS.selectionFill : hover.open ? DS.insetFill : .clear)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.open = $0 }
        .help(session.tooltip)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func figure(_ kind: EventKind, _ n: Int) -> some View {
        HStack(spacing: 4) {
            KindTile(kind: kind, size: 14)
            Text(n.formatted()).font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - One session

private struct SessionDetail: View {
    let session: AgentSession
    let events: [ActivityEvent]
    let revision: Int
    let traveling: Bool
    let search: String
    let actions: HUDActions
    let showEvents: () -> Void
    @ObservedObject var state: AgentsState

    private var newest: Double { events.map(\.ts).max() ?? 0 }

    var body: some View {
        let tree = state.view == .graph ? [] : state.memo.value([session.id, revision, events.count, state.mode.hashValue], live: true) {
            AgentActivity.tree(events, agentPid: session.id, mode: state.mode, project: session.cwd)
        }
        let query = search.trimmingCharacters(in: .whitespaces)
        let shown = query.isEmpty ? tree : AgentTreeLine.filter(tree, query)
        let lines = AgentTreeLine.lines(shown, state: state, allOpen: !query.isEmpty)
        VStack(alignment: .leading, spacing: DS.Space.m) {
            header(tree)
            AgentMinutesChart(minutes: AgentActivity.minutes(events, end: traveling ? Date(timeIntervalSince1970: newest) : Date()))
                .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.m)
                .cardSurface(DS.Radius.card)
            if state.view == .graph {
                // The graph is made from the by-command tree, whatever the tree view's grouping, and searched the same way.
                let byCommand = state.commandMemo.value([session.id, revision, events.count], live: true) {
                    AgentActivity.tree(events, agentPid: session.id, mode: .process, project: session.cwd)
                }
                let graph = state.graphMemo.value([AnyHashable(session.id), revision, events.count, query], live: true) {
                    AgentGraph.build(query.isEmpty ? byCommand : AgentTreeLine.filter(byCommand, query))
                }
                AgentGraphView(graph: graph, session: session, now: traveling ? newest : Date().timeIntervalSince1970,
                               actions: actions, state: state)
            } else {
                treeList(lines, query: query)
            }
        }
    }

    private func treeList(_ lines: [AgentTreeLine], query: String) -> some View {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        AgentTreeRow(line: line, state: state, actions: actions, now: traveling ? newest : Date().timeIntervalSince1970)
                    }
                }
                .padding(DS.Space.s)
                .overlay {
                    if lines.isEmpty {
                        Text(query.isEmpty ? "Nothing recorded for this session in the list yet." : "Nothing in this session matches “\(query)”.")
                            .font(.callout).foregroundStyle(.secondary).padding(.top, 40)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .listCard()
    }

    // MARK: Header

    private func header(_ tree: [AgentNode]) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(alignment: .top, spacing: 14) {
                AgentBadge(agent: session.agent, size: 34)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: DS.Space.s) {
                        Text(session.topic).font(.title3.weight(.semibold)).lineLimit(1)
                        Text(session.isLive ? "Live" : "Ended").font(.caption.weight(.semibold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Capsule().fill(DS.selectionFill))
                    }
                    Text(facts).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    nowLine
                }
                Spacer(minLength: DS.Space.s)
                controls(tree)
            }
        }
        .padding(DS.Space.hero)
        .cardSurface(DS.Radius.card)
        .accessibilityElement(children: .contain)
    }

    private var facts: String {
        var parts = [session.agent.title]
        if !session.project.isEmpty { parts.append(session.project) }
        if !session.branch.isEmpty { parts.append(session.branch) }
        parts.append("started \(session.started.formatted(date: .omitted, time: .shortened))")
        parts.append("\(session.pids.count) processes")
        if session.newPatterns > 0 { parts.append("\(session.newPatterns) new patterns") }
        return parts.joined(separator: " · ")
    }

    /// The latest call, in words: what the agent is doing now.
    @ViewBuilder private var nowLine: some View {
        if let e = events.max(by: { ($0.ts, $0.seq) < ($1.ts, $1.seq) }) {
            HStack(spacing: 6) {
                KindTile(kind: e.kind, size: 16)
                Text(Self.verb(e)).font(.callout.weight(.medium))
                Text(Self.object(e)).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                Text(Date(timeIntervalSince1970: e.ts), style: .relative).font(.caption).foregroundStyle(.tertiary)
                    .monospacedDigit().fixedSize()
            }
            .accessibilityElement(children: .combine)
        }
    }

    static func verb(_ e: ActivityEvent) -> String {
        switch e.kind {
        case .exec: "Ran"
        case .file: e.extra.contains("w") ? "Wrote" : "Read"
        case .net: "Connected to"
        }
    }

    static func object(_ e: ActivityEvent) -> String {
        switch e.kind {
        case .exec: AgentActivity.commandTitle(e)
        case .file: AgentActivity.shortPath(e.target)
        case .net: e.host.isEmpty ? e.target : "\(e.host) (\(e.target))"
        }
    }

    private func controls(_ tree: [AgentNode]) -> some View {
        HStack(spacing: DS.Space.s) {
            IconSegments(selection: $state.view, items: [
                .init(value: .graph, title: "Graph", symbol: "point.3.filled.connected.trianglepath.dotted",
                      help: "The agent, its commands and what they touched, joined by lines"),
                .init(value: .tree, title: "Tree", symbol: "list.bullet.indent",
                      help: "Every call in an outline you can fold"),
            ])
            .help("Show the session as a graph or as a tree")
            if state.view == .tree { treeControls(tree) }
            Button { actions.askAgent(session, events) } label: { Label("Ask AI…", systemImage: "sparkles") }
                .help("Did this agent do anything risky? The AI reads every command, file and connection of the session")
            Button("Show in Events", action: showEvents)
                .help("The Events list, only this session's events")
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .fixedSize()
    }

    @ViewBuilder private func treeControls(_ tree: [AgentNode]) -> some View {
            IconSegments(selection: $state.mode, items: [
                .init(value: .process, title: "By Command", symbol: "point.3.connected.trianglepath.dotted",
                      help: "Each command with what it started, read, wrote and reached"),
                .init(value: .kind, title: "By Kind", symbol: "square.grid.2x2",
                      help: "Commands, files and network apart, files by folder"),
            ])
            .help("Group the calls: under the command that made them, or by kind")
            Button(state.anythingOpen ? "Collapse All" : "Expand All") {
                withAnimation(.snappy(duration: 0.25)) {
                    if state.anythingOpen { state.collapseAll(tree) } else { state.expandAll(tree) }
                }
            }
            .help(state.anythingOpen ? "Fold every branch" : "Open every branch")
    }
}

// MARK: - Chart

/// The session's last 30 minutes, minute by minute, its calls stacked by kind in the kinds' colours.
struct AgentMinutesChart: View {
    let minutes: [AgentActivity.Minute]
    @StateObject private var hover = ChartHover()

    private var total: Int { minutes.reduce(0) { $0 + $1.total } }
    private var top: Int { max(4, minutes.map(\.total).max() ?? 0) }

    var body: some View {
        let selected = hover.selected.flatMap(minute(at:))
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(total.formatted()) call\(total == 1 ? "" : "s") in the last 30 minutes").font(.headline)
                Spacer()
                ForEach([EventKind.exec, .file, .net], id: \.self) { k in
                    HStack(spacing: 4) {
                        Circle().fill(k.color).frame(width: 7, height: 7)
                        Text(k.title).font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Chart {
                ForEach(minutes) { m in
                    ForEach([EventKind.exec, .file, .net], id: \.self) { k in
                        if m.count(k) > 0 {
                            BarMark(x: .value("Minute", m.start, unit: .minute), y: .value("Calls", m.count(k)), width: .ratio(0.62))
                                .foregroundStyle(k.color.gradient)
                                .opacity(selected == nil || selected?.start == m.start ? 1 : 0.4)
                                .accessibilityLabel(m.start.formatted(date: .omitted, time: .shortened))
                                .accessibilityValue("\(m.count(k)) \(k.title.lowercased())")
                        }
                    }
                }
                if let m = selected {
                    RuleMark(x: .value("Minute", m.start, unit: .minute))
                        .foregroundStyle(.clear)
                        .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) { readout(m) }
                }
            }
            .chartLegend(.hidden)
            .chartYScale(domain: 0...top)
            .chartXAxis {
                AxisMarks(values: .stride(by: .minute, count: 5)) { _ in
                    AxisValueLabel(format: .dateTime.hour().minute()).foregroundStyle(Color.secondary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: [top]) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3])).foregroundStyle(.quaternary)
                    AxisValueLabel().foregroundStyle(Color.secondary)
                }
            }
            .chartXSelection(value: $hover.selected)
            .frame(height: 64)
            .accessibilityChartDescriptor(AgentMinutesDescriptor(minutes: minutes))
        }
    }

    private func minute(at date: Date) -> AgentActivity.Minute? {
        minutes.min { abs($0.start.timeIntervalSince(date)) < abs($1.start.timeIntervalSince(date)) }
    }

    private func readout(_ m: AgentActivity.Minute) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(m.start.formatted(date: .omitted, time: .shortened)).font(.caption.weight(.semibold))
            ForEach([EventKind.exec, .file, .net], id: \.self) { k in
                HStack(spacing: 4) { Circle().fill(k.color).frame(width: 6, height: 6); Text("\(m.count(k)) \(k.title.lowercased())") }
            }
        }
        .font(.caption.monospacedDigit())
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.regularMaterial))
    }
}

/// The chart for VoiceOver's Audio Graphs: calls per minute.
private struct AgentMinutesDescriptor: AXChartDescriptorRepresentable {
    let minutes: [AgentActivity.Minute]

    func makeChartDescriptor() -> AXChartDescriptor {
        let x = AXCategoricalDataAxisDescriptor(title: "Minute",
                                                categoryOrder: minutes.map { $0.start.formatted(date: .omitted, time: .shortened) })
        let y = AXNumericDataAxisDescriptor(title: "Calls", range: 0...Double(max(1, minutes.map(\.total).max() ?? 1)),
                                            gridlinePositions: []) { "\(Int($0)) calls" }
        let series = AXDataSeriesDescriptor(name: "Calls", isContinuous: false, dataPoints: minutes.map {
            AXDataPoint(x: $0.start.formatted(date: .omitted, time: .shortened), y: Double($0.total))
        })
        return AXChartDescriptor(title: "Agent calls per minute", summary: nil, xAxis: x, yAxis: y, additionalAxes: [],
                                 series: [series])
    }
}
