import AppKit
import SwiftUI

// Events ▸ Agents ▸ Trace: the session as a story. Each prompt is a card, the newest on top. Inside it, on a rail,
// what the agent thought, said and did, the newest on top too, and under each tool call what the Mac saw it cause. What no tool
// call explains closes the card. Every step on one screen, older cards folded to how they ended. Your prompt is the
// headline, figures stay quiet: the eye lands on what you asked and what came of it.

struct AgentTraceView: View {
    let turns: [TraceTurn]
    let session: AgentSession
    let transcript: SessionTranscript
    /// The oldest event the list holds: a call older than it has no activity left to show.
    let oldest: Double
    let filtered: Bool
    let actions: HUDActions
    @ObservedObject var state: AgentsState

    /// Nothing worth a look: the filter has nothing to keep, so it is neither shown nor applied.
    private var anyFlagged: Bool { turns.contains(where: \.flagged) }

    private var shown: [TraceTurn] {
        state.onlyWorthALook && anyFlagged ? turns.filter(\.flagged) : turns
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
                .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.s)
            Divider()
            if transcript.state == .none {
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
                            if transcript.state == .read && transcript.skipped && !shown.isEmpty {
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
                    // The header folds to one line while you read, and opens again at the top.
                    .onScrollGeometryChange(for: Bool.self) { g in
                        AgentLook.compact(state.compact, offset: g.contentOffset.y + g.contentInsets.top,
                                          hidden: g.contentSize.height - g.containerSize.height)
                    } action: { _, compact in
                        if state.compact != compact { state.compact = compact }
                    }
                    .clearsAskBar()
                    .onChange(of: state.traceFocus) { _, id in if let id { bring(id, proxy) } }
                    .onChange(of: state.traceJump) { _, _ in land(proxy) }
                    .onAppear {
                        // Come from a click on the timeline: find what it was, else bring the last step into view.
                        if !state.traceTarget.isEmpty || state.traceTurn != nil { land(proxy) }
                        else if let id = state.traceFocus { bring(id, proxy) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .listCard()
    }

    /// Opens the way to the call that caused what you clicked on the timeline (its prompt, the subagent that made
    /// it, the call itself) and scrolls to it.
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
        bring(to, proxy)
    }

    /// Scrolls to a call by way of its prompt and its reply: a lazy list only knows the rows it has drawn.
    private func bring(_ id: String, _ proxy: ScrollViewProxy) {
        let way = AgentTrace.way(to: id, in: turns)
        state.bringing?.cancel()                        // a second wish for the same place doesn't pull at the first
        state.bringing = Task { @MainActor in
            for stop in way.dropLast() {
                proxy.scrollTo(stop, anchor: .top)
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
            }
            withAnimation(.snappy(duration: 0.3)) { proxy.scrollTo(id, anchor: .center) }
        }
    }

    private var empty: String {
        switch transcript.state {
        case .waiting: return ""                // one frame, until the reader is told
        case .reading: return "Reading the transcript…"
        case .none, .read: break
        }
        if filtered { return "Nothing in this session matches the search." }
        return "The transcript has no prompts yet."
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: DS.Space.m) {
            if anyFlagged {
                Toggle(isOn: $state.onlyWorthALook) { Label("Worth a Look", systemImage: "exclamationmark.triangle") }
                    .help("Only the prompts where something was worth a look")
            }
            Menu {
                Toggle("Reasoning", isOn: $state.showReasoning)
                Toggle("Replies", isOn: $state.showReplies)
                Section("What the Mac Saw") {
                    ForEach([EventKind.exec, .file, .net], id: \.self) { kind in
                        Toggle(kind.title, isOn: state.showKind(kind))
                            .disabled(state.seenKinds == [kind])                 // one kind always shows
                    }
                }
            } label: {
                Label("Show", systemImage: "line.3.horizontal.decrease")
            }
            .toggleStyle(.automatic)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Show or hide what the agent thought, what it wrote back, and which of the processes, files and connections the Mac saw")
            Spacer(minLength: DS.Space.s)
            Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1).layoutPriority(-1)
            let spent = AgentTranscript.usage(transcript.entries)
            if !spent.isEmpty {
                TokenTag(usage: spent, total: true)
                    .help("The session so far" + (transcript.skipped ? ", in the part of its transcript read" : "")
                          + ". " + TokenTag.words(spent, total: true))
            }
            IconSegments(selection: Binding(get: { state.summary },
                                            set: { on in withAnimation(.snappy(duration: 0.25)) { state.setSummary(on, turns: turns) } }), items: [
                .init(value: true, title: "Summary", symbol: "rectangle.grid.1x2", help: "A card per prompt: what came of it and its figures"),
                .init(value: false, title: "Detail", symbol: "list.bullet.indent", help: "Every reply, tool call and what the Mac saw"),
            ])
            .fixedSize()
        }
        .toggleStyle(.button)
        .buttonStyle(.glass)
        .controlSize(.small)
        .disabled(!transcript.found)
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
            Image(systemName: "text.book.closed").font(DS.Face.empty).foregroundStyle(.secondary)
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
                steps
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

    /// Where the rail's steps begin: past the time column and the node, so the prompt reads in line with them.
    static var inset: CGFloat { RailStep<EmptyView>.gutter + DS.Space.s + RailStep<EmptyView>.node + DS.Space.m }

    // MARK: Header

    /// One quiet line: who, when and the figures. Only the live state and a warning stand out.
    private var header: some View {
        Button { withAnimation(.snappy(duration: 0.25)) { state.toggleTurn(turn, newest: newest) } } label: {
            HStack(alignment: .center, spacing: DS.Space.m) {
                // The rail's time column starts here, at the clock: the steps below count on from it.
                HStack(spacing: DS.Space.s) {
                    Text(Date(timeIntervalSince1970: turn.start).formatted(date: .omitted, time: .shortened))
                        .font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(width: RailStep<EmptyView>.gutter, alignment: .trailing)
                    SymbolTile(symbol: turn.prompt == nil ? "clock.arrow.circlepath" : "person.fill", color: .secondary,
                               size: RailStep<EmptyView>.node)
                }
                Text(turn.prompt != nil ? "You asked" : state.transcript.skipped ? "From an earlier prompt" : "Before the first prompt")
                    .font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                Text(figures).font(.caption).monospacedDigit().foregroundStyle(.tertiary)
                    .lineLimit(1).layoutPriority(-1)
                    .help(tokensHelp)
                Spacer(minLength: DS.Space.s)
                HStack(spacing: 6) {
                    if let live { LiveChip(live: live) }
                    if turn.flagged { Chip(text: "Worth a look", symbol: "exclamationmark.triangle.fill", color: DS.attention) }
                }
                .fixedSize()
                Image(systemName: "chevron.right")
                    .font(DS.Face.mark).foregroundStyle(.secondary)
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

    /// "12 tool calls · 3 min 10 s · 148k tokens" (the time is in the rail's column)
    private var figures: String {
        var parts: [String] = []
        if turn.tools > 0 { parts.append("\(turn.tools) tool call\(turn.tools == 1 ? "" : "s")") }
        if turn.end - turn.start >= 1 { parts.append(AgentTraceTitles.duration(turn.end - turn.start)) }
        let spent = AgentTrace.tokens(turn)
        if !spent.isEmpty { parts.append("\(TokenUsage.short(spent.total)) tokens") }
        return parts.joined(separator: " · ")
    }

    private var tokensHelp: String {
        let spent = AgentTrace.tokens(turn)
        return spent.isEmpty ? "" : TokenTag.words(spent, total: true)
    }

    // MARK: Folded

    /// The turn in one glance: how it ended, then a chip for each figure, what was worth a look first. Only that chip
    /// has colour. A turn that only read says so.
    private var gist: some View {
        let g = AgentTrace.gist(turn)
        let chips = AgentTrace.chips(g, flags: AgentTrace.flags(turn))
        return VStack(alignment: .leading, spacing: DS.Space.s) {
            if let end = AgentTrace.outcome(turn) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "flag.checkered").font(DS.Face.mark).foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(end.text).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            if !chips.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(chips, id: \.text) { c in Chip(text: c.text, symbol: c.symbol, color: c.warns ? DS.attention : .secondary) }
                }
                .accessibilityElement(children: .combine)
            } else if turn.tools > 0 {
                Text("Only read and searched").font(.caption).foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: Steps

    /// Where a running agent is now, every reply and call, the newest on top, then what no call explains.
    @ViewBuilder private var steps: some View {
        let all = AgentTrace.replies(turn)
        let closing = AgentTrace.closing(all)?.id
        // A reply with nothing to show (its reasoning switched off, no call) leaves no empty row.
        let replies = all.filter { r in
            !r.calls.isEmpty || r.id == closing || (state.showReplies && !r.said.isEmpty) || (state.showReasoning && !r.thinking.isEmpty)
        }
        let hasElse = !turn.unexplained.isEmpty
        let live = self.live
        if !replies.isEmpty || hasElse || live != nil {
            // Lazy: one prompt of a long task holds hundreds of calls, and building them all froze the window for
            // seconds each time its session opened.
            LazyVStack(alignment: .leading, spacing: 0) {
                if let live { LiveStep(live: live, last: replies.isEmpty && !hasElse) }
                ForEach(Array(replies.reversed().enumerated()), id: \.element.id) { i, r in
                    ReplyRow(reply: r, session: session, oldest: oldest, start: turn.start, first: i == 0 && live == nil,
                             last: i == replies.count - 1 && !hasElse,
                             actions: actions, state: state, closing: r.id == closing && (live.map(LiveChip.waiting) ?? true))
                }
                if hasElse {
                    UnexplainedStep(turn: turn, project: session.cwd, first: replies.isEmpty && live == nil, actions: actions, state: state)
                }
            }
        }
    }
}

// MARK: - What no call explains

private struct UnexplainedStep: View {
    let turn: TraceTurn
    let project: String
    let first: Bool
    let actions: HUDActions
    @ObservedObject var state: AgentsState

    var body: some View {
        let open = state.traceOpen.contains("else|" + turn.id)
        let focused = state.traceFocus == "else|" + turn.id
        RailStep(symbol: "questionmark", isFirst: first, isLast: true, attention: !turn.unexplainedReasons.isEmpty, time: "") {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                    Button { withAnimation(.snappy(duration: 0.2)) { state.toggleTrace("else|" + turn.id) } } label: {
                        HStack(spacing: 6) {
                            Text("Not from a tool call").font(.callout.weight(.semibold))
                            Text("\(turn.unexplained.count)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            Image(systemName: open ? "chevron.up" : "chevron.down").font(DS.Face.mark)
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("What the Mac saw in this turn that no tool call explains: the agent's own work, hooks and servers it runs")
                    .accessibilityHint(open ? "Hides them" : "Shows them")
                    Spacer(minLength: DS.Space.s)
                }
                ForEach(turn.unexplainedReasons.sorted(), id: \.self) { reason in
                    Label(reason.prefix(1).uppercased() + reason.dropFirst(), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(DS.attention)
                }
                if open {
                    TraceEventList(events: turn.unexplained, start: turn.start, limit: 60, project: project, actions: actions,
                                   marked: focused ? state.traceMarked : [], state: state)
                } else if !turn.unexplainedReasons.isEmpty {
                    // What needs a look shows without a click.
                    TraceEventList(events: turn.unexplained, start: turn.start, limit: 5, project: project, actions: actions, onlyFlagged: true, state: state)
                }
            }
        }
        .id("else|" + turn.id)
    }
}

// MARK: - Events under a step

/// What the Mac saw, a row per call, the newest on top: kind, verb, what, and how long after the step began.
struct TraceEventList: View {
    let events: [ActivityEvent]
    let start: Double
    let limit: Int
    let project: String
    let actions: HUDActions
    var onlyFlagged = false
    /// What you clicked on the timeline: highlighted, and shown even past the limit.
    var marked: Set<UUID> = []
    @ObservedObject var state: AgentsState

    var body: some View {
        let kinds = state.seenKinds, every = kinds.count == EventKind.allCases.count
        let list = events.filter { (every || kinds.contains($0.kind)) && (!onlyFlagged || AgentActivity.flagReason($0, project: project) != nil) }
        let shown = list.suffix(limit).reversed() + list.dropLast(limit).filter { marked.contains($0.id) }.reversed()
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(shown.enumerated()), id: \.offset) { _, ev in
                row(ev)
            }
            if list.isEmpty && !onlyFlagged {
                Text("\(events.count) hidden by Show").font(.caption).foregroundStyle(.tertiary).padding(.leading, 6)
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
            Text(SessionDetail.object(ev)).font(DS.Face.data).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            if let reason {
                Image(systemName: "exclamationmark.triangle.fill").font(DS.Face.mark).foregroundStyle(DS.attention).help(reason)
            }
            Text("+" + AgentTraceTitles.duration(max(0, ev.ts - start))).font(.caption2).monospacedDigit().foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background {
            if marked.contains(ev.id) || state.pinned?.id == ev.id { RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).fill(DS.selectionFill) }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { actions.askQuickly(ev) }
        .simultaneousGesture(TapGesture().onEnded { state.pinned = ev })
        .contextMenu {
            Button("Ask AI…", systemImage: "sparkles") { actions.askAI(ev) }
            if ev.kind == .exec { Button("Launch Chain…") { actions.showLaunchChain(ev) } }
            Button("Watch Closely", systemImage: "binoculars") { actions.watch(ev) }
        }
        .help((reason.map { "Worth a look: \($0). " } ?? "") + "Click to keep it picked in every view, double-click to ask AI")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(state.pinned?.id == ev.id ? .isSelected : [])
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

    /// A call in words, then what it ran or touched: Claude Code's own description of a command over the command,
    /// a file's name over its folder. Read top down, a person gets the gist before the detail.
    static func heading(_ e: TranscriptEntry) -> (title: String, detail: String) {
        let kind = AgentTranscript.kind(e.tool)
        if kind == .shell, !e.text.isEmpty {
            return (e.text.prefix(1).uppercased() + e.text.dropFirst(), e.target)
        }
        if kind == .read || kind == .write, !e.target.isEmpty {
            let verb = title(e.tool).split(separator: " ").first.map(String.init) ?? title(e.tool)
            let path = e.target as NSString
            return ("\(verb) \(path.lastPathComponent)", AgentActivity.shortPath(path.deletingLastPathComponent))
        }
        return (title(e.tool), e.target.isEmpty ? e.text : e.target)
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
