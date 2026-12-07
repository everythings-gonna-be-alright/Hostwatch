import AppKit
import SwiftUI

// Events ▸ Agents ▸ Trace: the session as a story. Each prompt is a card, the newest on top. Inside it, on a rail,
// what the agent thought, said and did, in order, and under each tool call what the Mac saw it cause. What no tool
// call explains closes the card. Key Steps (the default) keeps what changed, reached out or needs a look and folds
// the reading and searching between them; older cards fold to their gist. Everything shows every step.

struct AgentTraceView: View {
    let turns: [TraceTurn]
    let session: AgentSession
    let hasTranscript: Bool
    /// The oldest event the list holds: a call older than it has no activity left to show.
    let oldest: Double
    let filtered: Bool
    let actions: HUDActions
    @ObservedObject var state: AgentsState

    private var shown: [TraceTurn] {
        state.onlyWorthALook ? turns.filter(\.flagged) : turns
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
                .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.s)
            Divider()
            if !hasTranscript {
                noTranscript
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: DS.Space.l) {
                            let newest = turns.last?.id        // the live one, whatever the filter keeps
                            ForEach(shown.reversed()) { turn in
                                TraceTurnCard(turn: turn, newest: turn.id == newest, session: session, oldest: oldest,
                                              actions: actions, state: state)
                            }
                            if state.transcript.skipped && !shown.isEmpty {
                                Label("Earlier prompts are left out: this transcript is too long to read whole.",
                                      systemImage: "clock.arrow.circlepath")
                                    .font(.callout).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .padding(DS.Space.l)
                        .overlay {
                            if shown.isEmpty {
                                Text(empty).font(.callout).foregroundStyle(.secondary).padding(.top, 40)
                            }
                        }
                    }
                    .onChange(of: state.traceFocus) { _, id in
                        guard let id else { return }
                        withAnimation(.snappy(duration: 0.3)) { proxy.scrollTo(id, anchor: .center) }
                    }
                    .onChange(of: state.traceJump) { _, _ in land(proxy) }
                    .onAppear {
                        // Come from a click on the timeline: find what it was, else bring the last step into view.
                        if !state.traceTarget.isEmpty || state.traceTurn != nil { land(proxy) }
                        else if let id = state.traceFocus { DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) } }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .listCard()
    }

    /// Opens the way to the call that caused what you clicked on the timeline (its prompt, the subagent that made
    /// it, the call itself) and scrolls to it: to the prompt first, as a lazy list only knows the rows it has drawn.
    private func land(_ proxy: ScrollViewProxy) {
        if let turn = state.traceTurn {
            // A prompt from the graph: opened, on top.
            state.traceTurn = nil
            state.turnsClosed.remove(turn)
            state.turnsOpen.insert(turn)
            if state.onlyWorthALook, turns.first(where: { $0.id == turn })?.flagged != true { state.onlyWorthALook = false }
            DispatchQueue.main.async { withAnimation(.snappy(duration: 0.3)) { proxy.scrollTo(turn, anchor: .top) } }
            return
        }
        let target = state.traceTarget
        state.traceTarget = []
        guard let spot = AgentTrace.spot(of: target, in: turns) else { return }
        state.traceMarked = Set(target.map(\.id))
        state.turnsClosed.remove(spot.turn)
        state.turnsOpen.insert(spot.turn)
        if state.onlyWorthALook, turns.first(where: { $0.id == spot.turn })?.flagged != true { state.onlyWorthALook = false }
        if let parent = spot.parent { state.traceOpen.insert("call|" + parent) }
        let to: String
        if let call = spot.call {
            state.traceOpen.insert("call|" + call)
            to = call
        } else {
            state.traceOpen.insert("else|" + spot.turn)
            to = "else|" + spot.turn
        }
        state.traceFocus = to
        DispatchQueue.main.async {
            proxy.scrollTo(spot.turn, anchor: .top)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                withAnimation(.snappy(duration: 0.3)) { proxy.scrollTo(to, anchor: .center) }
            }
        }
    }

    private var empty: String {
        if filtered { return "Nothing in this session matches the search." }
        if state.onlyWorthALook { return "Nothing in this session was worth a look." }
        return "The transcript has no prompts yet."
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: DS.Space.m) {
            IconSegments(selection: $state.traceEverything, items: [
                .init(value: false, title: "Key Steps", symbol: "scope",
                      help: "What changed files, reached out or needs a look. Reading, searching and thinking fold into one line"),
                .init(value: true, title: "Everything", symbol: "list.bullet",
                      help: "Every step: reasoning, replies and each tool call"),
            ])
            Toggle(isOn: $state.onlyWorthALook) { Label("Worth a Look", systemImage: "exclamationmark.triangle") }
                .help("Only the prompts where something was worth a look")
            if state.traceEverything {
                Toggle(isOn: $state.showReasoning) { Label("Reasoning", systemImage: "brain") }
                    .help("Show what the agent thought before it acted")
                Toggle(isOn: $state.showReplies) { Label("Replies", systemImage: "text.bubble") }
                    .help("Show what the agent wrote back")
            }
            Spacer(minLength: DS.Space.s)
            Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1).layoutPriority(-1)
            let spent = AgentTranscript.usage(state.transcript.entries)
            if !spent.isEmpty {
                TokenTag(usage: spent, total: true)
                    .help("The session so far" + (state.transcript.skipped ? ", in the part of its transcript read" : "")
                          + ". " + TokenTag.words(spent, total: true))
            }
            // This session's prompts only: the fold sets hold every session's.
            let anyOpen = state.anyTurnOpen(turns)
            Button(anyOpen ? "Fold All" : "Open All") {
                withAnimation(.snappy(duration: 0.25)) { state.setTurns(turns, open: !anyOpen) }
            }
            .help(anyOpen ? "Fold every prompt to its gist" : "Open every prompt")
        }
        .toggleStyle(.button)
        .buttonStyle(.glass)
        .controlSize(.small)
        .disabled(!hasTranscript)
    }

    private var summary: String {
        let prompts = turns.filter { $0.prompt != nil }.count
        let calls = turns.reduce(0) { $0 + $1.tools }
        let flagged = turns.filter(\.flagged).count
        var parts = ["\(prompts) prompt\(prompts == 1 ? "" : "s")", "\(calls) tool call\(calls == 1 ? "" : "s")"]
        if flagged > 0 { parts.append("\(flagged) worth a look") }
        return parts.joined(separator: " · ")
    }

    private var noTranscript: some View {
        VStack(spacing: DS.Space.m) {
            Image(systemName: "text.book.closed").font(.system(size: 22, weight: .medium)).foregroundStyle(.secondary)
                .frame(width: 52, height: 52)
                .glassEffect(.regular, in: Circle())
                .accessibilityHidden(true)
            Text(session.agent == .claude ? "No transcript found for this session" : "\(session.agent.title) keeps no transcript Hostwatch can read")
                .font(.headline)
            Text("The trace shows prompts, reasoning and tool calls from Claude Code's transcript. The timeline shows "
                 + "everything the Mac saw this agent do.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
            Button("Show Timeline") { state.view = .timeline }
                .buttonStyle(.glass).controlSize(.small)
        }
        .padding(DS.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - A turn

private struct TraceTurnCard: View {
    let turn: TraceTurn
    /// The latest prompt: open until you fold it.
    let newest: Bool
    let session: AgentSession
    let oldest: Double
    let actions: HUDActions
    @ObservedObject var state: AgentsState

    private var open: Bool { state.isOpen(turn, newest: newest) }
    /// Where a running session is now: shown at the end of its newest prompt.
    private var live: AgentTrace.Live? { newest && session.isLive ? AgentTrace.live(turn) : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            header
            if let p = turn.prompt {
                ExpandableText(text: p.text, lines: open ? 3 : 2, font: .body, open: state.traceOpen.contains(p.id)) { state.toggleTrace(p.id) }
                    .padding(.leading, Self.inset)
            }
            if open {
                if state.traceEverything { everything } else { keySteps }
            } else {
                gist.padding(.leading, Self.inset)
            }
        }
        .padding(DS.Space.l)
        .background(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).fill(DS.insetFill))
        .overlay {
            if turn.flagged {
                RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).strokeBorder(DS.attention.opacity(0.5), lineWidth: 1)
            }
        }
        .id(turn.id)
    }

    static var inset: CGFloat { RailStep<EmptyView>.node + DS.Space.m }

    // MARK: Header

    private var header: some View {
        Button { withAnimation(.snappy(duration: 0.25)) { state.toggleTurn(turn, newest: newest) } } label: {
            HStack(alignment: .center, spacing: DS.Space.m) {
                SymbolTile(symbol: turn.prompt == nil ? "clock.arrow.circlepath" : "person.fill", color: .secondary, size: RailStep<EmptyView>.node)
                Text(turn.prompt != nil ? "You asked" : state.transcript.skipped ? "From an earlier prompt" : "Before the first prompt")
                    .font(.headline)
                Text(Date(timeIntervalSince1970: turn.start).formatted(date: .omitted, time: .shortened))
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                Spacer(minLength: DS.Space.s)
                HStack(spacing: 6) {
                    if turn.tools > 0 { Chip(text: "\(turn.tools) tool call\(turn.tools == 1 ? "" : "s")", symbol: "wrench.and.screwdriver", color: .secondary) }
                    if turn.end - turn.start >= 1 { Chip(text: AgentTraceTitles.duration(turn.end - turn.start), symbol: "timer", color: .secondary) }
                    let spent = AgentTrace.tokens(turn)
                    if !spent.isEmpty { TokenTag(usage: spent, total: true) }
                    if let live { LiveChip(live: live) }
                    if turn.flagged { Chip(text: "Worth a look", symbol: "exclamationmark.triangle.fill", color: DS.attention) }
                }
                .fixedSize()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(open ? 90 : 0))
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(open ? "Fold this prompt to its gist" : "Open this prompt's steps")
        .accessibilityElement(children: .combine)
        .accessibilityHint(open ? "Folds the prompt" : "Opens the prompt")
    }

    // MARK: Folded

    /// The turn in one glance: what changed, what ran, where it reached, and how it ended.
    private var gist: some View {
        let g = AgentTrace.gist(turn)
        return VStack(alignment: .leading, spacing: 6) {
            FlowLayout(spacing: 6) {
                if !g.changed.isEmpty { Chip(text: "Changed \(g.changed.count) file\(g.changed.count == 1 ? "" : "s")", symbol: "pencil", color: .secondary) }
                if g.commands > 0 { Chip(text: "Ran \(g.commands) command\(g.commands == 1 ? "" : "s")", symbol: "terminal", color: .secondary) }
                if g.connections > 0 { Chip(text: "\(g.connections) connection\(g.connections == 1 ? "" : "s")", symbol: "globe", color: .secondary) }
                if g.failed > 0 { Chip(text: "\(g.failed) failed", symbol: "xmark.circle", color: .secondary) }
                if g.changed.isEmpty && g.commands == 0 && g.connections == 0 && turn.tools > 0 {
                    Chip(text: "Only read and searched", symbol: "eye", color: .secondary)
                }
            }
            if !g.changed.isEmpty {
                Text(g.changed.prefix(4).map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
                     + (g.changed.count > 4 ? " and \(g.changed.count - 4) more" : ""))
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            }
            if let end = AgentTrace.outcome(turn) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "text.bubble.fill").font(.system(size: 10)).foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(end.text).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
    }

    // MARK: Steps

    /// Key Steps: the replies whose calls matter, the routine ones between folded into one line, the closing reply
    /// as where it ended up. Everything: every reply and call. Then what no call explains, and where a running
    /// agent is now.
    @ViewBuilder private var keySteps: some View {
        let replies = AgentTrace.replies(turn)
        let items = AgentTrace.keyItems(replies, keep: state.traceFocus)
        let closing = AgentTrace.closing(replies)
        let showElse = !turn.unexplainedReasons.isEmpty
        let live = self.live
        let count = items.count + (closing == nil ? 0 : 1) + (showElse ? 1 : 0) + (live == nil ? 0 : 1)
        if count > 0 {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    switch item {
                    case .reply(let r):
                        ReplyRow(reply: r, session: session, oldest: oldest, first: i == 0, last: i == count - 1,
                                 full: false, actions: actions, state: state)
                    case .folded(let run):
                        FoldedReplies(replies: run, session: session, oldest: oldest, first: i == 0, last: i == count - 1,
                                      actions: actions, state: state)
                    }
                }
                if let closing {
                    ReplyRow(reply: closing, session: session, oldest: oldest, first: items.isEmpty,
                             last: !showElse && live == nil, full: false, actions: actions, state: state,
                             closing: live.map(LiveChip.waiting) ?? true)
                }
                tail(showElse: showElse, live: live, first: count == 1)
            }
        }
    }

    @ViewBuilder private var everything: some View {
        let all = AgentTrace.replies(turn)
        let closing = AgentTrace.closing(all)?.id
        // A reply with nothing to show (its reasoning switched off, no call) leaves no empty row.
        let replies = all.filter { r in
            !r.calls.isEmpty || r.id == closing || (state.showReplies && !r.said.isEmpty) || (state.showReasoning && !r.thinking.isEmpty)
        }
        let hasElse = !turn.unexplained.isEmpty
        let live = self.live
        if !replies.isEmpty || hasElse || live != nil {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(replies.enumerated()), id: \.element.id) { i, r in
                    ReplyRow(reply: r, session: session, oldest: oldest, first: i == 0,
                             last: i == replies.count - 1 && !hasElse && live == nil, full: true,
                             actions: actions, state: state, closing: r.id == closing && (live.map(LiveChip.waiting) ?? true))
                }
                tail(showElse: hasElse, live: live, first: replies.isEmpty)
            }
        }
    }

    @ViewBuilder private func tail(showElse: Bool, live: AgentTrace.Live?, first: Bool) -> some View {
        if showElse {
            UnexplainedStep(turn: turn, project: session.cwd, first: first, last: live == nil, actions: actions, state: state)
        }
        if let live { LiveStep(live: live, first: first && !showElse) }
    }
}

// MARK: - What no call explains

private struct UnexplainedStep: View {
    let turn: TraceTurn
    let project: String
    let first: Bool
    /// False while a running session's live step follows it.
    var last = true
    let actions: HUDActions
    @ObservedObject var state: AgentsState

    var body: some View {
        let open = state.traceOpen.contains("else|" + turn.id)
        let focused = state.traceFocus == "else|" + turn.id
        RailStep(symbol: "questionmark", isFirst: first, isLast: last, attention: !turn.unexplainedReasons.isEmpty) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                    Text("Not from a tool call").font(.callout.weight(.semibold))
                    Text("the agent's own work, hooks and servers it runs").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: DS.Space.s)
                    Button { withAnimation(.snappy(duration: 0.2)) { state.toggleTrace("else|" + turn.id) } } label: {
                        Label(open ? "Hide" : "Show \(turn.unexplained.count)", systemImage: open ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.glass).controlSize(.mini)
                    .help("What the Mac saw in this turn that no tool call explains")
                }
                ForEach(turn.unexplainedReasons.sorted(), id: \.self) { reason in
                    Label(reason.prefix(1).uppercased() + reason.dropFirst(), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(DS.attention)
                }
                if open {
                    TraceEventList(events: turn.unexplained, start: turn.start, limit: 60, project: project, actions: actions,
                                   marked: focused ? state.traceMarked : [])
                } else if !turn.unexplainedReasons.isEmpty {
                    // What needs a look shows without a click.
                    TraceEventList(events: turn.unexplained, start: turn.start, limit: 5, project: project, actions: actions, onlyFlagged: true)
                }
            }
        }
        .id("else|" + turn.id)
    }
}

// MARK: - Events under a step

/// What the Mac saw, a row per call: kind, verb, what, and how long after the step began.
struct TraceEventList: View {
    let events: [ActivityEvent]
    let start: Double
    let limit: Int
    let project: String
    let actions: HUDActions
    var onlyFlagged = false
    /// What you clicked on the timeline: highlighted, and shown even past the limit.
    var marked: Set<UUID> = []

    var body: some View {
        let list = onlyFlagged ? events.filter { AgentActivity.flagReason($0, project: project) != nil } : events
        let shown = Array(list.prefix(limit)) + list.dropFirst(limit).filter { marked.contains($0.id) }
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(shown.enumerated()), id: \.offset) { _, ev in
                row(ev)
            }
            if list.count > limit {
                Text("and \(list.count - limit) more, in the timeline").font(.caption).foregroundStyle(.secondary).padding(.leading, 6)
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).fill(Color.primary.opacity(0.04)))
    }

    private func row(_ ev: ActivityEvent) -> some View {
        let reason = AgentActivity.flagReason(ev, project: project)
        return HStack(spacing: 6) {
            KindTile(kind: ev.kind, size: 14)
            Text(SessionDetail.verb(ev)).font(.caption.weight(.medium)).frame(width: 86, alignment: .leading)
            Text(SessionDetail.object(ev)).font(.system(size: 11, design: .monospaced)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            if let reason {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9)).foregroundStyle(DS.attention).help(reason)
            }
            Text("+" + AgentTraceTitles.duration(max(0, ev.ts - start))).font(.caption2).monospacedDigit().foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background {
            if marked.contains(ev.id) { RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).fill(DS.selectionFill) }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { actions.askAI(ev) }
        .contextMenu {
            Button("Ask AI…", systemImage: "sparkles") { actions.askAI(ev) }
            if ev.kind == .exec { Button("Launch Chain…") { actions.showLaunchChain(ev) } }
            Button("Watch Closely", systemImage: "binoculars") { actions.watch(ev) }
        }
        .help(reason.map { "Worth a look: \($0). Double-click to ask AI" } ?? "Double-click to ask AI about it")
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Words and marks for tools

/// A tool call's words, icon and colour, shared by the trace and the timeline.
enum AgentTraceTitles {
    static let titles: [String: String] = [
        "Bash": "Ran a command", "BashOutput": "Read a command's output", "KillShell": "Stopped a command",
        "Read": "Read a file", "NotebookRead": "Read a file", "Write": "Wrote a file",
        "Edit": "Edited a file", "MultiEdit": "Edited a file", "NotebookEdit": "Edited a file",
        "Grep": "Searched the code", "Glob": "Listed files", "LS": "Listed files",
        "WebFetch": "Fetched a page", "WebSearch": "Searched the web", "Task": "Started a subagent",
        "Agent": "Started a subagent", "TodoWrite": "Updated its plan", "Skill": "Used a skill",
    ]

    /// Claude Code's tools in words, an MCP server's as "server: tool".
    static func title(_ tool: String) -> String {
        if let t = titles[tool] { return t }
        guard tool.hasPrefix("mcp__") else { return tool }
        let parts = tool.dropFirst(5).components(separatedBy: "__")
        return parts.count >= 2 ? "\(parts[0]): \(parts[1...].joined(separator: " "))" : tool
    }

    static func symbol(_ tool: String) -> String {
        switch AgentTranscript.kind(tool) {
        case .shell: "terminal.fill"
        case .read: "doc.text.fill"
        case .write: "pencil"
        case .search: "magnifyingglass"
        case .web: "globe"
        case .agent: "person.2.fill"
        case .plan: "checklist"
        case .other: "wrench.and.screwdriver.fill"
        }
    }

    static func duration(_ s: Double) -> String {
        s < 60 ? String(format: "%.1f s", s) : s < 3600 ? "\(Int(s) / 60) min \(Int(s) % 60) s" : "\(Int(s) / 3600) h \(Int(s) % 3600 / 60) min"
    }

    static func tint(_ tool: String) -> Color {
        switch AgentTranscript.kind(tool) {
        case .shell, .search: EventKind.exec.color
        case .read, .write: EventKind.file.color
        case .web: EventKind.net.color
        default: .secondary
        }
    }
}
