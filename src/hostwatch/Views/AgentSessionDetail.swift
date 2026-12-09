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

    /// The list's events and what no tool call explains, made again with the trace: each row asks for its own.
    private func look(_ turns: [TraceTurn]) -> AgentLookIndex {
        state.lookMemo.value([AnyHashable(session.id), revision, events.count, turns.count], live: true, every: Self.pause, steady: steady) {
            AgentLookIndex(events: events, turns: turns, project: session.cwd)
        }
    }

    /// Files it wrote: those still in the list, and what the session remembers from before.
    private var writes: [AgentWrite] {
        var list: [String: AgentWrite] = [:]
        for e in events { AgentWrite.add(e, to: &list) }
        if !traveling { list.merge(desk.sessions.writes[session.id] ?? [:]) { a, b in a.count > b.count ? a : b } }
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
            AgentSessionHeader(session: session, events: events, said: transcriptActivity, entries: transcript.entries, traveling: traveling,
                               actions: actions, showEvents: showEvents, desk: desk, pausing: desk.pause, state: state)
            // What no tool call explains needs the trace's prompts: made only when there is something to mark.
            let explained = transcript.path != nil && query.isEmpty && !(session.findings ?? []).isEmpty
            AgentLookPanel(session: session, index: look(explained ? turns(query) : []), hasTranscript: transcript.path != nil, traveling: traveling,
                           actions: actions, desk: desk, limits: desk.limits, state: state)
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
            case .changes:
                AgentChangesView(session: session, writes: writes, revision: traveling ? 0 : session.files, filter: query, state: state,
                                 changes: state.changes, showTrace: transcript.path == nil ? nil : { c in
                                     state.show(inTrace: events.filter { $0.target == c.path && $0.extra.contains("w") })
                                 })
            }
        }
        // The lists wait out the pause while events pour in: once they stop, one more redraw shows the latest.
        .task(id: revision) {
            guard session.isLive, !traveling else { return }
            try? await Task.sleep(for: .seconds(Self.pause + 0.2))
            if !Task.isCancelled { state.settle &+= 1 }
        }
    }
}
