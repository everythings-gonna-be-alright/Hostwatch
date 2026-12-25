import SwiftUI

/// What in a session needs a look, above its trace, as a review: one thing at a time on a card, the most serious first.
/// Call it fine, block it or show it, with the buttons or the keys, and the next one takes its place. Show All lists
/// them. A clean session has no panel: the header says so.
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
    @AppStorage("agentLookOpen", store: .sealed) private var open = true
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    private var move: Animation? { still ? nil : .snappy(duration: 0.2) }
    private var offered: AgentAct? { undo.offered.flatMap { $0.session == session.id ? $0 : nil } }

    var body: some View {
        let rows = AgentLook.rows(stories: traveling ? [] : desk.stories(of: session), findings: session.findings ?? [], loose: index.loose)
        let shown = state.lookAll ? rows : rows.filter { $0.id == AgentLook.current(state.lookSelected, in: rows.map(\.id)) }
        Group {
            if rows.isEmpty, offered == nil {
                EmptyView()
            } else if state.compact, state.view == .trace, !state.lookWanted, offered == nil,
                      !rows.contains(where: { $0.id == state.lookSelected }) {
                EmptyView()                                     // scrolled into the trace: the header's line still counts them
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    heading(rows.map(\.id))
                    if open, !rows.isEmpty {
                        if !state.lookAll, let row = shown.first {
                            card(row)
                        } else if rows.count > 8 {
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
                .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return, .space, .escape, KeyEquivalent("f"), KeyEquivalent("b")]) { key in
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
        let ids = rows.map(\.id)
        let row = rows.first { $0.id == AgentLook.current(state.lookSelected, in: ids) }
        switch key.key {
        case .upArrow, .downArrow, .leftArrow, .rightArrow:
            guard open else { return .ignored }
            step(by: key.key == .upArrow || key.key == .leftArrow ? -1 : 1, in: ids)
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

    /// The previous or next thing to review. The card starts on the most serious, so a first step goes from there.
    private func step(by n: Int, in ids: [String]) {
        state.lookSelected = AgentLook.step(AgentLook.current(state.lookSelected, in: ids), by: n, in: ids)
        if state.lookPreview != nil { state.lookPreview = state.lookSelected }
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

    private func heading(_ ids: [String]) -> some View {
        let n = ids.count
        let at = AgentLook.current(state.lookSelected, in: ids).flatMap(ids.firstIndex(of:)) ?? 0
        return HStack(spacing: DS.Space.s) {
            if n > 0 {
                Button { withAnimation(move) { open.toggle() } } label: {
                    HStack(spacing: DS.Space.s) {
                        Image(systemName: "chevron.right").font(DS.Face.mark).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(open ? 90 : 0))
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DS.attention)
                        Text("Needs a Look").font(.callout.weight(.semibold))
                        Text(open && !state.lookAll && n > 1 ? "\(at + 1) of \(n)" : n.formatted())
                            .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(open ? "Fold the review" : "Show the review")
            } else if offered != nil {
                // The last one answered: say so, with the way back still offered.
                Label("All reviewed", systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.semibold)).foregroundStyle(.green)
                    .transition(.opacity)
            }
            if let act = offered {
                HStack(spacing: DS.Space.s) {
                    Image(systemName: "checkmark").font(DS.Face.mark).foregroundStyle(.secondary)
                    Text(act.words).font(.callout).lineLimit(1).truncationMode(.middle)
                    Button("Undo") { withAnimation(move) { undo.takeBack(act) } }
                        .buttonStyle(.glass).controlSize(.small)
                        .help("Put it back as it was (⌘Z)")
                }
                .padding(.leading, DS.Space.s)
                .transition(.opacity)
            }
            Spacer(minLength: DS.Space.s)
            if focused, open, n > 0 {
                Text(state.lookAll ? "↑↓ Move   Space Preview" : "← → Step   Space Preview").font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).layoutPriority(-1)
                    .accessibilityHidden(true)
            }
            if open, n > 1 {
                if !state.lookAll {
                    HStack(spacing: DS.Space.xs) {
                        Button { withAnimation(move) { step(by: -1, in: ids) } } label: { Image(systemName: "chevron.left") }
                            .disabled(at == 0).help("The previous one (←)").accessibilityLabel("Previous")
                        Button { withAnimation(move) { step(by: 1, in: ids) } } label: { Image(systemName: "chevron.right") }
                            .disabled(at == n - 1).help("The next one (→)").accessibilityLabel("Next")
                    }
                    .buttonStyle(.glass).controlSize(.small)
                }
                Button(state.lookAll ? "One at a Time" : "Show All \(n)") { withAnimation(move) { state.lookAll.toggle() } }
                    .buttonStyle(.glass).controlSize(.small)
                    .help(state.lookAll ? "Review them one by one" : "Every one as a line")
            }
        }
        .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.xs)
        .animation(move, value: offered?.id)
    }

    /// The thing to review, in full: what happened, where, how often, and the three answers always in view. The way
    /// onward is the prominent one: look before you judge.
    private func card(_ row: AgentLookRow) -> some View {
        let words = LookWords(row), can = choices(row)
        return VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(alignment: .top, spacing: DS.Space.m) {
                SymbolTile(symbol: words.symbol, color: words.color, size: 24).frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: DS.Space.s) {
                        Text(words.title).font(.headline).lineLimit(2)
                        if words.unexplained { unexplained }
                    }
                    if !words.what.isEmpty {
                        Text(words.what).font(words.data ? DS.Face.data : .callout).foregroundStyle(.secondary)
                            .lineLimit(3).truncationMode(.middle).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(words.facts).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: DS.Space.s) {
                Spacer(minLength: 0)
                if can.blocked { Text("Blocked").font(.caption).foregroundStyle(.secondary) }
                if let c = can.fine { Button { c.run() } label: { KeyedTitle(title: c.title, key: "F") }.help(c.help) }
                if let c = can.block { Button { c.run() } label: { KeyedTitle(title: c.title, key: "B") }.help(c.help) }
                if let c = can.open {
                    Button { c.run() } label: { KeyedTitle(title: c.title, key: "↩") }.help(c.help).buttonStyle(.glassProminent)
                }
            }
            .buttonStyle(.glass).controlSize(.small).fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Space.m)
        .background(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).fill(DS.insetFill))
        .padding(.horizontal, DS.Space.s).padding(.top, DS.Space.xs)
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .contextMenu {
            ForEach(can.all, id: \.title) { c in Button(c.title) { c.run() } }
            Divider()
            Button("Preview") { state.lookSelected = row.id; state.lookPreview = row.id }
        }
        .popover(isPresented: Binding(get: { state.lookPreview == row.id }, set: { if !$0, state.lookPreview == row.id { state.lookPreview = nil } }),
                 arrowEdge: .bottom) {
            AgentLookPreview(words: words, events: index.events[row.id] ?? []) { state.lookPreview = nil }.hostwatchStyle()
        }
        .id(row.id)
        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(words.title)
        .accessibilityActions { ForEach(can.all, id: \.title) { c in Button(c.title) { c.run() } } }
    }

    private func list(_ rows: [AgentLookRow]) -> some View {
        VStack(spacing: DS.Space.hairline) {
            ForEach(rows) { row in line(row) }
        }
        .padding(.horizontal, DS.Space.s).padding(.top, DS.Space.xs)
    }

    /// Show All: a line each, the buttons where you point and on the row the keys act on.
    private func line(_ row: AgentLookRow) -> some View {
        let words = LookWords(row), can = choices(row)
        let selected = state.lookSelected == row.id
        let buttons = selected || hover.id == row.id
        return HStack(spacing: DS.Space.m) {
            SymbolTile(symbol: words.symbol, color: words.color, size: 16).frame(width: 20)
            Text(words.title).font(.callout).lineLimit(1).truncationMode(.tail).layoutPriority(1)
            if words.unexplained { Image(systemName: "questionmark.circle").font(.caption).foregroundStyle(.secondary).help(Self.unexplainedHelp) }
            Text(words.what).font(words.data ? DS.Face.data : .caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: DS.Space.s)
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
        .frame(height: 28)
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

    /// "python3 · 3 times, from 20:41 to 20:56", or "python3 · 20:56".
    var facts: String {
        let time = { (d: Date) in d.formatted(date: .omitted, time: .shortened) }
        return count > 1 ? "\(program) · \(count.formatted()) times, from \(time(first)) to \(time(last))"
            : "\(program) · \(time(last))"
    }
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
            Text(words.facts).font(.caption).foregroundStyle(.secondary)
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
}
