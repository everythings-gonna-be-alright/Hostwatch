import SwiftUI

/// Every session on one page: which work, which wait for you, what each used and what needs a look. A click opens one.
struct AgentsOverview: View {
    let sessions: [AgentSession]
    let traveling: Bool
    let transcriptPath: (AgentSession) -> String?
    let desk: AgentDesk
    @ObservedObject var pausing: AgentPause
    @ObservedObject var tokens: AgentTokens
    let hero: Namespace.ID
    let pick: (AgentSession) -> Void
    @Environment(\.tabOnScreen) private var onScreen
    @ObservedObject private var light = Spotlight.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            totals.padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.m)
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(sessions) { s in
                        row(s).spotlit(light.lights(agent: s.id), room: -DS.Space.xs)
                        Divider().padding(.leading, DS.Space.l + 36)
                    }
                }
            }
            .clearsAskBar()
            .scrollsToSpotlight(sessions.first { light.lights(agent: $0.id) }.map { AnyHashable($0.id) })
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .listCard()
        // Only while you look: a long transcript takes a moment the first time, then only what was added is read.
        .task(id: "\(sessions.map { "\($0.id)" }.joined(separator: ","))|\(onScreen)|\(traveling)") {
            while onScreen, !traveling, !Task.isCancelled {
                await tokens.read(sessions.compactMap { s in transcriptPath(s).map { (s.id, $0) } })
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    /// Its transcript's word, as in the sidebar and the menu bar.
    private func said(_ s: AgentSession) -> AgentSession.Activity? { traveling ? nil : AgentBrief.activity(desk.sessions.turns[s.id]) }

    private var totals: some View {
        let look = sessions.map(\.warnings).reduce(0, +)
        let used = tokens.counts.values.reduce(TokenUsage()) { $0 + $1.usage }
        let working = sessions.filter { $0.isLive && !pausing.isPaused($0.id) && (said($0) ?? $0.activity(now: Date())) == .working }.count
        return HStack(spacing: DS.Space.xl) {
            figure("\(sessions.count)", sessions.count == 1 ? "session" : "sessions")
            if !traveling { figure("\(working)", "working now") }
            if !traveling, !used.isEmpty { figure(TokenUsage.short(used.total), tokens.counts.values.contains(where: \.partial) ? "tokens at least" : "tokens") }
            figure("\(look)", look == 1 ? "thing needs a look" : "things need a look", attention: look > 0)
            Spacer(minLength: 0)
        }
    }

    private func figure(_ value: String, _ name: String, attention: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(attention ? DS.attention : Color.primary)
            Text(name).font(.callout).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ s: AgentSession) -> some View {
        let paused = pausing.isPaused(s.id)
        return HStack(spacing: DS.Space.m) {
            Button { pick(s) } label: {
                HStack(spacing: DS.Space.m) {
                    AgentBadge(agent: s.agent, size: 24).matchedGeometryEffect(id: AgentHero.badge(s.id), in: hero)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: DS.Space.s) {
                            Text(s.topic).font(.callout.weight(.medium)).lineLimit(1)
                                .matchedGeometryEffect(id: AgentHero.title(s.id), in: hero, properties: .position, anchor: .leading)
                            ActivityBadge(session: s, said: said(s), paused: paused)
                        }
                        Text(s.workplace.isEmpty ? s.agent.title : s.workplace).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: DS.Space.m)
                    cell(Self.ran(s), "ran for", width: 74)
                    if !traveling { tokenCell(s) }
                    cell(s.launches.formatted(), "commands", width: 70)
                    cell(s.files.formatted(), "file opens", width: 70)
                    cell(s.destinations.count.formatted(), "sites", width: 46)
                    cell(s.warnings.formatted(), "to look at", width: 62, attention: s.warnings > 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open this session")
            if s.isLive, !traveling {
                Button { desk.pauseOrResume(s) } label: { Image(systemName: paused ? "play.fill" : "pause.fill").frame(width: 14, height: 14) }
                    .buttonStyle(.glass).controlSize(.small)
                    .disabled(pausing.stopping.contains(s.id))
                    .help(paused ? "Resume \(s.topic)" : "Pause \(s.topic) and everything it started")
                    .accessibilityLabel(paused ? "Resume" : "Pause")
            }
        }
        .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.s)
        .background { Color.clear.matchedGeometryEffect(id: AgentHero.card(s.id), in: hero) }
    }

    private func tokenCell(_ s: AgentSession) -> some View {
        let c = tokens.counts[s.id]
        return cell(c.map { ($0.partial ? "≥ " : "") + TokenUsage.short($0.usage.total) } ?? "–", "tokens", width: 70)
            .help(c.map { ($0.partial ? "A very long conversation: only its last part was counted. " : "") + TokenTag.words($0.usage, total: true) }
                  ?? (transcriptPath(s) == nil ? "Hostwatch reads tokens from Claude Code's transcripts only" : "Reading its transcript…"))
    }

    private func cell(_ value: String, _ name: String, width: CGFloat, attention: Bool = false) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(value).font(.callout).monospacedDigit().lineLimit(1).foregroundStyle(attention ? DS.attention : Color.primary)
            Text(name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: width, alignment: .trailing)
        .accessibilityElement(children: .combine)
    }

    static func ran(_ s: AgentSession, now: Date = Date()) -> String { ActivityBadge.idle((s.ended ?? now).timeIntervalSince(s.started)) }
}
