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
        let warned = sessions.shown.filter { ($0.warnings ?? 0) > 0 }.count
        IconSegments(selection: Binding(get: { running.agentsShowing ? 2 : running.showing ? 1 : 0 },
                                        set: { running.showing = $0 == 1; running.agentsShowing = $0 == 2 }), items: [
            .init(value: 0, title: "Events", symbol: "list.bullet"),
            .init(value: 1, title: heavyCount > 0 ? "Running Now  \(heavyCount)" : "Running Now",
                  symbol: heavyCount > 0 ? "flame.fill" : "cpu"),
            .init(value: 2, title: warned > 0 ? "Agents  \(warned)" : "Agents",
                  symbol: warned > 0 ? "exclamationmark.triangle.fill" : "sparkles",
                  help: warned > 0 ? "\(warned) running agent\(warned == 1 ? "" : "s") did something worth a look" : nil),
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
        // Live: only the agents running now, an ended session leaves the strip, a one-off that did nothing never joins.
        AgentsView(sessions: traveling ? replayed() : store.shown,
                   events: traveling ? travel.listed : history,
                   belongs: traveling ? { e, s in s.pids.contains(e.pid) } : { e, s in s.owns(e.session) },
                   revision: traveling ? travel.revision : max(history.first?.seq ?? 0, history.last?.seq ?? 0),
                   traveling: traveling, search: search, actions: actions, showEvents: showEvents,
                   transcriptPath: { store.transcriptPath(of: $0) }, state: state)
    }
}

/// Events ▸ Agents: the sessions as a strip on top, and the selected one below it, all the room to its timeline: a
/// lane per command over time, what each read, wrote and reached marked on it. Graph and Tree show the same calls.
struct AgentsView: View {
    let sessions: [AgentSession]
    /// The events to read from: the live list, or Time Travel's window.
    let events: [ActivityEvent]
    /// Whether an event is a session's (live: its session id, Time Travel: its pids).
    let belongs: (ActivityEvent, AgentSession) -> Bool
    /// The list's revision: the lanes are made again only when it changes.
    let revision: Int
    let traveling: Bool
    let search: String
    let actions: HUDActions
    /// Events filtered to this session.
    let showEvents: (AgentSession) -> Void
    /// Claude Code's transcript for a session, for the trace (nil for the agents that keep none Hostwatch reads).
    let transcriptPath: (AgentSession) -> String?
    @ObservedObject var state: AgentsState

    /// The session you picked, found through a restart (its earlier process ids), else the one active last.
    private var current: AgentSession? {
        state.selected.flatMap { id in sessions.first { $0.owns(id) } } ?? sessions.max { $0.lastSeen < $1.lastSeen }
    }

    /// The session's events, its earlier processes' given its id: a restarted session reads as one agent.
    private func events(of s: AgentSession) -> [ActivityEvent] {
        let mine = events.filter { belongs($0, s) }
        guard let former = s.formerIDs, !former.isEmpty else { return mine }
        let old = Set(former)
        return mine.map { $0.renumbered(old, as: s.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            if !sessions.isEmpty { sessionStrip }
            if let current {
                SessionDetail(session: current, events: events(of: current), revision: revision,
                              traveling: traveling, search: search, actions: actions, showEvents: { showEvents(current) },
                              state: state, transcript: state.transcript)
            } else {
                empty.frame(maxWidth: .infinity, maxHeight: .infinity).listCard()
            }
        }
        .padding(.bottom, DS.Space.m)
        .task(id: "\(current?.id ?? 0)|\(current?.isLive == true)|\(traveling)") { await followTranscript() }
        // The one shown stays shown: picked for you once, it doesn't follow whichever agent acted last.
        .onChange(of: current?.id, initial: true) { _, id in
            if let id, !sessions.contains(where: { s in state.selected.map(s.owns) == true }) { state.selected = id }
        }
        .onDisappear { state.transcript.stop() }
    }

    /// Reads the shown session's transcript. Claude Code writes it a moment after it starts: a live session without
    /// one looks again every 5 s.
    private func followTranscript() async {
        guard let s = current else { state.transcript.follow(nil, live: false); return }
        while !Task.isCancelled {
            let path = transcriptPath(s)
            state.transcript.follow(path, live: s.isLive && !traveling)
            if path != nil || !s.isLive || traveling { return }
            try? await Task.sleep(for: .seconds(5))
        }
    }

    // MARK: Sessions

    /// One chip per session, live first: the selected one raised, as a tab is.
    private var sessionStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Space.xs) {
                ForEach(ordered) { s in
                    SessionChip(session: s, selected: s.id == current?.id) {
                        guard state.selected != s.id else { return }
                        state.selected = s.id
                        state.rowSelection = nil
                        state.graphSelection = nil
                        state.allOf = nil
                        state.pinned = nil
                        state.lanesOpen = []
                        state.windowEdge = nil
                    }
                }
            }
            .padding(DS.Space.xs)
        }
        .background(Capsule().fill(Color.primary.opacity(0.04)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(traveling ? "Sessions in the Time Travel window" : "Agent sessions")
    }

    /// Live first, then by when each started, the newest first: an order that holds still while agents work. By last
    /// activity, chips swapped places on every call.
    private var ordered: [AgentSession] {
        sessions.sorted { ($0.isLive ? 1 : 0, $0.started, $0.id) > ($1.isLive ? 1 : 0, $1.started, $1.id) }
    }

    private var empty: some View {
        VStack(spacing: DS.Space.m) {
            Image(systemName: "sparkles").font(.system(size: 22, weight: .medium)).foregroundStyle(.secondary)
                .frame(width: 52, height: 52)
                .glassEffect(.regular, in: Circle())
                .accessibilityHidden(true)
            Text(traveling ? "No coding agents in this window" : "No coding agents running").font(.headline)
            Text("When Claude Code, Codex, Cursor agent or Gemini CLI runs on this Mac, it shows here with the commands it "
                 + "runs, the files it reads and writes, and where it connects.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .padding(DS.Space.xl)
    }
}

/// One session in the strip: its maker's mark, topic, a dot while it runs, and a count of what is worth a look.
private struct SessionChip: View {
    let session: AgentSession
    let selected: Bool
    let select: () -> Void
    @StateObject private var hover = ExpandState()

    var body: some View {
        Button(action: select) {
            HStack(spacing: 6) {
                AgentBadge(agent: session.agent, size: 18)
                VStack(alignment: .leading, spacing: 0) {
                    Text(session.topic).font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .lineLimit(1).truncationMode(.tail)
                    if !where_.isEmpty {
                        Text(where_).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
                .frame(maxWidth: 240, alignment: .leading)
                .fixedSize()
                if session.isLive {
                    Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(.primary)
                        .symbolEffect(.pulse, options: .repeating)
                        .accessibilityLabel("Running now")
                }
                if let n = session.warnings, n > 0 {
                    HStack(spacing: 2) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9))
                        Text(n.formatted()).font(.caption).monospacedDigit()
                    }
                    .foregroundStyle(DS.attention)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(n) worth a look")
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .background {
                Capsule().fill(selected ? DS.selectionFill : hover.open ? DS.insetFill : .clear)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover.open = $0 }
        .help(session.tooltip)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Where it works, under the topic: "ProcessHUD › brant · feat/agents-now". Two sessions on one topic differ here.
    private var where_: String {
        [session.topic == session.place ? "" : session.place, session.branch].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

// MARK: - One session

struct SessionDetail: View {
    let session: AgentSession
    let events: [ActivityEvent]
    let revision: Int
    let traveling: Bool
    let search: String
    let actions: HUDActions
    let showEvents: () -> Void
    @ObservedObject var state: AgentsState
    @ObservedObject var transcript: TranscriptReader

    private var newest: Double { events.map(\.ts).max() ?? 0 }

    /// A live session's lists are made again at most this often: events come in batches several times a second,
    /// and remaking the trace, lanes and graph at each one made the window lag.
    static let pause: TimeInterval = 1
    /// What the agent said each command was for, made again only when the transcript grows.
    private var said: [String: String] {
        state.saidMemo.value(transcript.revision, live: true) { CommandWords.said(transcript.entries) }
    }

    /// What makes a list new at once rather than after the pause: another session or another search.
    private var steady: AnyHashable { [AnyHashable(session.id), search, traveling] }

    var body: some View {
        let tree = state.view != .tree ? [] : state.memo.value([session.id, revision, events.count, state.mode.hashValue], live: true,
                                                               every: Self.pause, steady: [AnyHashable(steady), state.mode.hashValue]) {
            AgentActivity.tree(events, agentPid: session.id, mode: state.mode, project: session.cwd)
        }
        let query = search.trimmingCharacters(in: .whitespaces)
        VStack(alignment: .leading, spacing: DS.Space.s) {
            header(tree)
            switch state.view {
            case .trace:
                let now = traveling ? newest : Date().timeIntervalSince1970
                let turns = state.traceMemo.value([AnyHashable(session.id), revision, events.count, transcript.revision, query], live: true,
                                                   every: Self.pause, steady: steady) {
                    let all = AgentTrace.build(transcript.entries, events: events, agentPid: session.id, project: session.cwd, now: now)
                    return query.isEmpty ? all : AgentTrace.filter(all, query)
                }
                AgentTraceView(turns: turns, session: session, hasTranscript: transcript.path != nil,
                               oldest: events.map(\.ts).min() ?? 0, filtered: !query.isEmpty, actions: actions, state: state)
            case .timeline:
                let lanes = state.timelineMemo.value([AnyHashable(session.id), revision, events.count, query], live: true,
                                                     every: Self.pause, steady: steady) {
                    let all = AgentTimeline.build(events, agentPid: session.id, project: session.cwd)
                    return query.isEmpty ? all : AgentTimeline.filter(all, query)
                }
                AgentTimelineView(lanes: lanes, entries: transcript.entries, said: said, session: session, frozenEnd: traveling || !session.isLive ? newest : nil,
                                  filtered: !query.isEmpty, actions: actions, state: state)
            case .graph:
                // The graph is made from the by-command tree, whatever the tree view's grouping, and searched the same way.
                let graph = state.graphMemo.value([AnyHashable(session.id), revision, events.count, query], live: true,
                                                  every: Self.pause, steady: steady) {
                    let byCommand = AgentActivity.tree(events, agentPid: session.id, mode: .process, project: session.cwd)
                    return AgentGraph.build(query.isEmpty ? byCommand : AgentTreeLine.filter(byCommand, query))
                }
                AgentGraphView(graph: graph, session: session, now: traveling ? newest : Date().timeIntervalSince1970,
                               actions: actions, said: said, words: state.words, state: state, hover: state.graphHover)
            case .tree:
                let shown = query.isEmpty ? tree : AgentTreeLine.filter(tree, query)
                TreeWords(words: state.words) { words in
                    treeList(AgentTreeLine.lines(shown, state: state, allOpen: !query.isEmpty), query: query, words: words)
                }
            }
        }
        // The lists wait out the pause while events pour in: once they stop, one more redraw shows the latest.
        .task(id: revision) {
            guard session.isLive, !traveling else { return }
            try? await Task.sleep(for: .seconds(Self.pause + 0.2))
            if !Task.isCancelled { state.settle &+= 1 }
        }
    }

    private func treeList(_ lines: [AgentTreeLine], query: String, words: CommandExplainer) -> some View {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        AgentTreeRow(line: line, state: state,
                                     words: words.enabled && line.node.kind == .command
                                        ? CommandWords.lookup(line.node.title, said: said, made: words.made) : nil,
                                     actions: actions, now: traveling ? newest : Date().timeIntervalSince1970)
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
            .task(id: lines.map(\.id)) {
                words.request(lines.filter { $0.node.kind == .command }.prefix(60).map(\.node.title), said: said)
            }
    }

    // MARK: Header

    /// One slim band: who, what about, what it is doing now, and the switches. The lanes get the rest.
    private func header(_ tree: [AgentNode]) -> some View {
        HStack(alignment: .center, spacing: DS.Space.m) {
            AgentBadge(agent: session.agent, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DS.Space.s) {
                    Text(session.topic).font(.headline).lineLimit(1)
                    Text(session.isLive ? "Live" : "Ended").font(.caption.weight(.semibold))
                        .padding(.horizontal, 7).padding(.vertical, 1)
                        .background(Capsule().fill(DS.selectionFill))
                    Text(facts).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if let asked = session.lastPrompt, asked != session.topic {
                    HStack(spacing: 6) {
                        Text("Last asked").font(.caption).foregroundStyle(.secondary)
                        Text(asked).font(.caption).lineLimit(1).truncationMode(.tail)
                    }
                    .accessibilityElement(children: .combine)
                }
                nowLine
            }
            .layoutPriority(-1)
            Spacer(minLength: DS.Space.s)
            controls(tree)
        }
        .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.m)
        .cardSurface(DS.Radius.card)
        .accessibilityElement(children: .contain)
    }

    private var facts: String {
        var parts: [String] = []
        if !session.place.isEmpty, session.place != session.topic { parts.append(session.place) }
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
                Text("Now").font(.caption).foregroundStyle(.secondary)
                KindTile(kind: e.kind, size: 14)
                Text(Self.verb(e)).font(.caption.weight(.medium))
                Text(Self.object(e)).font(.system(size: 11, design: .monospaced)).lineLimit(1).truncationMode(.middle)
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
                .init(value: .trace, title: "Trace", symbol: "list.bullet.rectangle",
                      help: "Each prompt with what the agent thought, said and did, and what the Mac saw for each tool call"),
                .init(value: .timeline, title: "Timeline", symbol: "chart.bar.xaxis",
                      help: "A lane per command over time, with what each read, wrote and reached"),
                .init(value: .graph, title: "Graph", symbol: "point.3.filled.connected.trianglepath.dotted",
                      help: "The agent, its commands and what they touched, joined by lines"),
                .init(value: .tree, title: "Tree", symbol: "list.bullet.indent",
                      help: "Every call in an outline you can fold"),
            ])
            .help("Show the session as a story, over time, as a graph or as a tree")
            if state.view == .tree { treeControls(tree) }
            Button { actions.askAgent(session, events, transcript.entries) } label: { Label("Ask AI…", systemImage: "sparkles") }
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
            PlainWordsSwitch(words: state.words) {}
    }
}

/// Hands the tree the plain words, and redraws it when new ones arrive.
private struct TreeWords<Content: View>: View {
    @ObservedObject var words: CommandExplainer
    @ViewBuilder let content: (CommandExplainer) -> Content

    var body: some View { content(words) }
}
