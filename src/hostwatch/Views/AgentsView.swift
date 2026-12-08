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
        // Live: only the agents running now, an ended session leaves the sidebar, a one-off that did nothing never joins.
        AgentsView(sessions: traveling ? replayed() : store.shown, looking: !traveling && !store.looked,
                   recent: traveling ? [] : Array(store.sessions.filter { !$0.isLive && ($0.pids.count > 1 || !$0.title.isEmpty) }
                       .sorted { ($0.ended ?? $0.lastSeen) > ($1.ended ?? $1.lastSeen) }.prefix(5)),
                   events: traveling ? travel.listed : history,
                   belongs: traveling ? { e, s in s.pids.contains(e.pid) } : { e, s in s.owns(e.session) },
                   revision: traveling ? travel.revision : max(history.first?.seq ?? 0, history.last?.seq ?? 0),
                   traveling: traveling, search: search, actions: actions, showEvents: showEvents,
                   transcriptPath: { store.transcriptPath(of: $0) }, state: state)
    }
}

/// Events ▸ Agents: the sessions in a sidebar that folds to a rail, as Protection's does, and the selected one beside
/// it: its trace, its timeline and its graph.
struct AgentsView: View {
    let sessions: [AgentSession]
    /// Hostwatch just started and hasn't read the running processes yet: none shown doesn't mean none running.
    var looking = false
    /// Sessions that ended in the last half hour, offered when none runs.
    var recent: [AgentSession] = []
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
    /// The sessions' sidebar, or its rail: remembered between launches, and the menu's ⌃⌘S changes it too.
    @AppStorage(AgentsView.sidebarKey) private var sidebarShown = true
    /// The sidebar's order, kept between launches.
    @AppStorage("agentsSessionOrder") private var order = AgentSessionOrder.newest
    nonisolated static let sidebarKey = "agentsSidebar"
    static var sidebarOpen: Bool {
        get { UserDefaults.standard.object(forKey: sidebarKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: sidebarKey) }
    }

    /// What the transcript on screen says the shown session is doing: truer than its last command (it may think for
    /// a minute without touching a file).
    private var said: AgentSession.Activity? {
        guard let c = current, c.isLive, !traveling, state.transcript.path != nil, state.transcript.path == transcriptPath(c),
              let live = AgentTrace.live(entries: state.transcript.entries) else { return nil }
        if case .waiting(let since) = live { return .idle(since: Date(timeIntervalSince1970: since)) }
        return .working
    }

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
        HStack(alignment: .top, spacing: DS.Space.s) {
            if !sessions.isEmpty {
                if sidebarShown { sessionSidebar } else { sessionRail }
            }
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

    /// The sessions, live first, beside the one shown: Protection's sidebar, its title level with the button that folds
    /// it to a rail.
    private var sessionSidebar: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text("Sessions").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                orderMenu
                SidebarCollapseButton(collapsed: false) { toggleSidebar() }
            }
            .padding(.leading, 18)
            .padding(.trailing, 8)
            .padding(.top, 10)
            List(selection: Binding<Int?>(get: { current?.id }, set: { id in ordered.first { $0.id == id }.map(pick) })) {
                ForEach(ordered) { s in
                    SessionRow(session: s, said: s.id == current?.id ? said : nil).tag(s.id)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .accessibilityLabel(traveling ? "Sessions in the Time Travel window" : "Agent sessions")
        }
        .frame(width: SidebarMetrics.width)
        .frame(maxHeight: .infinity)
        .modifier(SidebarGlass(padding: 0))
    }

    /// Folded: each session's maker's mark, its state and its count still in view.
    private var sessionRail: some View {
        SidebarRail(expand: toggleSidebar, inset: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(ordered) { s in
                        SessionRailButton(session: s, selected: s.id == current?.id, said: s.id == current?.id ? said : nil) {
                            pick(s)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func toggleSidebar() {
        withAnimation(.snappy(duration: 0.22)) { sidebarShown.toggle() }
    }

    /// Shows a session, each view starting fresh for it.
    private func pick(_ s: AgentSession) {
        guard state.selected != s.id else { return }
        state.selected = s.id
        state.graphSelection = nil
        state.allOf = nil
        state.pinned = nil
        state.lanesOpen = []
        state.windowEdge = nil
        state.promptSpan = nil
    }

    /// Live first, then by when each started, the newest first: an order that holds still while agents work. By last
    /// activity, chips swapped places on every call.
    private var ordered: [AgentSession] { order.sorted(sessions) }

    private var orderMenu: some View {
        Menu {
            Picker("Sort Sessions", selection: $order) {
                ForEach(AgentSessionOrder.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(.secondary)
                .frame(width: SidebarCollapseButton.size.width, height: SidebarCollapseButton.size.height)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Sort the sessions: \(order.title)")
        .accessibilityLabel("Sort sessions, \(order.title)")
    }

    @ViewBuilder private var empty: some View {
        if looking { lookingNow } else { noneRunning }
    }

    /// While the first look runs: what it does, not "none running".
    private var lookingNow: some View {
        VStack(spacing: DS.Space.m) {
            ProgressView().controlSize(.regular)
                .frame(width: 52, height: 52)
                .glassEffect(.regular, in: Circle())
            Text("Looking for coding agents…").font(.headline)
            Text("Hostwatch reads the programs running now and each agent's transcript. Agents that were already running "
                 + "show here in a moment.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 440)
        }
        .padding(DS.Space.xl)
        .accessibilityElement(children: .combine)
    }

    private var noneRunning: some View {
        VStack(spacing: DS.Space.m) {
            Image(systemName: "sparkles").font(.system(size: 22, weight: .medium)).foregroundStyle(.secondary)
                .frame(width: 52, height: 52)
                .glassEffect(.regular, in: Circle())
                .accessibilityHidden(true)
            Text(traveling ? "No coding agents in this window" : "No coding agents running").font(.headline)
            Text("When one runs on this Mac, it shows here with what it asked, the commands it runs, the files it reads "
                 + "and writes, and where it connects.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            HStack(spacing: DS.Space.s) {
                ForEach(CodingAgent.allCases, id: \.self) { a in
                    HStack(spacing: 5) {
                        AgentBadge(agent: a, size: 14)
                        Text(a.title).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(DS.insetFill))
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Watches Claude Code, Codex, Cursor agent and Gemini CLI")
            if !recent.isEmpty { recentList }
        }
        .padding(DS.Space.xl)
    }

    /// What ran lately: each ended session, and a way to its events.
    private var recentList: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            Text("Ended in the last half hour").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.leading, DS.Space.s)
            VStack(spacing: 0) {
                ForEach(Array(recent.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { Divider().padding(.leading, 40) }
                    HStack(spacing: DS.Space.m) {
                        AgentBadge(agent: s.agent, size: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.topic).font(.callout).lineLimit(1)
                            Text(([s.topic == s.place ? "" : s.place, s.branch].filter { !$0.isEmpty }
                                  + ["ended " + RelativeDateTimeFormatter.short.localizedString(for: s.ended ?? s.lastSeen, relativeTo: Date())])
                                .joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: DS.Space.m)
                        Button("Show in Events") { showEvents(s) }
                            .buttonStyle(.glass).controlSize(.small)
                            .help("The Events list, this session only")
                    }
                    .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s)
                    .help(s.tooltip)
                }
            }
            .background(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).fill(DS.insetFill))
        }
        .frame(maxWidth: 520)
        .padding(.top, DS.Space.m)
    }
}

/// One session in the sidebar: its maker's mark, topic and where it works, a dot while it runs, and a count of what is
/// worth a look.
private struct SessionRow: View {
    let session: AgentSession
    /// Its state from its transcript, for the one on screen.
    var said: AgentSession.Activity?

    var body: some View {
        HStack(spacing: DS.Space.s) {
            AgentBadge(agent: session.agent, size: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(session.topic).font(.callout).lineLimit(1).truncationMode(.tail)
                Text(([session.workplace, Self.started(session.started)].filter { !$0.isEmpty }).joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if let n = session.warnings, n > 0 {
                HStack(spacing: 2) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9))
                    Text(n.formatted()).font(.caption).monospacedDigit()
                }
                .foregroundStyle(DS.attention)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(n) worth a look")
            }
            ActivityDot(session: session, said: said)
        }
        .padding(.vertical, 2)
        .help(session.tooltip)
    }
}

extension SessionRow {
    /// When it started, by the sort it goes by: "20:56" today, "5 Dec 20:56" before.
    static func started(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }
}

/// One session in the rail: its maker's mark, the orange count on its corner, the dot below while it runs.
private struct SessionRailButton: View {
    let session: AgentSession
    let selected: Bool
    var said: AgentSession.Activity?
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            AgentBadge(agent: session.agent, size: 20)
                .opacity(selected ? 1 : 0.75)
                .modifier(RailTile(selected: selected, badge: session.warnings ?? 0, badgeColor: DS.attention))
                .overlay(alignment: .bottomTrailing) { ActivityDot(session: session, said: said).offset(x: -3, y: -3) }
        }
        .buttonStyle(.plain)
        .help(session.tooltip)
        .accessibilityLabel(session.topic)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

extension AgentSession {
    /// Where it works, under the topic: "ProcessHUD › brant · feat/agents-now". Two sessions on one topic differ here.
    var workplace: String {
        [topic == place ? "" : place, branch].filter { !$0.isEmpty }.joined(separator: " · ")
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

    /// The header's state from the transcript when it is this session's.
    private var transcriptActivity: AgentSession.Activity? {
        guard session.isLive, !traveling, transcript.path != nil, let live = AgentTrace.live(entries: transcript.entries) else { return nil }
        if case .waiting(let since) = live { return .idle(since: Date(timeIntervalSince1970: since)) }
        return .working
    }

    private var newest: Double { events.map(\.ts).max() ?? 0 }

    /// A live session's lists are made again at most this often: events come in batches several times a second,
    /// and remaking the trace, lanes and graph at each one made the window lag.
    static let pause: TimeInterval = 1
    /// What the agent said each command was for, made again only when the transcript grows.
    private var said: [String: String] {
        state.saidMemo.value(transcript.revision, live: true) { CommandWords.said(transcript.entries) }
    }

    /// The trace's prompts, shared by the trace and the graph.
    private func turns(_ query: String) -> [TraceTurn] {
        let now = traveling ? newest : Date().timeIntervalSince1970
        return state.traceMemo.value([AnyHashable(session.id), revision, events.count, transcript.revision, query], live: true,
                                     every: Self.pause, steady: steady) {
            let all = AgentTrace.build(transcript.entries, events: events, agentPid: session.id, project: session.cwd, now: now)
            return query.isEmpty ? all : AgentTrace.filter(all, query)
        }
    }

    /// What makes a list new at once rather than after the pause: another session or another search.
    private var steady: AnyHashable { [AnyHashable(session.id), search, traveling] }

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespaces)
        VStack(alignment: .leading, spacing: DS.Space.s) {
            header
            switch state.view {
            case .trace:
                AgentTraceView(turns: turns(query), session: session, hasTranscript: transcript.path != nil,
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
                // The graph is made from the by-command tree, searched by its words.
                // Your prompts lead to the commands they ran, from the same trace the Trace tab shows.
                let turns = transcript.path == nil ? [] : turns(query)
                let graph = state.graphMemo.value([AnyHashable(session.id), revision, events.count, transcript.revision, query], live: true,
                                                  every: Self.pause, steady: steady) {
                    let byCommand = AgentActivity.tree(events, agentPid: session.id, mode: .process, project: session.cwd)
                    var g = AgentGraph.build(query.isEmpty ? byCommand : AgentActivity.filter(byCommand, query))
                    g.lead(from: turns)
                    return g
                }
                AgentGraphView(graph: graph, session: session, now: traveling ? newest : Date().timeIntervalSince1970,
                               actions: actions, said: said, words: state.words, state: state, hover: state.graphHover)
            }
        }
        // The lists wait out the pause while events pour in: once they stop, one more redraw shows the latest.
        .task(id: revision) {
            guard session.isLive, !traveling else { return }
            try? await Task.sleep(for: .seconds(Self.pause + 0.2))
            if !Task.isCancelled { state.settle &+= 1 }
        }
    }

    // MARK: Header

    /// One slim band: who, what about, what it is doing now, and the switches. The lanes get the rest.
    private var header: some View {
        HStack(alignment: .center, spacing: DS.Space.m) {
            AgentBadge(agent: session.agent, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DS.Space.s) {
                    Text(session.topic).font(.headline).lineLimit(1)
                    ActivityBadge(session: session, said: transcriptActivity)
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
            controls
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

    private var controls: some View {
        HStack(spacing: DS.Space.s) {
            IconSegments(selection: $state.view, items: [
                .init(value: .trace, title: "Trace", symbol: "list.bullet.rectangle",
                      help: "Each prompt with what the agent thought, said and did, and what the Mac saw for each tool call"),
                .init(value: .timeline, title: "Timeline", symbol: "chart.bar.xaxis",
                      help: "A lane per command over time, with what each read, wrote and reached"),
                .init(value: .graph, title: "Graph", symbol: "point.3.filled.connected.trianglepath.dotted",
                      help: "The agent, its commands and what they touched, joined by lines"),
            ])
            .help("Show the session as a story, over time or as a graph")
            Button { actions.askAgent(session, events, transcript.entries) } label: { Label("Ask AI…", systemImage: "sparkles") }
                .help("Did this agent do anything risky? The AI reads every command, file and connection of the session")
            Button("Show in Events", action: showEvents)
                .help("The Events list, only this session's events")
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .fixedSize()
    }
}

// MARK: - Working or idle

/// A running session's state in a dot: filled and pulsing while it works, a quiet ring while it waits. Checked every
/// few seconds, as an idle agent sends nothing that would redraw it.
struct ActivityDot: View {
    let session: AgentSession
    /// What its transcript says, when known: it wins over its last command.
    var said: AgentSession.Activity?

    var body: some View {
        if session.isLive {
            TimelineView(.periodic(from: .now, by: 5)) { ctx in
                let a = said ?? session.activity(now: ctx.date)
                Group {
                    if a == .working {
                        Image(systemName: "circle.fill").foregroundStyle(.primary).symbolEffect(.pulse, options: .repeating)
                    } else {
                        Image(systemName: "circle").foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 6, weight: .bold))
                .help(ActivityBadge.words(a, now: ctx.date))
                .accessibilityLabel(ActivityBadge.words(a, now: ctx.date))
            }
        }
    }
}

/// The session header's state: Working, Idle 12 min, Ended.
struct ActivityBadge: View {
    let session: AgentSession
    var said: AgentSession.Activity?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { ctx in
            let a = said ?? session.activity(now: ctx.date)
            HStack(spacing: 4) {
                if a == .working { PulseDot(color: .exec) }
                Text(Self.short(a, now: ctx.date))
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(a == .working ? .primary : .secondary)
            .padding(.horizontal, 7).padding(.vertical, 1)
            .background(Capsule().fill(a == .working ? DS.selectionFill : DS.insetFill))
            .liveGlow(a == .working, in: Capsule())
            .help(Self.words(a, now: ctx.date))
        }
        .fixedSize()
    }

    static func short(_ a: AgentSession.Activity, now: Date) -> String {
        switch a {
        case .working: "Working"
        case .idle(let since): "Idle " + idle(now.timeIntervalSince(since))
        case .ended: "Ended"
        }
    }

    static func words(_ a: AgentSession.Activity, now: Date) -> String {
        switch a {
        case .working: "Working: running a call, thinking, or it touched a file in the last seconds"
        case .idle(let since): "Running, idle for \(idle(now.timeIntervalSince(since))): waiting for you or thinking"
        case .ended: "Ended"
        }
    }

    static func idle(_ s: TimeInterval) -> String {
        let m = Int(s / 60)
        return m < 1 ? "\(Int(s)) s" : m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min"
    }
}

