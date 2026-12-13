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
        let warned = sessions.shown.filter { $0.warnings > 0 }.count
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
    let feed: LiveFeed                      // not observed: followed only on screen (`followsWhileShown`)
    let store: AgentSessions
    @StateObject private var pulse = Pulse()
    @ObservedObject var travel: TimeTravel
    let traveling: Bool
    let replayed: () -> [AgentSession]
    let search: String
    let actions: HUDActions
    @ObservedObject var state: AgentsState
    @ObservedObject var desk: AgentDesk
    let showEvents: (AgentSession) -> Void

    var body: some View {
        let _ = pulse.beat
        let history = feed.history
        // Live: only the agents running now, an ended session leaves the sidebar, a one-off that did nothing never joins.
        AgentsView(sessions: traveling ? replayed() : store.shown, looking: !traveling && !store.looked,
                   recent: traveling ? [] : Array(store.sessions.filter { !$0.isLive && ($0.pids.count > 1 || !$0.title.isEmpty) }
                       .sorted { ($0.ended ?? $0.lastSeen) > ($1.ended ?? $1.lastSeen) }.prefix(5)),
                   events: traveling ? travel.listed : history,
                   belongs: traveling ? { e, s in s.pids.contains(e.pid) } : { e, s in s.owns(e.session) },
                   revision: traveling ? travel.revision : max(history.first?.seq ?? 0, history.last?.seq ?? 0),
                   traveling: traveling, search: search, actions: actions, showEvents: showEvents,
                   transcriptPath: { store.transcriptPath(of: $0) }, state: state, desk: desk, pausing: desk.pause)
            .followsWhileShown(pulse, [feed.objectWillChange, store.objectWillChange])
            // A notification about an agent was clicked.
            .onChange(of: desk.wanted, initial: true) { _, id in
                guard let id else { return }
                state.overview = false
                state.selected = id
                desk.wanted = nil
            }
            .onChange(of: desk.wantedPage, initial: true) { _, page in
                guard let page else { return }
                state.overview = false
                state.view = page
                desk.wantedPage = nil
            }
            .onChange(of: desk.wantedAll, initial: true) { _, wanted in
                guard wanted else { return }
                state.overview = true
                desk.wantedAll = false
            }
            .onChange(of: desk.wantedLook, initial: true) { _, wanted in
                guard wanted else { return }
                state.overview = false
                state.lookWanted = true
                desk.wantedLook = false
            }
    }
}

/// Events ▸ Agents: the sessions in a sidebar that folds to a rail, as Protection's does, and the selected one beside
/// it: its trace, its timeline and its graph.
struct AgentsView: View {
    let sessions: [AgentSession]
    @Environment(\.tabOnScreen) private var transcriptShown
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
    let desk: AgentDesk
    @ObservedObject var pausing: AgentPause
    /// The sessions' sidebar, or its rail: remembered between launches, and the menu's ⌃⌘S changes it too.
    @AppStorage(AgentsView.sidebarKey) private var sidebarShown = true
    @Namespace private var hero
    @Environment(\.accessibilityReduceMotion) private var still
    /// A row of All Sessions growing into the session's header. Reduce Motion: it is just there.
    private var grow: Animation? { still ? nil : .snappy(duration: 0.35) }
    nonisolated static let sidebarKey = "agentsSidebar"
    static var sidebarOpen: Bool {
        get { UserDefaults.standard.object(forKey: sidebarKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: sidebarKey) }
    }

    /// What the transcript on screen says the shown session is doing: truer than its last command (it may think for
    /// a minute without touching a file).
    private var said: AgentSession.Activity? {
        guard let c = current, c.isLive, !traveling,
              let live = AgentTrace.live(entries: state.transcript.of(c.id).entries) else { return nil }
        if case .waiting(let since) = live { return .idle(since: Date(timeIntervalSince1970: since)) }
        return .working
    }

    /// Any other session's, from its transcript's end, read every ten seconds.
    private func activity(_ s: AgentSession) -> AgentSession.Activity? {
        if s.id == current?.id, let said { return said }
        return traveling ? nil : AgentBrief.activity(desk.sessions.turns[s.id])
    }

    /// The session you picked, found through a restart (its earlier process ids), else the one active last.
    private var current: AgentSession? {
        state.selected.flatMap { id in sessions.first { $0.owns(id) } } ?? sessions.max { $0.lastSeen < $1.lastSeen }
    }

    /// The session's events, its earlier processes' given its id: a restarted session reads as one agent.
    private func events(of s: AgentSession) -> [ActivityEvent] {
        let fine = desk.sessions.fine
        let key: [AnyHashable] = [s.id, revision, events.count, s.pids.count, s.formerIDs ?? [], fine.count(s.projectRoot), traveling]
        return state.eventsMemo.value(key, live: true) {
            // What you called fine is marked, so the trace, the timeline and the graph agree with the list.
            let own = events.filter { belongs($0, s) }
            let judged = traveling ? AgentChain.marked(own, agents: Set([s.id] + (s.formerIDs ?? []))) : own
            let mine = fine.quieted(judged, project: s.projectRoot, cwd: s.cwd)
            guard let former = s.formerIDs, !former.isEmpty else { return mine }
            let old = Set(former)
            return mine.map { $0.renumbered(old, as: s.id) }
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.s) {
            if !sessions.isEmpty {
                if sidebarShown { sessionSidebar } else { sessionRail }
            }
            if state.overview, !sessions.isEmpty {
                AgentsOverview(sessions: ordered, traveling: traveling, transcriptPath: transcriptPath, desk: desk, pausing: pausing,
                               tokens: desk.tokens, hero: hero) { s in
                    withAnimation(grow) {
                        pick(s)
                        state.overview = false
                    }
                }
                .transition(.opacity)
            } else if let current {
                SessionDetail(session: current, events: events(of: current), revision: revision,
                              traveling: traveling, search: search, actions: actions, showEvents: { showEvents(current) },
                              state: state, transcript: state.transcript, desk: desk, hero: hero)
                    .transition(.opacity)
            } else {
                empty.frame(maxWidth: .infinity, maxHeight: .infinity).listCard()
            }
        }
        .padding(.bottom, DS.Space.m)
        .task(id: "\(current?.id ?? 0)|\(current?.isLive == true)|\(traveling)|\(transcriptShown)") { await followTranscript() }
        // The one shown stays shown: picked for you once, it doesn't follow whichever agent acted last.
        .onChange(of: current?.id, initial: true) { _, id in
            if let id, !sessions.contains(where: { s in state.selected.map(s.owns) == true }) { state.selected = id }
        }
        .onDisappear { state.transcript.stop() }
    }

    /// Reads the shown session's transcript. Claude Code writes it a moment after it starts: a live session without
    /// one looks again every 5 s.
    private func followTranscript() async {
        // Off screen (kept alive by PageDeck, so no onDisappear): nothing is read for nobody.
        guard transcriptShown else { state.transcript.stop(); return }
        guard let s = current else { state.transcript.follow(nil, live: false); return }
        while !Task.isCancelled {
            let path = transcriptPath(s)
            state.transcript.follow(path, live: s.isLive && !traveling, of: s.id)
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
                Text("Sessions").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                SidebarCollapseButton(collapsed: false) { toggleSidebar() }
            }
            .padding(.leading, 18)
            .padding(.trailing, 8)
            .padding(.top, 10)
            List(selection: Binding<Int?>(get: { state.overview ? Self.all : current?.id }, set: choose)) {
                Label("All Sessions", systemImage: "square.grid.2x2").font(.callout).padding(.vertical, 4).tag(Self.all)
                    .help("Every session on one page: working or waiting, time, tokens and what needs a look")
                ForEach(sections, id: \.section) { group in
                    Section(group.section.title) {
                        ForEach(group.sessions) { s in
                            SessionRow(session: s, said: activity(s), paused: pausing.isPaused(s.id)).tag(s.id)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .accessibilityLabel(traveling ? "Sessions in the Time Travel window" : "Agent sessions")
            // ↑↓ pick a session, ↩ goes on to what needs a look in it.
            .onKeyPress(.return) {
                guard let c = current, !state.overview, c.warnings > 0 else { return .ignored }
                state.lookWanted = true
                return .handled
            }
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
                    RailButton(symbol: "square.grid.2x2", title: "All Sessions", selected: state.overview) { choose(Self.all) }
                    ForEach(ordered) { s in
                        SessionRailButton(session: s, selected: !state.overview && s.id == current?.id, said: activity(s),
                                          paused: pausing.isPaused(s.id)) { choose(s.id) }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func toggleSidebar() {
        withAnimation(.snappy(duration: 0.22)) { sidebarShown.toggle() }
    }

    /// The sidebar's All Sessions row: no process has this id.
    private static let all = -1

    private func choose(_ id: Int?) {
        guard let id else { return }
        let turns = state.overview != (id == Self.all)
        withAnimation(turns ? grow : nil) {
            state.overview = id == Self.all
            if let s = ordered.first(where: { $0.id == id }) { pick(s) }
        }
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
        state.lookAll = false
        state.lookSelected = nil
        state.lookPreview = nil
        state.lookWanted = false
        state.compact = false
    }

    /// Who needs you on top, then who works, then who waits: the top of the list is always the next thing to do. Newest
    /// first in each, so a session moves only when its state changes.
    private var sections: [(section: AgentSidebarSection, sessions: [AgentSession])] {
        AgentSidebarSection.group(sessions) { !pausing.isPaused($0.id) && (activity($0) ?? $0.activity()) == .working }
    }

    /// The sections in one list: the rail, All Sessions and the keys go by it.
    private var ordered: [AgentSession] { sections.flatMap(\.sessions) }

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
            Image(systemName: "sparkles").font(DS.Face.empty).foregroundStyle(.secondary)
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

/// One session in the sidebar: its topic in bold, then its maker's small mark with where it works and when, a dot while it runs, and a
/// count of what is worth a look.
private struct SessionRow: View {
    let session: AgentSession
    /// Its state from its transcript, for the one on screen.
    var said: AgentSession.Activity?
    var paused = false

    var body: some View {
        HStack(spacing: DS.Space.s) {
            VStack(alignment: .leading, spacing: 0) {
                // The whole width for the topic: the maker's mark is small, on the line with where and when.
                Text(session.topic).font(.callout.weight(.semibold)).lineLimit(1).truncationMode(.tail)
                HStack(spacing: 4) {
                    AgentBadge(agent: session.agent, size: 11)
                    Text(([session.workplace, Self.started(session.started)].filter { !$0.isEmpty }).joined(separator: " · "))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 0)
            let n = session.warnings
            if n > 0 {
                HStack(spacing: 2) {
                    Image(systemName: "exclamationmark.triangle.fill").font(DS.Face.mark)
                    Text(n.formatted()).font(.caption).monospacedDigit()
                }
                .foregroundStyle(DS.attention)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(n) worth a look")
            }
            ActivityDot(session: session, said: said, paused: paused)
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
    var paused = false
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            AgentBadge(agent: session.agent, size: 20)
                .opacity(selected ? 1 : 0.75)
                .modifier(RailTile(selected: selected, badge: session.warnings, badgeColor: DS.attention))
                .overlay(alignment: .bottomTrailing) { ActivityDot(session: session, said: said, paused: paused).offset(x: -3, y: -3) }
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
