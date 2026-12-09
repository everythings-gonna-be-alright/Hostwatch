import SwiftUI

/// A session's slim band: who, what about, what it is doing now, the views, and what you can do with it.
struct AgentSessionHeader: View {
    let session: AgentSession
    let events: [ActivityEvent]
    let said: AgentSession.Activity?
    let entries: [TranscriptEntry]
    let traveling: Bool
    let actions: HUDActions
    let showEvents: () -> Void
    let desk: AgentDesk
    @ObservedObject var pausing: AgentPause
    @ObservedObject var state: AgentsState

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .center, spacing: DS.Space.m) {
                AgentBadge(agent: session.agent, size: 28)
                who.frame(minWidth: 380, maxWidth: .infinity, alignment: .leading).layoutPriority(-1)
                // Whole with the sidebar folded, the views as icons beside it, all icons when it gets tighter still.
                ViewThatFits(in: .horizontal) {
                    controls(iconViews: false, compact: false)
                    controls(iconViews: true, compact: false)
                    controls(iconViews: true, compact: true)
                }
            }
            pausedLine
            if let problem = pausing.problem[session.id], !traveling {
                HStack(spacing: DS.Space.s) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DS.attention)
                    Text(problem).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: DS.Space.s)
                    Button("OK") { pausing.clearProblem(session.id) }.buttonStyle(.glass).controlSize(.small)
                }
            }
        }
        .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.m)
        .cardSurface(DS.Radius.card, tint: pausing.isPaused(session.id) ? DS.attention.opacity(0.10) : nil)
        .accessibilityElement(children: .contain)
    }

    private var who: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: DS.Space.s) {
                Text(session.topic).font(.headline).lineLimit(1)
                ActivityBadge(session: session, said: said, paused: pausing.isPaused(session.id))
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
                Text(SessionDetail.verb(e)).font(.caption.weight(.medium))
                Text(SessionDetail.object(e)).font(.system(size: 11, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                Text(Date(timeIntervalSince1970: e.ts), style: .relative).font(.caption).foregroundStyle(.tertiary)
                    .monospacedDigit().fixedSize()
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Controls

    private func controls(iconViews: Bool, compact: Bool) -> some View {
        HStack(spacing: DS.Space.s) {
            IconSegments(selection: $state.view, items: [
                .init(value: .trace, title: "Trace", symbol: "list.bullet.rectangle",
                      help: "Trace: each prompt with what the agent thought, said and did, and what the Mac saw for each tool call"),
                .init(value: .timeline, title: "Timeline", symbol: "chart.bar.xaxis",
                      help: "Timeline: a lane per command over time, with what each read, wrote and reached"),
                .init(value: .graph, title: "Graph", symbol: "point.3.filled.connected.trianglepath.dotted",
                      help: "Graph: the agent, its commands and what they touched, joined by lines"),
                .init(value: .changes, title: "Changes", symbol: "plus.forwardslash.minus",
                      help: "Changes: the files it created, edited or deleted, with the difference"),
            ], compact: iconViews)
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
