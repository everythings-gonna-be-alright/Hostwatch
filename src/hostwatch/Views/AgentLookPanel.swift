import SwiftUI

/// What in a session needs a look, above its trace, as a short inbox: the most serious thing in full, the rest one line
/// each. Show it, block it or call it fine, with the pointer or the keys. A clean session has no panel: the header
/// says so.
struct AgentLookPanel: View {
    let session: AgentSession
    let index: AgentLookIndex
    let hasTranscript: Bool
    let traveling: Bool
    let actions: HUDActions
    let desk: AgentDesk
    @ObservedObject var limits: AgentLimitsStore
    @ObservedObject var undo: AgentUndo
    @ObservedObject var state: AgentsState
    @ObservedObject var hover: GraphHover
    @AppStorage("agentLookOpen") private var open = true
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    private var move: Animation? { still ? nil : .snappy(duration: 0.2) }
    private var offered: AgentAct? { undo.offered.flatMap { $0.session == session.id ? $0 : nil } }

    var body: some View {
        let rows = AgentLook.rows(stories: traveling ? [] : desk.stories(of: session), findings: session.findings ?? [], loose: index.loose)
        let shown = state.lookAll ? rows : Array(rows.prefix(AgentLook.short))
        Group {
            if rows.isEmpty, offered == nil {
                EmptyView()
            } else if state.compact, state.view == .trace, !state.lookWanted, offered == nil,
                      !rows.contains(where: { $0.id == state.lookSelected }) {
                EmptyView()                                     // scrolled into the trace: the header's line still counts them
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    heading(rows.count)
                    if open, !rows.isEmpty {
                        if state.lookAll, rows.count > 8 {
                            ScrollViewReader { proxy in
                                ScrollView { list(shown) }.frame(height: 300)
                                    .onChange(of: state.lookSelected) { _, id in if let id { proxy.scrollTo(id) } }
                            }
                        } else {
                            list(shown)
                        }
                    }
                }
                .padding(.vertical, DS.Space.s)
                .cardSurface(DS.Radius.card)
                .focusable()
                .focused($focused)
                .focusEffectDisabled()                          // the selected row shows where the keys are
                .onKeyPress(keys: [.upArrow, .downArrow, .return, .space, .escape, KeyEquivalent("f"), KeyEquivalent("b")]) { key in
                    press(key, rows: rows, shown: shown)
                }
                .onAppear { takeKeys(rows) }
                .onChange(of: state.lookWanted) { _, _ in takeKeys(rows) }
                // A row that left by itself (its story closed, another session called it fine) takes its selection along.
                .onChange(of: rows.map(\.id)) { _, ids in
                    if let id = state.lookSelected, !ids.contains(id) { state.lookSelected = nil }
                    if let id = state.lookPreview, !ids.contains(id) { state.lookPreview = nil }
                }
            }
        }
    }

    /// ⌥⌘N, or ↩ in the sidebar: the keys work here now. The panel may only have appeared for it.
    private func takeKeys(_ rows: [AgentLookRow]) {
        guard state.lookWanted else { return }
        DispatchQueue.main.async {
            state.lookWanted = false
            guard !rows.isEmpty else { return }
            open = true
            if !rows.contains(where: { $0.id == state.lookSelected }) { state.lookSelected = rows.first?.id }
            focused = true
        }
    }

    // MARK: Keys

    private func press(_ key: KeyPress, rows: [AgentLookRow], shown: [AgentLookRow]) -> KeyPress.Result {
        guard key.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        let row = shown.first { $0.id == state.lookSelected }
        switch key.key {
        case .upArrow, .downArrow:
            guard open else { return .ignored }
            state.lookSelected = AgentLook.step(state.lookSelected, by: key.key == .upArrow ? -1 : 1, in: shown.map(\.id))
            if state.lookPreview != nil { state.lookPreview = state.lookSelected }
        case .escape:
            guard state.lookSelected != nil else { return .ignored }
            state.lookSelected = nil
            state.lookPreview = nil
        case .space:
            guard let row else { return .ignored }
            state.lookPreview = state.lookPreview == row.id ? nil : row.id
        default:
            guard let row else { return .ignored }
            let can = choices(row)
            guard let act = key.key == .return ? can.open : key.key == KeyEquivalent("f") ? can.fine : can.block else { return .ignored }
            act.run()
        }
        return .handled
    }

    // MARK: What each row offers

    private struct Choice {
        let title: String
        let help: String
        let run: () -> Void
    }

    /// The same three for the buttons, the keys, the right-click menu and VoiceOver.
    private struct Choices {
        var open: Choice?
        var block: Choice?
        var fine: Choice?
        var blocked = false
        var all: [Choice] { [open, block, fine].compactMap { $0 } }
    }

    private func choices(_ row: AgentLookRow) -> Choices {
        var can = Choices()
        switch row.what {
        case .story(let s):
            can.open = Choice(title: "Open Story", help: "The whole chain, step by step. Decide there, and it leaves this list") { actions.openStory(s) }
        case .finding(let f, _):
            let seen = index.events[f.id] ?? []
            if !seen.isEmpty {
                can.open = Choice(title: hasTranscript ? "Show in Trace" : "Show in Timeline",
                                  help: hasTranscript ? "The prompt and the tool call it came from" : "Where it happened, over time") { show(seen) }
            } else if !traveling {
                can.open = Choice(title: "Show in Time Travel", help: "It is no longer in the live list. The recorded history has it") {
                    actions.showInTimeline(Date(timeIntervalSince1970: f.last))
                }
            }
            guard !traveling else { return can }
            can.blocked = desk.isBlocked(f, in: session)
            if !can.blocked, let words = desk.blockWords(f, in: session) {
                can.block = Choice(title: "Block", help: words) { leaving(row) { desk.block(f, in: session) } }
            }
            can.fine = Choice(title: "Fine", help: session.projectRoot.isEmpty ? "Expected: it leaves this list"
                              : "Expected here: it leaves this list, now and in later sessions of this project. Protection and stories don't change") {
                leaving(row) { desk.fine(f, in: session) }
            }
        }
        return can
    }

    /// Does it, and moves the selection to the next row when this one goes: F, F, F clears a list.
    private func leaving(_ row: AgentLookRow, _ act: () -> Void) {
        let rows = { AgentLook.rows(stories: desk.stories(of: session), findings: (desk.sessions.session(session.id) ?? session).findings ?? [],
                                    loose: index.loose).map(\.id) }
        let before = rows(), selected = state.lookSelected == row.id
        withAnimation(move) {
            act()
            if selected, !rows().contains(row.id) {
                state.lookSelected = AgentLook.after(row.id, in: before)
                if state.lookPreview != nil { state.lookPreview = state.lookSelected }
            }
        }
    }

    private func show(_ seen: [ActivityEvent]) {
        if hasTranscript { state.show(inTrace: seen); return }
        guard let e = seen.max(by: { $0.ts < $1.ts }) else { return }
        state.pinned = e
        state.pinnedLane = e.name
        state.windowEdge = e.ts + 60
        state.view = .timeline
    }

    // MARK: The list

    private func heading(_ n: Int) -> some View {
        HStack(spacing: DS.Space.s) {
            if n > 0 {
                Button { withAnimation(move) { open.toggle() } } label: {
                    HStack(spacing: DS.Space.s) {
                        Image(systemName: "chevron.right").font(DS.Face.mark).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(open ? 90 : 0))
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DS.attention)
                        Text("Needs a Look").font(.callout.weight(.semibold))
                        Text(n.formatted()).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(open ? "Fold the list" : "Show the list")
            }
            if let act = offered {
                HStack(spacing: DS.Space.s) {
                    Image(systemName: "checkmark").font(DS.Face.mark).foregroundStyle(.secondary)
                    Text(act.words).font(.callout).lineLimit(1).truncationMode(.middle)
                    Button("Undo") { withAnimation(move) { undo.takeBack(act) } }
                        .buttonStyle(.glass).controlSize(.small)
                        .help("Put it back as it was (⌘Z)")
                }
                .padding(.leading, n > 0 ? DS.Space.s : 0)
                .transition(.opacity)
            }
            Spacer(minLength: DS.Space.s)
            if focused, open, n > 0 {
                Text("↩ Open   Space Preview   F Fine   B Block").font(.caption).foregroundStyle(.secondary).lineLimit(1).layoutPriority(-1)
                    .accessibilityHidden(true)
            }
            if open, n > AgentLook.short {
                Button(state.lookAll ? "Show Fewer" : "Show All \(n)") { withAnimation(move) { state.lookAll.toggle() } }
                    .buttonStyle(.glass).controlSize(.small)
            }
        }
        .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.xs)
        .animation(move, value: offered?.id)
    }

    private func list(_ rows: [AgentLookRow]) -> some View {
        VStack(spacing: DS.Space.hairline) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in line(row, whole: i == 0) }
        }
        .padding(.horizontal, DS.Space.s).padding(.top, DS.Space.xs)
    }

    private func line(_ row: AgentLookRow, whole: Bool) -> some View {
        let words = LookWords(row), can = choices(row)
        let selected = state.lookSelected == row.id
        // The first row keeps its buttons. The others show them where you point, and on the row the keys act on.
        let buttons = whole || selected || hover.id == row.id
        return HStack(spacing: DS.Space.m) {
            SymbolTile(symbol: words.symbol, color: words.color, size: whole ? 20 : 16).frame(width: 20)
            if whole {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: DS.Space.s) {
                        Text(words.title).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.tail)
                        if words.unexplained { unexplained }
                    }
                    HStack(spacing: 6) {
                        Text(words.program).fixedSize()
                        Text(words.what).font(words.data ? DS.Face.data : .caption).lineLimit(1).truncationMode(.middle)
                        if words.count > 1 { Text("\(words.count.formatted()) times").monospacedDigit().fixedSize() }
                        Text(words.when).fixedSize()
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: DS.Space.s)
            } else {
                Text(words.title).font(.callout).lineLimit(1).truncationMode(.tail).layoutPriority(1)
                if words.unexplained { Image(systemName: "questionmark.circle").font(.caption).foregroundStyle(.secondary).help(Self.unexplainedHelp) }
                Text(words.what).font(words.data ? DS.Face.data : .caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: DS.Space.s)
            }
            if buttons {
                HStack(spacing: DS.Space.s) {
                    ForEach(can.all, id: \.title) { c in Button(c.title) { c.run() }.help(c.help) }
                    if can.blocked { Text("Blocked").font(.caption).foregroundStyle(.secondary) }
                }
                .buttonStyle(.glass).controlSize(.small).fixedSize()
            } else {
                if can.blocked { Text("Blocked").font(.caption).foregroundStyle(.secondary).fixedSize() }
                Text(words.when).font(.caption).foregroundStyle(.secondary).fixedSize()
            }
        }
        .padding(.horizontal, DS.Space.s)
        .frame(height: whole ? 42 : 28)
        .background { if selected { RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).fill(DS.selectionFill) } }
        .contentShape(Rectangle())
        .onHover { over in if over { hover.id = row.id } else if hover.id == row.id { hover.id = nil } }
        .onTapGesture { state.lookSelected = row.id; focused = true }
        .contextMenu {
            ForEach(can.all, id: \.title) { c in Button(c.title) { c.run() } }
            Divider()
            Button("Preview") { state.lookSelected = row.id; state.lookPreview = row.id }
        }
        .popover(isPresented: Binding(get: { state.lookPreview == row.id }, set: { if !$0, state.lookPreview == row.id { state.lookPreview = nil } }),
                 arrowEdge: .bottom) {
            AgentLookPreview(words: words, events: index.events[row.id] ?? []) { state.lookPreview = nil }.hostwatchStyle()
        }
        .help(words.what)
        .id(row.id)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityActions { ForEach(can.all, id: \.title) { c in Button(c.title) { c.run() } } }
    }

    private static let unexplainedHelp = "The agent's transcript has no tool call for it. A hook, a server it started, or something hidden in a script"

    private var unexplained: some View {
        Text("No tool call explains it").font(.caption2).foregroundStyle(.secondary)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Capsule().fill(DS.insetFill)).fixedSize()
            .help(Self.unexplainedHelp)
    }
}

/// A row's words and its sign.
private struct LookWords {
    var symbol = "link"
    var color = DS.attention
    var title: String
    var program = "Story"
    var what: String
    var count = 1
    var first: Date
    var last: Date
    var unexplained = false
    /// A path, a command or an address: monospaced.
    var data = false

    init(_ row: AgentLookRow) {
        switch row.what {
        case .story(let s):
            title = s.title
            what = s.steps.last?.note ?? ""
            (first, last) = (s.steps.first?.date ?? s.lastSeen, s.lastSeen)
            if s.severity == .dangerous { color = .red }
        case .finding(let f, let loose):
            title = f.reason.prefix(1).uppercased() + f.reason.dropFirst()
            (program, what, count, unexplained, data) = (f.program, f.what, f.count, loose, true)
            (first, last) = (Date(timeIntervalSince1970: f.first), Date(timeIntervalSince1970: f.last))
            if f.kind == .threat { color = .red }
            symbol = switch f.kind {
            case .threat: "exclamationmark.octagon.fill"
            case .stopped: "hand.raised.fill"
            case .secret: "key.fill"
            case .risky: "terminal.fill"
            case .beacon: "dot.radiowaves.left.and.right"
            case .outside: "folder.fill"
            }
        }
    }

    var when: String { RelativeDateTimeFormatter.short.localizedString(for: last, relativeTo: Date()) }
}

/// Space on a row: all of it, without leaving the list.
private struct AgentLookPreview: View {
    let words: LookWords
    let events: [ActivityEvent]
    let close: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                SymbolTile(symbol: words.symbol, color: words.color, size: 20)
                Text(words.title).font(.headline).fixedSize(horizontal: false, vertical: true)
            }
            Text(words.what).font(words.data ? DS.Face.data : .callout).textSelection(.enabled).lineLimit(8)
                .fixedSize(horizontal: false, vertical: true)
            Text(facts).font(.caption).foregroundStyle(.secondary)
            if words.unexplained { Text("No tool call in the agent's transcript explains it.").font(.caption).foregroundStyle(.secondary) }
            if !events.isEmpty {
                Divider()
                ForEach(Array(events.sorted { $0.ts > $1.ts }.prefix(6).enumerated()), id: \.offset) { _, e in
                    HStack(spacing: 6) {
                        KindTile(kind: e.kind, size: 14)
                        Text(Date(timeIntervalSince1970: e.ts).formatted(date: .omitted, time: .standard)).font(.caption).monospacedDigit()
                            .foregroundStyle(.secondary)
                        Text(SessionDetail.object(e)).font(DS.Face.data).lineLimit(1).truncationMode(.middle)
                    }
                }
                if events.count > 6 { Text("and \((events.count - 6).formatted()) more").font(.caption).foregroundStyle(.secondary) }
            }
        }
        .padding(DS.Space.l)
        .frame(width: 440, alignment: .leading)
        .focusable().focused($focused).focusEffectDisabled()
        .onKeyPress(.space) { close(); return .handled }
        .onAppear { focused = true }
    }

    private var facts: String {
        let time = { (d: Date) in d.formatted(date: .omitted, time: .shortened) }
        return words.count > 1 ? "\(words.program) · \(words.count.formatted()) times, from \(time(words.first)) to \(time(words.last))"
            : "\(words.program) · \(time(words.last))"
    }
}
