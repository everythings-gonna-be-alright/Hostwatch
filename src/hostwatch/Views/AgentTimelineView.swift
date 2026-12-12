import AppKit
import SwiftUI

// Events ▸ Agents ▸ Timeline: a session as lanes over time. Each command is a lane, its bars when it ran, its
// marks what it read, wrote and reached. A folded lane draws everything below it. A cursor follows the pointer with
// the call under it, a click keeps the call in the strip below. Pinch or pick a span to zoom, drag the overview to
// look back. Live sessions scroll with the clock.

struct AgentTimelineView: View {
    let lanes: [AgentLane]
    /// Claude Code's transcript, for the conversation rows above the lanes (empty: none).
    let entries: [TranscriptEntry]
    /// What the agent said each command was for, by command.
    let said: [String: String]
    let session: AgentSession
    /// Time Travel: the session's newest moment, the right edge. Nil while live: the clock is.
    let frozenEnd: Double?
    let filtered: Bool
    let actions: HUDActions
    @ObservedObject var state: AgentsState
    @StateObject private var hover = TimelineHover()

    /// The names column's standard width, and how far it may be dragged (`ColumnResizer`): the tracks keep room.
    static let labelWidth: CGFloat = 300
    static let labelRange: ClosedRange<CGFloat> = 180...640
    private var labelWidth: CGFloat { state.timelineLabelWidth }
    /// Two lines: the command, and what it does or what it did.
    static let rowHeight: CGFloat = 36
    static let trailing: CGFloat = DS.Space.l
    /// The lanes' coordinate space: the cursor and every track's pointer share it.
    static let space = "agent-timeline"

    var body: some View {
        VStack(spacing: 0) {
            toolbar
                .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.s)
            Divider()
            if let frozenEnd {
                content(end: frozenEnd, live: false)
            } else {
                // Once a second: the right edge is now, so a live session moves left as it runs.
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    content(end: ctx.date.timeIntervalSince1970, live: session.isLive)
                }
            }
            Divider()
            TimelineDetailStrip(state: state, project: session.cwd, traceable: !entries.isEmpty, actions: actions)
                .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.s)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .listCard()
        .task(id: lanes.map(\.id)) {
            state.words.request(lanes.filter { $0.kind == .command }.prefix(40).map(\.title), said: said)
        }
    }

    // MARK: Toolbar

    /// The prompt the lanes are narrowed to, as the transcript has it now: the latest one's end arrives with the next.
    private var prompt: AgentTimeline.PromptSpan? {
        state.promptSpan.map { p in AgentTimeline.promptSpans(entries).first { $0.id == p.id } ?? p }
    }

    @ViewBuilder private var toolbar: some View {
        if let prompt { promptBar(prompt) } else { rangeBar }
    }

    /// Narrowed to one prompt: back, the prompts either side, its words, and the trace for it.
    private func promptBar(_ p: AgentTimeline.PromptSpan) -> some View {
        let all = AgentTimeline.promptSpans(entries)
        let i = all.firstIndex { $0.id == p.id }
        return HStack(spacing: DS.Space.s) {
            Button { withAnimation(.snappy(duration: 0.25)) { state.promptSpan = nil } } label: {
                Label("Back", systemImage: "chevron.left")
            }
            .buttonStyle(.glass).controlSize(.small)
            .help("Back to \(state.range == .session ? "the whole session" : "the last " + state.range.title)")
            HStack(spacing: 2) {
                stepButton("arrow.left", "The prompt before", to: i.flatMap { $0 > 0 ? all[$0 - 1] : nil })
                stepButton("arrow.right", "The prompt after", to: i.flatMap { $0 + 1 < all.count ? all[$0 + 1] : nil })
            }
            SymbolTile(symbol: "person.fill", color: .secondary, size: 16)
            Text(Date(timeIntervalSince1970: p.start).formatted(date: .omitted, time: .shortened))
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            Text(AgentGraph.flat(p.text)).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.tail)
                .help(p.text.prefix(400))
                .layoutPriority(-1)
            Text(p.end.map { AgentTraceTitles.duration($0 - p.start) } ?? "running").font(.caption).foregroundStyle(.secondary)
                .fixedSize()
            Spacer(minLength: DS.Space.s)
            Button("Show in Trace") { state.show(turn: p.id) }
                .buttonStyle(.glass).controlSize(.small)
                .help("This prompt in the trace, its reasoning, replies and calls")
            openAllButton
        }
    }

    private func stepButton(_ symbol: String, _ help: String, to p: AgentTimeline.PromptSpan?) -> some View {
        Button { withAnimation(.snappy(duration: 0.25)) { state.promptSpan = p } } label: { Image(systemName: symbol) }
            .buttonStyle(.glass).controlSize(.small)
            .disabled(p == nil)
            .help(help)
            .accessibilityLabel(help)
    }

    private var rangeBar: some View {
        HStack(spacing: DS.Space.m) {
            IconSegments(selection: $state.range, items: AgentTimeline.Range.allCases.map {
                .init(value: $0, title: $0.title, symbol: nil,
                      help: $0 == .session ? "From the session's start to now" : "The last \($0.title)")
            })
            .help("How much time the lanes show. Pinch the lanes to zoom")
            if state.windowEdge != nil, state.range != .session {
                Button { withAnimation(.snappy(duration: 0.25)) { state.windowEdge = nil } } label: {
                    Label(frozenEnd == nil ? "Back to Now" : "Back to the End", systemImage: "arrow.right.to.line")
                }
                .buttonStyle(.glass).controlSize(.small)
                .help("Move the window back to the latest calls and follow them")
            }
            Spacer(minLength: DS.Space.s)
            Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                .layoutPriority(-1)
            openAllButton
        }
    }

    private var openAllButton: some View {
        let all = AgentTimeline.openable(lanes)
        return Button(state.lanesOpen.isEmpty ? "Open All" : "Fold All") {
            withAnimation(.snappy(duration: 0.25)) { state.lanesOpen = state.lanesOpen.isEmpty ? all : [] }
        }
        .buttonStyle(.glass).controlSize(.small)
        .disabled(all.isEmpty)
        .help(state.lanesOpen.isEmpty ? "Open every lane: what each command started, and where it read and connected"
              : "Fold every lane into one row")
    }

    /// "14 commands · 3 worth a look": what the lanes hold.
    private var summary: String {
        let commands = lanes.filter { $0.kind == .command || $0.kind == .program }.count
        let flagged = lanes.filter(\.flagged).count
        return "\(commands) command\(commands == 1 ? "" : "s")" + (flagged > 0 ? " · \(flagged) worth a look" : "")
    }

    static var legend: some View {
        HStack(spacing: DS.Space.m) {
            legendItem("Ran") { RoundedRectangle(cornerRadius: 2).fill(EventKind.exec.color.opacity(0.45)).frame(width: 14, height: 7) }
            legendItem("Read") { Circle().fill(EventKind.file.color.opacity(0.7)).frame(width: 6, height: 6) }
            legendItem("Wrote") { RoundedRectangle(cornerRadius: 1.5).fill(EventKind.file.color).frame(width: 8, height: 8) }
            legendItem("Connected") { Circle().fill(EventKind.net.color).frame(width: 7, height: 7) }
            legendItem("Worth a look") {
                Image(systemName: "exclamationmark.triangle.fill").font(DS.Face.mark).foregroundStyle(DS.attention)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private static func legendItem(_ title: String, @ViewBuilder _ mark: () -> some View) -> some View {
        HStack(spacing: 4) {
            mark().accessibilityHidden(true)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Lanes

    @ViewBuilder private func content(end: Double, live: Bool) -> some View {
        let start = session.started.timeIntervalSince1970
        let prompt = prompt
        let edge = state.range == .session || prompt != nil ? nil : state.windowEdge
        let window = prompt.map { AgentTimeline.window($0, now: end) }
            ?? AgentTimeline.window(state.range, sessionStart: start, end: end, edge: edge)
        let following = live && edge == nil && prompt?.end == nil
        let rows = AgentTimeline.rows(lanes, open: state.lanesOpen, allOpen: filtered, in: window)
        // Narrowed to a prompt, what ran before it is meant to be out of view.
        let hidden = prompt == nil ? lanes.filter { $0.last < window.lowerBound }.count : 0
        let whole = min(start, window.lowerBound)...max(end, start + 60)
        let overview = state.range != .session && prompt == nil
        VStack(spacing: 0) {
            if overview {
                HStack(spacing: DS.Space.s) {
                    Text("Session").font(.caption).foregroundStyle(.secondary)
                        .frame(width: labelWidth - DS.Space.m - DS.Space.s, alignment: .trailing)
                    TimelineOverview(slices: AgentTimeline.density(lanes, over: whole, count: 120), session: whole,
                                     window: window, following: edge == nil) { new in state.windowEdge = new }
                        .frame(height: 26)
                }
                .padding(.leading, DS.Space.m).padding(.trailing, Self.trailing).padding(.top, DS.Space.s)
            }
            TimelineRuler(window: window, live: following)
                .frame(height: 24)
                .padding(.leading, labelWidth).padding(.trailing, Self.trailing)
            Divider()
            if !entries.isEmpty {
                TimelineConversation(entries: entries, window: window, now: end, hover: hover, state: state)
                Divider()
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        TimelineLaneRow(row: row, window: window, live: following, now: end,
                                        words: state.words.enabled && row.lane.kind == .command
                                            ? CommandWords.lookup(row.lane.title, said: said, made: state.words.made)?.text : nil,
                                        traceable: !entries.isEmpty, state: state, hover: hover, actions: actions)
                    }
                    if hidden > 0 { earlier(hidden) }
                }
                .padding(.vertical, DS.Space.xs)
                .overlay {
                    if rows.isEmpty, hidden == 0 {
                        Text(filtered ? "Nothing in this session matches the search." : "Nothing recorded for this session in the list yet.")
                            .font(.callout).foregroundStyle(.secondary).padding(.top, 40)
                    }
                }
            }
            .clearsAskBar()
            .frame(maxHeight: .infinity)
            .gesture(MagnifyGesture().onEnded { g in
                withAnimation(.snappy(duration: 0.25)) {
                    // Out of a prompt first: pinching out goes back to the span it came from.
                    if state.promptSpan != nil {
                        if g.magnification < 0.87 { state.promptSpan = nil }
                        return
                    }
                    if g.magnification > 1.15 { state.range = state.range.closer }
                    if g.magnification < 0.87 { state.range = state.range.wider }
                }
            })
        }
        .overlay {
            TimelineCursor(hover: hover, window: window, project: session.cwd, trackX: labelWidth,
                           trailing: Self.trailing, rulerY: overview ? 24 + 26 + DS.Space.s : 24)
        }
        .overlay(alignment: .topLeading) {
            // The names column's edge, from the ruler down: drag it to read long commands, or to give the tracks room.
            GeometryReader { geo in
                ColumnResizer(width: $state.timelineLabelWidth,
                              range: Self.labelRange.lowerBound...max(Self.labelRange.lowerBound,
                                                                     min(Self.labelRange.upperBound, geo.size.width - 240)),
                              standard: Self.labelWidth, space: Self.space)
                    .offset(x: labelWidth - ColumnResizer.grab / 2)
            }
            .padding(.top, overview ? 26 + DS.Space.s : 0)
        }
        .coordinateSpace(name: Self.space)
    }

    /// Lanes that ended before the window: say so, and offer the whole session.
    private func earlier(_ n: Int) -> some View {
        HStack(spacing: DS.Space.s) {
            Text("\(n) earlier lane\(n == 1 ? "" : "s") before this window").font(.caption).foregroundStyle(.secondary)
            Button("Show Session") { withAnimation(.snappy(duration: 0.25)) { state.range = .session } }
                .buttonStyle(.glass).controlSize(.small)
                .help("Show the whole session, from its start")
        }
        .padding(.vertical, DS.Space.m)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - A lane

private struct TimelineLaneRow: View {
    let row: AgentTimeline.Row
    let window: ClosedRange<Double>
    let live: Bool
    let now: Double
    /// The command in plain words, when known.
    let words: String?
    /// The session has a transcript: a command's name finds the call that ran it.
    let traceable: Bool
    @ObservedObject var state: AgentsState
    let hover: TimelineHover
    let actions: HUDActions
    @StateObject private var over = ExpandState()
    /// The pointer on the name: a name that finds its call lights up like a button.
    @StateObject private var onName = ExpandState()

    private var lane: AgentLane { row.lane }
    /// Folded, a lane draws what is below it too.
    private var spans: [AgentLane.Span] { row.open ? lane.spans : lane.allSpans }
    private var marks: [AgentLane.Mark] { row.open ? lane.marks : lane.allMarks }

    var body: some View {
        HStack(spacing: 0) {
            label.frame(width: state.timelineLabelWidth, alignment: .leading)
            GeometryReader { geo in
                track(width: geo.size.width)
            }
            .padding(.trailing, AgentTimelineView.trailing)
        }
        .frame(height: AgentTimelineView.rowHeight)
        .background {
            // No stripes: the hover band follows the pointer across the row instead.
            Rectangle().fill(over.open ? DS.insetFill : Color.clear)
        }
        .onHover { over.open = $0 }
        .contextMenu { menu }
    }

    // MARK: Label

    /// A command's name finds it in the trace, its arrow opens it. Elsewhere the name opens the lane.
    private var findsCall: Bool { traceable && (lane.kind == .command || lane.kind == .program) }

    private var label: some View {
        HStack(spacing: 6) {
            Button { toggle() } label: {
                Image(systemName: "chevron.right")
                    .font(DS.Face.mark)
                    .rotationEffect(.degrees(row.open ? 90 : 0))
                    .foregroundStyle(.secondary)
                    .frame(width: 12, height: AgentTimelineView.rowHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(lane.children.isEmpty ? 0 : 1)
            .disabled(lane.children.isEmpty)
            .help(row.open ? "Fold the lane" : "Open the lane: what this command started and touched")
            .accessibilityLabel(row.open ? "Fold \(lane.title)" : "Open \(lane.title)")
            .accessibilityHidden(lane.children.isEmpty)
            Button { findsCall ? state.show(inTrace: laneEvents) : toggle() } label: { name }
                .buttonStyle(.plain)
                .background {
                    if findsCall, onName.open {
                        RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).fill(Color.primary.opacity(0.08))
                            .strokeBorder(Color.primary.opacity(0.25), lineWidth: 0.5)
                            .padding(.vertical, 3).padding(.horizontal, -4)
                    }
                }
                .pointerStyle(findsCall ? .link : nil)
                .onHover { onName.open = $0 }
                .animation(.snappy(duration: 0.15), value: onName.open)
                .help((words.map { $0 + "\n" } ?? "") + (lane.detail.isEmpty ? lane.title : lane.detail)
                      + (findsCall ? "\nClick to find the call that ran it in the trace" : ""))
                .accessibilityLabel(accessibilityText)
                .accessibilityHint(findsCall ? "Shows the call that ran it in the trace"
                                   : lane.children.isEmpty ? "" : row.open ? "Folds the lane" : "Opens the lane")
        }
        .padding(.leading, DS.Space.m + CGFloat(row.depth) * 16)
        .padding(.trailing, DS.Space.s)
        .frame(maxHeight: .infinity)
        .background {
            // A command at work now: its name lit. Folders and places keep the dot.
            RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).fill(.clear)
                .liveGlow(running && (lane.kind == .command || lane.kind == .program), radius: DS.Radius.chip)
                .padding(.vertical, 3).padding(.leading, DS.Space.xs + CGFloat(row.depth) * 16).padding(.trailing, 2)
        }
        .background(alignment: .leading) { rails }
    }

    /// What the lane itself ran and touched (all below it when it has nothing of its own).
    private var laneEvents: [ActivityEvent] {
        let own = lane.spans.map(\.event) + lane.marks.map(\.event)
        return own.isEmpty ? lane.allSpans.map(\.event) + lane.allMarks.map(\.event) : own
    }

    private var name: some View {
        HStack(spacing: 6) {
            icon
                .overlay(alignment: .bottomTrailing) {
                    if running { PulseDot(color: .exec).scaleEffect(0.8).offset(x: 3, y: 3) }
                }
            VStack(alignment: .leading, spacing: 1) {
                Text(lane.title)
                    .font((lane.kind == .files || lane.kind == .network ? Font.callout : DS.Face.dataLarge).weight(.medium))
                    .lineLimit(1).truncationMode(.middle)
                Text(subtitle)
                    .font(.caption).foregroundStyle(words == nil ? .tertiary : .secondary)
                    .lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if lane.flagged {
                Image(systemName: "exclamationmark.triangle.fill").font(DS.Face.mark).foregroundStyle(DS.attention)
                    .help("Worth a look: " + lane.reasons.sorted().joined(separator: ", "))
                    .accessibilityHidden(true)
            }
            if findsCall, onName.open {
                // Where a click goes, as the prompt pills show their zoom sign.
                Image(systemName: "text.book.closed").font(DS.Face.mark).foregroundStyle(.secondary)
                    .transition(.opacity).accessibilityHidden(true)
            } else if !count.isEmpty {
                Text(count).font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
            }
        }
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    /// A thin line for each level above: the lanes inside a command read as its own.
    private var rails: some View {
        HStack(spacing: 0) {
            ForEach(0..<row.depth, id: \.self) { _ in
                Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1).padding(.leading, 5).frame(width: 16, alignment: .leading)
            }
        }
        .padding(.leading, DS.Space.m)
        .accessibilityHidden(true)
    }

    /// Something in it moved in the last seconds of a live session.
    private var running: Bool { live && lane.last >= now - 4 }

    @ViewBuilder private var icon: some View {
        switch lane.kind {
        case .command: KindTile(kind: .exec, size: 16)
        case .program: SymbolTile(symbol: "square.stack.3d.up.fill", color: EventKind.exec.color, size: 16)
        case .files, .folder: KindTile(kind: .file, size: 16)
        case .network, .destination: KindTile(kind: .net, size: 16)
        }
    }

    /// "×3" for a command run three times, the number of calls for a place.
    private var count: String {
        lane.runs > 1 ? "×\(lane.runs)" : lane.kind == .command ? "" : lane.allMarks.count.formatted()
    }

    /// The second line: what the command does in plain words, else what the lane holds.
    private var subtitle: String {
        if let words { return words }
        let reads = lane.allMarks.filter { $0.kind == .file && !$0.write }.count
        let writes = lane.allMarks.filter(\.write).count, nets = lane.allMarks.filter { $0.kind == .net }.count
        let started = lane.allSpans.count - lane.spans.count
        var parts: [String] = []
        if lane.kind == .program { parts.append(lane.detail) }
        if started > 0 { parts.append("started \(started)") }
        if reads > 0 { parts.append("\(reads) read\(reads == 1 ? "" : "s")") }
        if writes > 0 { parts.append("\(writes) written") }
        if nets > 0 { parts.append("\(nets) connection\(nets == 1 ? "" : "s")") }
        if parts.isEmpty, let first = lane.allSpans.first {
            parts.append(Date(timeIntervalSince1970: first.start).formatted(date: .omitted, time: .standard))
        }
        return parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        var parts = [lane.title]
        if lane.runs > 1 { parts.append("ran \(lane.runs) times") }
        let n = lane.allMarks.count
        if n > 0 { parts.append("\(n) call\(n == 1 ? "" : "s")") }
        if running { parts.append("running now") }
        if lane.flagged { parts.append("worth a look: " + lane.reasons.sorted().joined(separator: ", ")) }
        return parts.joined(separator: ", ")
    }

    private func toggle() {
        guard !lane.children.isEmpty else { return }
        withAnimation(.snappy(duration: 0.2)) {
            if state.lanesOpen.contains(lane.id) { state.lanesOpen.remove(lane.id) } else { state.lanesOpen.insert(lane.id) }
        }
    }

    // MARK: Track

    private func x(_ t: Double, _ width: CGFloat) -> CGFloat {
        CGFloat((t - window.lowerBound) / (window.upperBound - window.lowerBound)) * width
    }

    private func track(width: CGFloat) -> some View {
        let pinned = state.pinned?.seq
        return Canvas { ctx, size in
            let mid = size.height / 2
            for t in AgentTimeline.ticks(window) {
                ctx.fill(Path(CGRect(x: x(t, width), y: 0, width: 0.5, height: size.height)), with: .color(.primary.opacity(0.05)))
            }
            // Runs: its own solid, those of the lanes folded into it fainter.
            let own = Set(lane.spans.map(\.event.seq))
            for s in spans where s.end >= window.lowerBound && s.start <= window.upperBound {
                let x0 = max(0, x(s.start, width)), x1 = min(width, x(s.end, width))
                let mine = own.contains(s.event.seq)
                let rect = CGRect(x: x0, y: mid - (mine ? 6 : 4), width: max(4, x1 - x0), height: mine ? 12 : 8)
                let path = Path(roundedRect: rect, cornerRadius: mine ? 4 : 3)
                ctx.fill(path, with: .color(EventKind.exec.color.opacity(mine ? 0.45 : 0.18)))
                if s.flagged { ctx.stroke(path, with: .color(DS.attention), lineWidth: 1.5) }
                if s.event.seq == pinned { ctx.stroke(path, with: .color(.primary), lineWidth: 1.5) }
            }
            // Calls: one shape per pixel and kind, so a thousand reads of one folder stay cheap.
            var drawn: Set<Int> = []
            for m in marks where m.ts >= window.lowerBound && m.ts <= window.upperBound {
                let px = x(m.ts, width)
                let key = Int(px) * 8 + (m.kind == .net ? 1 : m.write ? 2 : 0) + (m.reason != nil ? 4 : 0)
                guard drawn.insert(key).inserted || m.event.seq == pinned else { continue }
                draw(m, at: CGPoint(x: px, y: mid), in: &ctx)
                if m.event.seq == pinned {
                    ctx.stroke(Path(ellipseIn: CGRect(x: px - 7, y: mid - 7, width: 14, height: 14)), with: .color(.primary), lineWidth: 1.5)
                }
            }
            if live { ctx.fill(Path(CGRect(x: size.width - 1, y: 0, width: 1, height: size.height)), with: .color(.primary.opacity(0.35))) }
        }
        .contentShape(Rectangle())
        .onContinuousHover(coordinateSpace: .named(AgentTimelineView.space)) { phase in
            switch phase {
            case .active(let p):
                let e = nearest(p.x - state.timelineLabelWidth, width: width)
                hover.lane = lane.title
                hover.laneID = lane.id
                if hover.note != nil { hover.note = nil }
                if hover.event?.seq != e?.seq { hover.event = e }
                hover.point = p
            case .ended:
                guard hover.laneID == lane.id else { return }
                hover.point = nil
                hover.event = nil
            }
        }
        .onTapGesture(coordinateSpace: .local) { p in
            state.pinned = nearest(p.x, width: width)
            state.pinnedLane = lane.title
        }
        .accessibilityElement()
        .accessibilityLabel("\(lane.title): \(accessibilitySummary)")
    }

    private func draw(_ m: AgentLane.Mark, at p: CGPoint, in ctx: inout GraphicsContext) {
        if m.reason != nil {
            var tri = Path()
            tri.move(to: CGPoint(x: p.x, y: p.y - 6))
            tri.addLine(to: CGPoint(x: p.x + 5.5, y: p.y + 4))
            tri.addLine(to: CGPoint(x: p.x - 5.5, y: p.y + 4))
            tri.closeSubpath()
            ctx.fill(tri, with: .color(DS.attention))
        } else if m.kind == .net {
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7)), with: .color(EventKind.net.color))
        } else if m.write {
            ctx.fill(Path(roundedRect: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8), cornerRadius: 1.5),
                     with: .color(EventKind.file.color))
        } else {
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(EventKind.file.color.opacity(0.7)))
        }
    }

    /// The call nearest the pointer, within a few points: a mark first, else the run under it.
    private func nearest(_ px: CGFloat, width: CGFloat) -> ActivityEvent? {
        let close = marks.filter { $0.ts >= window.lowerBound && $0.ts <= window.upperBound }
            .map { (abs(x($0.ts, width) - px), $0.event) }
            .filter { $0.0 <= 6 }
            .min { $0.0 < $1.0 }
        if let close { return close.1 }
        return spans.last { x($0.start, width) - 3 <= px && px <= max(x($0.end, width), x($0.start, width) + 3) }?.event
    }

    private var accessibilitySummary: String {
        let inWindow = marks.filter { $0.ts >= window.lowerBound }
        let writes = inWindow.filter(\.write).count, nets = inWindow.filter { $0.kind == .net }.count
        let reads = inWindow.count - writes - nets
        return "\(spans.count) run\(spans.count == 1 ? "" : "s"), \(reads) reads, \(writes) writes, \(nets) connections"
    }

    @ViewBuilder private var menu: some View {
        let latest = (lane.allMarks.map(\.event) + lane.allSpans.map(\.event)).max { $0.ts < $1.ts }
        if findsCall { Button("Show in Trace", systemImage: "text.book.closed") { state.show(inTrace: laneEvents) } }
        if let e = lane.spans.last?.event ?? latest {
            Button("Ask AI…", systemImage: "sparkles") { actions.askAI(e) }
            if e.kind == .exec { Button("Launch Chain…") { actions.showLaunchChain(e) } }
            Button("Watch Closely", systemImage: "binoculars") { actions.watch(e) }
        }
        if !lane.children.isEmpty { Button(row.open ? "Fold Lane" : "Open Lane") { toggle() } }
        Button("Copy") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(lane.detail.isEmpty ? lane.title : lane.detail, forType: .string)
        }
    }
}

// MARK: - Detail strip

/// Under the lanes: the call you clicked, in words, with what you can do with it.
private struct TimelineDetailStrip: View {
    @ObservedObject var state: AgentsState
    let project: String
    let traceable: Bool
    let actions: HUDActions

    var body: some View {
        let e = state.pinned
        let lane = state.pinnedLane
        HStack(spacing: DS.Space.s) {
            if let e {
                KindTile(kind: e.kind, size: 18)
                Text(SessionDetail.verb(e)).font(.callout.weight(.medium))
                Text(SessionDetail.object(e)).font(DS.Face.dataLarge)
                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                Text(Date(timeIntervalSince1970: e.ts).formatted(date: .omitted, time: .standard))
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                if !lane.isEmpty, lane != SessionDetail.object(e) {
                    Text("in \(lane)").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                if let reason = AgentActivity.flagReason(e, project: project) {
                    Label(reason.prefix(1).uppercased() + reason.dropFirst(), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(DS.attention).lineLimit(1)
                }
                Spacer(minLength: DS.Space.s)
                HStack(spacing: DS.Space.s) {
                    if traceable {
                        Button { state.show(inTrace: [e]) } label: { Label("Show in Trace", systemImage: "text.book.closed") }
                            .help("The tool call that caused it, opened and marked in the trace")
                    }
                    Button { actions.askAI(e) } label: { Label("Ask AI…", systemImage: "sparkles") }
                        .help("Is this dangerous? The AI reads this call's evidence")
                    if e.kind == .exec { Button("Launch Chain…") { actions.showLaunchChain(e) } }
                    Button("Clear") { state.pinned = nil }.help("Let go of the call you clicked")
                }
                .buttonStyle(.glass).controlSize(.small).fixedSize()
            } else {
                AgentTimelineView.legend
                Spacer(minLength: DS.Space.m)
                Text("Click a mark to keep it here")
                    .font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.tail)
                    .layoutPriority(-1)
            }
        }
        .frame(height: 24)
        .accessibilityElement(children: .contain)
    }
}
