import SwiftUI

/// One session: its band, what needs a look, and the view you picked.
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
    let desk: AgentDesk
    /// All Sessions' row becomes the header, and back.
    let hero: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var still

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

    private func lanes(_ query: String) -> [AgentLane] {
        state.timelineMemo.value([AnyHashable(session.id), revision, events.count, query], live: true, every: Self.pause, steady: steady) {
            let all = AgentTimeline.build(events, agentPid: session.id, project: session.cwd)
            return query.isEmpty ? all : AgentTimeline.filter(all, query)
        }
    }

    /// Made from the by-command tree, searched by its words. Your prompts lead to the commands they ran, from the same
    /// trace the Trace tab shows.
    private func graph(_ query: String) -> AgentGraph {
        let turns = transcript.path == nil ? [] : turns(query)
        return state.graphMemo.value([AnyHashable(session.id), revision, events.count, transcript.revision, query], live: true,
                                     every: Self.pause, steady: steady) {
            let byCommand = AgentActivity.tree(events, agentPid: session.id, mode: .process, project: session.cwd)
            var g = AgentGraph.build(query.isEmpty ? byCommand : AgentActivity.filter(byCommand, query))
            g.lead(from: turns)
            return g
        }
    }

    /// What you picked goes along from view to view: the same call, as each draws it.
    private func carry(from old: AgentPage, to new: AgentPage, _ query: String) {
        if old == .graph, let id = state.graphSelection {
            let g = graph(query)
            if state.pinned.flatMap(g.box) != id, let e = g.event(of: id) { state.pinned = e }
        }
        if old == .changes, state.changes.yours, let path = state.changes.selected, state.pinned?.target != path,
           let e = events.filter({ $0.target == path && $0.kind == .file && $0.extra.contains("w") }).max(by: { $0.ts < $1.ts }) {
            state.pinned = e
        }
        let placed = state.takePlaced()
        guard let e = state.pinned else { return }
        switch new {
        case .trace:
            if !placed { state.show(inTrace: [e]) }
        case .timeline:
            if let p = state.promptSpan, e.ts < p.start || e.ts > p.end ?? .infinity { state.promptSpan = nil }
            let end = traveling || !session.isLive ? newest : Date().timeIntervalSince1970
            state.windowEdge = AgentTimeline.edge(for: e.ts, range: state.range, sessionStart: session.started.timeIntervalSince1970,
                                                  end: end, edge: state.windowEdge)
            state.pinnedLane = AgentTimeline.lane(of: e, in: lanes(query))
        case .graph:
            if let box = graph(query).box(of: e) { state.graphSelection = box; state.allOf = nil }
        case .changes:
            if e.kind == .file, e.extra.contains("w") { state.changes.show(e.target) }
        }
    }

    /// The list's events and what no tool call explains, made again with the trace: each row asks for its own.
    private func look(_ turns: [TraceTurn]) -> AgentLookIndex {
        state.lookMemo.value([AnyHashable(session.id), revision, events.count, turns.count], live: true, every: Self.pause, steady: steady) {
            AgentLookIndex(events: events, turns: turns, project: session.cwd)
        }
    }

    /// Files it wrote: those still in the list, what the session remembers from before, and what its transcript says.
    private var writes: [AgentWrite] {
        var list: [String: AgentWrite] = [:]
        for e in events { AgentWrite.add(e, to: &list) }
        if !traveling {
            list.merge(desk.sessions.writes[session.id] ?? [:]) { a, b in a.count > b.count ? a : b }
            // Right after a switch the transcript is still the other session's.
            if transcript.path == desk.sessions.transcriptPath(of: session) {
                list.merge(AgentWrite.said(transcript.entries, since: session.started)) { a, b in a.last >= b.last ? a : b }
            }
        }
        return Array(list.values)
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

    /// What makes a list new at once rather than after the pause: another session or another search.
    private var steady: AnyHashable { [AnyHashable(session.id), search, traveling] }

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespaces)
        VStack(alignment: .leading, spacing: DS.Space.s) {
            AgentSessionHeader(session: session, events: events, entries: transcript.path == nil ? [] : transcript.entries,
                               revision: transcript.revision, traveling: traveling,
                               actions: actions, showEvents: showEvents, desk: desk, pausing: desk.pause, hero: hero, state: state)
            // What no tool call explains needs the trace's prompts: made only when there is something to mark.
            let explained = transcript.path != nil && query.isEmpty && !(session.findings ?? []).isEmpty
            AgentLookPanel(session: session, index: look(explained ? turns(query) : []), hasTranscript: transcript.path != nil, traveling: traveling,
                           actions: actions, desk: desk, limits: desk.limits, undo: desk.undo, state: state, hover: state.lookHover)
            switch state.view {
            case .trace:
                AgentTraceView(turns: turns(query), session: session, hasTranscript: transcript.path != nil,
                               oldest: events.map(\.ts).min() ?? 0, filtered: !query.isEmpty, actions: actions, state: state)
            case .timeline:
                AgentTimelineView(lanes: lanes(query), entries: transcript.entries, said: said, session: session, frozenEnd: traveling || !session.isLive ? newest : nil,
                                  filtered: !query.isEmpty, actions: actions, state: state)
            case .graph:
                AgentGraphView(graph: graph(query), session: session, now: traveling ? newest : Date().timeIntervalSince1970,
                               actions: actions, said: said, words: state.words, state: state, hover: state.graphHover)
            case .changes:
                AgentChangesView(session: session, writes: writes, revision: traveling ? 0 : session.files, filter: query, state: state,
                                 changes: state.changes, showTrace: transcript.path == nil ? nil : { c in
                                     state.show(inTrace: events.filter { $0.target == c.path && $0.extra.contains("w") })
                                 })
            }
        }
        // The lists wait out the pause while events pour in: once they stop, one more redraw shows the latest.
        .animation(still ? nil : .snappy(duration: 0.25), value: state.compact)
        // Nothing to look at: the wish doesn't wait for a later finding to take the keys away from you.
        .onChange(of: state.lookWanted, initial: true) { _, wanted in if wanted, session.warnings == 0 { state.lookWanted = false } }
        .onChange(of: state.view) { old, new in carry(from: old, to: new, query) }
        .task(id: revision) {
            guard session.isLive, !traveling else { return }
            try? await Task.sleep(for: .seconds(Self.pause + 0.2))
            if !Task.isCancelled { state.settle &+= 1 }
        }
    }
}
