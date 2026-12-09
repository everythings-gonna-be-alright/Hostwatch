import SwiftUI

/// Each finding's events, and the findings the agent's transcript has no tool call for.
struct AgentLookIndex {
    var events: [String: [ActivityEvent]] = [:]
    var loose: Set<String> = []

    init(events list: [ActivityEvent], turns: [TraceTurn], project: String) {
        for e in list { if let f = AgentFindings.of(e, project: project) { events[f.id, default: []].append(e) } }
        loose = Set(turns.flatMap(\.unexplained).compactMap { AgentFindings.of($0, project: project)?.id })
    }
}

/// What in a session needs a look, above its trace: its open stories, then each thing found, the most serious first.
/// Show it, block it or call it fine. A clean session says so in one line.
struct AgentLookPanel: View {
    let session: AgentSession
    let index: AgentLookIndex
    let hasTranscript: Bool
    let traveling: Bool
    let actions: HUDActions
    let desk: AgentDesk
    @ObservedObject var limits: AgentLimitsStore
    @ObservedObject var state: AgentsState
    @AppStorage("agentLookOpen") private var open = true

    /// Rows shown before Show All: the trace below keeps the most of the page.
    static let short = 3

    private struct Row: Identifiable {
        enum What { case story(Story), finding(AgentFinding, unexplained: Bool) }
        let what: What
        var id: String {
            switch what {
            case .story(let s): s.id.uuidString
            case .finding(let f, _): f.id
            }
        }
    }

    private var rows: [Row] {
        let stories = traveling ? [] : desk.stories(of: session).sorted { $0.lastSeen > $1.lastSeen }.map { Row(what: .story($0)) }
        let found = session.findings ?? []
        guard !found.isEmpty else { return stories }
        let loose = index.loose
        let ordered = AgentFindings.ordered(found)
        // Within a kind, what no tool call explains comes first.
        let sorted = AgentFinding.Kind.allCases.flatMap { kind in
            let mine = ordered.filter { $0.kind == kind }
            return mine.filter { loose.contains($0.id) } + mine.filter { !loose.contains($0.id) }
        }
        return stories + sorted.map { Row(what: .finding($0, unexplained: loose.contains($0.id))) }
    }

    var body: some View {
        let rows = self.rows
        if rows.isEmpty {
            HStack(spacing: DS.Space.s) {
                Image(systemName: "checkmark.circle").foregroundStyle(.secondary)
                Text("Nothing unusual").font(.callout)
                Text("No stories, sensitive reads, risky commands or writes outside the project.").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, DS.Space.l)
            .accessibilityElement(children: .combine)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                heading(rows.count)
                if open {
                    let shown = state.lookAll ? rows : Array(rows.prefix(Self.short))
                    if state.lookAll, rows.count > 7 {
                        ScrollView { list(shown) }.frame(height: 300)
                    } else {
                        list(shown)
                    }
                }
            }
            .padding(.vertical, DS.Space.s)
            .cardSurface(DS.Radius.card)
        }
    }

    private func heading(_ n: Int) -> some View {
        HStack(spacing: DS.Space.s) {
            Button { withAnimation(.snappy(duration: 0.2)) { open.toggle() } } label: {
                HStack(spacing: DS.Space.s) {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DS.attention)
                    Text("Needs a Look").font(.callout.weight(.semibold))
                    Text(n.formatted()).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(open ? "Fold the list" : "Show the list")
            Spacer(minLength: DS.Space.s)
            if open, n > Self.short {
                Button(state.lookAll ? "Show Fewer" : "Show All \(n)") { withAnimation(.snappy(duration: 0.2)) { state.lookAll.toggle() } }
                    .buttonStyle(.glass).controlSize(.small)
            }
        }
        .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.xs)
    }

    private func list(_ rows: [Row]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                Divider().padding(.leading, DS.Space.l + 30)
                switch row.what {
                case .story(let s): storyRow(s)
                case .finding(let f, let unexplained): findingRow(f, unexplained: unexplained)
                }
            }
        }
    }

    private func storyRow(_ s: Story) -> some View {
        line(symbol: "link", color: s.severity == .dangerous ? .red : DS.attention, title: s.title, tag: nil,
             program: "Story", what: s.steps.last?.note ?? "", count: 1, last: s.lastSeen, data: false) {
            Button("Open Story") { actions.openStory(s) }.help("The whole chain, step by step. Decide there, and it leaves this list")
        }
    }

    private func findingRow(_ f: AgentFinding, unexplained: Bool) -> some View {
        let seen = index.events[f.id] ?? []
        return line(symbol: Self.symbol(f.kind), color: f.kind == .threat ? .red : DS.attention,
                    title: f.reason.prefix(1).uppercased() + f.reason.dropFirst(), tag: unexplained ? "No tool call explains it" : nil,
                    program: f.program, what: f.what, count: f.count, last: Date(timeIntervalSince1970: f.last), data: true) {
            if !seen.isEmpty {
                Button(hasTranscript ? "Show in Trace" : "Show in Timeline") { show(seen) }
                    .help(hasTranscript ? "The prompt and the tool call it came from" : "Where it happened, over time")
            } else if !traveling {
                Button("Show in Time Travel") { actions.showInTimeline(Date(timeIntervalSince1970: f.last)) }
                    .help("It is no longer in the live list. The recorded history has it")
            }
            if !traveling {
                if desk.isBlocked(f, in: session) {
                    Text("Blocked").font(.caption).foregroundStyle(.secondary)
                } else if let words = desk.blockWords(f, in: session) {
                    Button("Block") { desk.block(f, in: session) }.help(words)
                }
                Button("Fine") { withAnimation(.snappy(duration: 0.2)) { desk.fine(f, in: session) } }
                    .help(session.projectRoot.isEmpty ? "Expected: it leaves this list"
                          : "Expected here: it leaves this list, now and in later sessions of this project. Protection and stories don't change")
            }
        }
    }

    private func line<Buttons: View>(symbol: String, color: Color, title: String, tag: String?, program: String, what: String, count: Int,
                                     last: Date, data: Bool, @ViewBuilder buttons: () -> Buttons) -> some View {
        HStack(spacing: DS.Space.m) {
            SymbolTile(symbol: symbol, color: color, size: 20)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: DS.Space.s) {
                    Text(title).font(.callout).lineLimit(1).truncationMode(.tail)
                    if let tag {
                        Text(tag).font(.caption2).foregroundStyle(.secondary)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(DS.insetFill)).fixedSize()
                            .help("The agent's transcript has no tool call for it. A hook, a server it started, or something hidden in a script")
                    }
                }
                HStack(spacing: 6) {
                    Text(program).font(.caption).fixedSize()
                    Text(what).font(data ? .system(size: 11, design: .monospaced) : .caption).lineLimit(1).truncationMode(.middle)
                    if count > 1 { Text("\(count.formatted()) times").font(.caption).monospacedDigit().fixedSize() }
                    Text(RelativeDateTimeFormatter.short.localizedString(for: last, relativeTo: Date())).font(.caption).fixedSize()
                }
                .foregroundStyle(.secondary)
            }
            .help(what)
            Spacer(minLength: DS.Space.s)
            HStack(spacing: DS.Space.s) { buttons() }
                .buttonStyle(.glass).controlSize(.small).fixedSize()
        }
        .padding(.horizontal, DS.Space.l).padding(.vertical, 6)
        .accessibilityElement(children: .contain)
    }

    private func show(_ seen: [ActivityEvent]) {
        if hasTranscript { state.show(inTrace: seen); return }
        guard let e = seen.max(by: { $0.ts < $1.ts }) else { return }
        state.pinned = e
        state.pinnedLane = e.name
        state.windowEdge = e.ts + 60
        state.view = .timeline
    }

    static func symbol(_ kind: AgentFinding.Kind) -> String {
        switch kind {
        case .threat: "exclamationmark.octagon.fill"
        case .stopped: "hand.raised.fill"
        case .secret: "key.fill"
        case .risky: "terminal.fill"
        case .beacon: "dot.radiowaves.left.and.right"
        case .outside: "folder.fill"
        }
    }
}
