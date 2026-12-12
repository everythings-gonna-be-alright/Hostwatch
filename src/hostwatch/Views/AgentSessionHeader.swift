import SwiftUI

/// A session's slim band: its topic, one sentence that answers "is everything all right?", the views, and what you can
/// do with it. The rest waits behind Details. Scrolled into the trace, it is one line.
struct AgentSessionHeader: View {
    let session: AgentSession
    let events: [ActivityEvent]
    let entries: [TranscriptEntry]
    /// Moved by each read of the transcript, for the sentence's memo.
    let revision: Int
    let traveling: Bool
    let actions: HUDActions
    let showEvents: () -> Void
    let desk: AgentDesk
    @ObservedObject var pausing: AgentPause
    let hero: Namespace.ID
    @ObservedObject var state: AgentsState

    private var compact: Bool { state.compact && state.view == .trace }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .center, spacing: DS.Space.m) {
                AgentBadge(agent: session.agent, size: compact ? 16 : 20)
                    .matchedGeometryEffect(id: AgentHero.badge(session.id), in: hero)
                who.frame(minWidth: 300, maxWidth: .infinity, alignment: .leading).layoutPriority(-1)
                // Whole with the sidebar folded, the views as icons beside it, all icons when it gets tighter still.
                ViewThatFits(in: .horizontal) {
                    controls(iconViews: false, compact: false)
                    controls(iconViews: true, compact: false)
                    controls(iconViews: true, compact: true)
                }
            }
            if !compact { pausedLine }
            if let problem = pausing.problem[session.id], !traveling {
                HStack(spacing: DS.Space.s) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DS.attention)
                    Text(problem).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: DS.Space.s)
                    Button("OK") { pausing.clearProblem(session.id) }.buttonStyle(.glass).controlSize(.small)
                }
            }
        }
        .padding(.horizontal, DS.Space.l).padding(.vertical, compact ? DS.Space.s : DS.Space.m)
        // The card alone grows out of the row: its controls would squeeze on the way.
        .background {
            Color.clear.cardSurface(DS.Radius.card, tint: pausing.isPaused(session.id) ? DS.attention.opacity(0.10) : nil)
                .matchedGeometryEffect(id: AgentHero.card(session.id), in: hero)
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: The answer

    private var who: some View {
        let layout = compact ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: DS.Space.m))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
        return layout {
            Text(session.topic).font(.headline).lineLimit(1).truncationMode(.tail)
                .matchedGeometryEffect(id: AgentHero.title(session.id), in: hero, properties: .position, anchor: .leading)
            sentence.layoutPriority(1)
        }
    }

    private var sentence: some View {
        // The turn moves only with the transcript, the words with the clock.
        let turn = state.turnMemo.value([AnyHashable(session.id), revision], live: true) { AgentBrief.turn(entries) }
        return TimelineView(.periodic(from: .now, by: 5)) { ctx in
            let doing = AgentBrief.doing(session, turn: turn ?? desk.sessions.turns[session.id], pausedSince: pausing.paused[session.id]?.since, traveling: traveling, now: ctx.date)
            HStack(spacing: DS.Space.s) {
                if case .working = doing { PulseDot(color: .exec) }
                Text(AgentBrief.state(doing, now: ctx.date) + ".").monospacedDigit()
                if session.warnings > 0 {
                    Text(AgentBrief.look(session.warnings) + ".").foregroundStyle(DS.attention)
                } else {
                    Text(AgentBrief.look(0) + ".").help("No stories, sensitive reads, risky commands or writes outside the project")
                }
                detailsButton
            }
            .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            .accessibilityElement(children: .contain)
        }
    }

    private var detailsButton: some View {
        Button { state.details.toggle() } label: {
            Image(systemName: "info.circle").frame(width: 18, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("What you asked last, what it does now, and where it runs")
        .accessibilityLabel("Details")
        .popover(isPresented: $state.details, arrowEdge: .bottom) {
            AgentSessionFacts(session: session, events: events, entries: entries).hostwatchStyle()
        }
    }

    /// Why it stands still, and the one thing the terminal may need after.
    @ViewBuilder private var pausedLine: some View {
        if let p = pausing.paused[session.id], !traveling {
            HStack(spacing: DS.Space.s) {
                Image(systemName: "pause.circle.fill").foregroundStyle(DS.attention)
                VStack(alignment: .leading, spacing: 1) {
                    Text((p.why.map { "Paused by Hostwatch: \($0)" } ?? "Paused by you")
                         + " · \(p.count) program\(p.count == 1 ? "" : "s") frozen since \(p.since.formatted(date: .omitted, time: .shortened))")
                        .font(.callout.weight(.medium)).lineLimit(2)
                    Text(p.needsFG ? "Nothing it started runs until you resume. After that, type fg in its terminal."
                         : "Nothing it started runs until you resume. A request to the AI that waits too long is sent again.")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Controls

    private func controls(iconViews: Bool, compact: Bool) -> some View {
        HStack(spacing: DS.Space.s) {
            IconSegments(selection: $state.view, items: AgentPage.allCases.map {
                .init(value: $0, title: $0.title, symbol: $0.symbol, help: "\($0.title) (⌥\($0.rawValue)): \($0.help)")
            }, compact: iconViews)
            if session.isLive, !traveling { pauseAndStop(compact: compact) }
            if !compact {
                Button(action: ask) { Label("Ask AI…", systemImage: "sparkles") }.help(Self.askHelp)
            }
            Menu {
                if compact { Button("Ask AI…", systemImage: "sparkles", action: ask) }
                Button("Show in Events", systemImage: "list.bullet", action: showEvents)
                if !session.projectRoot.isEmpty, session.projectRoot != AppPaths.userHome {
                    Divider()
                    Button("Project Limits…", systemImage: "hand.raised") { desk.openLimits(session.projectRoot) }
                }
            } label: { Image(systemName: "ellipsis").frame(width: 16, height: 14) }
                .menuStyle(.button).menuIndicator(.hidden)
                .help("Show in Events, and what agents in this project may open and reach")
                .accessibilityLabel("More")
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .fixedSize()
    }

    private static let askHelp = "Did this agent do anything risky? The AI reads every command, file and connection of the session"
    private func ask() { actions.askAgent(session, events, entries) }

    @ViewBuilder private func pauseAndStop(compact: Bool) -> some View {
        let paused = pausing.isPaused(session.id), stopping = pausing.stopping.contains(session.id)
        Button { desk.pauseOrResume(session) } label: {
            words(paused ? "Resume" : "Pause", paused ? "play.fill" : "pause.fill", compact: compact)
        }
        .disabled(stopping)
        .help(paused ? "Let the agent and everything it started go on"
              : "Freeze the agent and everything it started. Nothing is lost: Resume goes on from the same point")
        Button { desk.askToStop(session) } label: { words(stopping ? "Stopping…" : "Stop…", "stop.fill", compact: compact) }
            .disabled(stopping)
            .help("End the agent and everything it started. Asks first")
    }

    @ViewBuilder private func words(_ title: String, _ symbol: String, compact: Bool) -> some View {
        if compact { Image(systemName: symbol).frame(width: 14, height: 14).accessibilityLabel(title) } else { Label(title, systemImage: symbol) }
    }
}

/// What a session's row in All Sessions and its header share: one becomes the other.
enum AgentHero {
    static func badge(_ id: Int) -> String { "badge|\(id)" }
    static func title(_ id: Int) -> String { "title|\(id)" }
    static func card(_ id: Int) -> String { "card|\(id)" }
}

/// Behind Details: what you asked last, what it does now, and the session's facts.
private struct AgentSessionFacts: View {
    let session: AgentSession
    let events: [ActivityEvent]
    let entries: [TranscriptEntry]

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: DS.Space.m, verticalSpacing: DS.Space.s) {
            if let asked = session.lastPrompt { row("Last asked") { Text(asked).lineLimit(6).fixedSize(horizontal: false, vertical: true) } }
            if let e = events.max(by: { ($0.ts, $0.seq) < ($1.ts, $1.seq) }) {
                row("Latest") {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            KindTile(kind: e.kind, size: 14)
                            Text(SessionDetail.verb(e))
                            Text(Date(timeIntervalSince1970: e.ts), style: .relative).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Text(SessionDetail.object(e)).font(DS.Face.data).lineLimit(2).truncationMode(.middle)
                    }
                }
            }
            if !session.place.isEmpty { row("Project") { Text(session.place) } }
            if !session.branch.isEmpty { row("Branch") { Text(session.branch).font(DS.Face.data) } }
            row("Started") { Text(session.started.formatted(date: .abbreviated, time: .shortened)) }
            row("So far") { Text(counts) }
            let spent = AgentTranscript.usage(entries)
            if !spent.isEmpty { row("Tokens") { Text(TokenTag.words(spent, total: true)) } }
        }
        .font(.callout)
        .textSelection(.enabled)
        .padding(DS.Space.l)
        .frame(width: 420, alignment: .leading)
    }

    private func row<V: View>(_ name: String, @ViewBuilder _ value: () -> V) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            value().frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var counts: String {
        func n(_ count: Int, _ one: String, _ many: String) -> String { "\(count.formatted()) \(count == 1 ? one : many)" }
        var parts = [n(session.pids.count, "process", "processes"), n(session.files, "file open", "file opens"),
                     n(session.destinations.count, "site", "sites")]
        if session.newPatterns > 0 { parts.append(n(session.newPatterns, "new pattern", "new patterns")) }
        return parts.joined(separator: " · ")
    }
}
