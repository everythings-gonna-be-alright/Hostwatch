import AppKit
import SwiftUI

// Events ▸ Agents ▸ Timeline: a session as lanes over time. Each command is a lane, its bars when it ran, its
// marks what it read, wrote and reached. A folded lane draws everything below it. Point at a mark to read the
// call, click it to keep it in the strip below. Live sessions scroll with the clock.

/// What the pointer is over: kept out of `AgentsState`, so moving the mouse redraws the strip and not the lanes.
@MainActor
final class TimelineHover: ObservableObject {
    @Published var event: ActivityEvent?
    @Published var lane = ""
}

struct AgentTimelineView: View {
    let lanes: [AgentLane]
    let session: AgentSession
    /// Time Travel: the session's newest moment, the right edge. Nil while live: the clock is.
    let frozenEnd: Double?
    let filtered: Bool
    let actions: HUDActions
    @ObservedObject var state: AgentsState
    @StateObject private var hover = TimelineHover()

    static let labelWidth: CGFloat = 300
    static let rowHeight: CGFloat = 26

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
            TimelineDetailStrip(hover: hover, state: state, project: session.cwd, actions: actions)
                .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.s)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .listCard()
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: DS.Space.m) {
            IconSegments(selection: $state.range, items: AgentTimeline.Range.allCases.map {
                .init(value: $0, title: $0.title, symbol: $0 == .session ? "arrow.left.and.right" : "clock",
                      help: $0 == .session ? "From the session's start to now" : "The last \($0.title)")
            })
            .help("How much time the lanes show")
            Spacer(minLength: DS.Space.s)
            legend
            Spacer(minLength: DS.Space.s)
            let all = AgentTimeline.openable(lanes)
            Button(state.lanesOpen.isEmpty ? "Expand All" : "Collapse All") {
                withAnimation(.snappy(duration: 0.25)) { state.lanesOpen = state.lanesOpen.isEmpty ? all : [] }
            }
            .buttonStyle(.glass).controlSize(.small)
            .disabled(all.isEmpty)
            .help(state.lanesOpen.isEmpty ? "Open every lane: what each command started, and where it read and connected"
                  : "Fold every lane into one row")
        }
    }

    private var legend: some View {
        HStack(spacing: DS.Space.m) {
            legendItem("Ran") { RoundedRectangle(cornerRadius: 2).fill(EventKind.exec.color.opacity(0.6)).frame(width: 14, height: 7) }
            legendItem("Read") { Circle().fill(EventKind.file.color.opacity(0.7)).frame(width: 6, height: 6) }
            legendItem("Wrote") { RoundedRectangle(cornerRadius: 1.5).fill(EventKind.file.color).frame(width: 8, height: 8) }
            legendItem("Connected") { Circle().fill(EventKind.net.color).frame(width: 7, height: 7) }
            legendItem("Worth a look") {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9)).foregroundStyle(DS.attention)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func legendItem(_ title: String, @ViewBuilder _ mark: () -> some View) -> some View {
        HStack(spacing: 4) {
            mark().accessibilityHidden(true)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Lanes

    @ViewBuilder private func content(end: Double, live: Bool) -> some View {
        let window = AgentTimeline.window(state.range, sessionStart: session.started.timeIntervalSince1970, end: end)
        let rows = AgentTimeline.rows(lanes, open: state.lanesOpen, allOpen: filtered, after: window.lowerBound)
        let hidden = lanes.filter { $0.last < window.lowerBound }.count
        VStack(spacing: 0) {
            TimelineRuler(window: window, live: live)
                .frame(height: 22)
                .padding(.leading, Self.labelWidth)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        TimelineLaneRow(row: row, window: window, live: live, state: state, hover: hover, actions: actions)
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
            .frame(maxHeight: .infinity)
        }
    }

    /// Lanes that ended before the window: say so, and offer the whole session.
    private func earlier(_ n: Int) -> some View {
        HStack(spacing: DS.Space.s) {
            Text("\(n) earlier lane\(n == 1 ? "" : "s") before this window").font(.caption).foregroundStyle(.secondary)
            Button("Show Session") { state.range = .session }
                .buttonStyle(.glass).controlSize(.small)
                .help("Show the whole session, from its start")
        }
        .padding(.vertical, DS.Space.m)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Ruler

/// The times above the lanes, on the same scale as their tracks, with "now" at the right edge while live.
private struct TimelineRuler: View {
    let window: ClosedRange<Double>
    let live: Bool

    var body: some View {
        Canvas { ctx, size in
            let span = window.upperBound - window.lowerBound
            let ticks = AgentTimeline.ticks(window)
            let seconds = ticks.count > 1 && ticks[1] - ticks[0] < 60
            for t in ticks {
                let x = CGFloat((t - window.lowerBound) / span) * size.width
                ctx.fill(Path(CGRect(x: x, y: size.height - 5, width: 0.5, height: 5)), with: .color(.secondary.opacity(0.6)))
                let date = Date(timeIntervalSince1970: t)
                let label = seconds ? date.formatted(.dateTime.hour().minute().second()) : date.formatted(.dateTime.hour().minute())
                guard x > 24, x < size.width - (live ? 44 : 24) else { continue }
                ctx.draw(Text(label).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary),
                         at: CGPoint(x: x, y: size.height / 2 - 2))
            }
            if live {
                ctx.draw(Text("now").font(.system(size: 10, weight: .semibold)).foregroundStyle(.primary),
                         at: CGPoint(x: size.width - 4, y: size.height / 2 - 2), anchor: .trailing)
            }
        }
        .padding(.trailing, DS.Space.l)
        .accessibilityElement()
        .accessibilityLabel("From \(Date(timeIntervalSince1970: window.lowerBound).formatted(date: .omitted, time: .shortened)) to "
                            + (live ? "now" : Date(timeIntervalSince1970: window.upperBound).formatted(date: .omitted, time: .shortened)))
    }
}

// MARK: - A lane

private struct TimelineLaneRow: View {
    let row: AgentTimeline.Row
    let window: ClosedRange<Double>
    let live: Bool
    @ObservedObject var state: AgentsState
    let hover: TimelineHover
    let actions: HUDActions
    @StateObject private var over = ExpandState()

    private var lane: AgentLane { row.lane }
    /// Folded, a lane draws what is below it too.
    private var spans: [AgentLane.Span] { row.open ? lane.spans : lane.allSpans }
    private var marks: [AgentLane.Mark] { row.open ? lane.marks : lane.allMarks }

    var body: some View {
        HStack(spacing: 0) {
            label.frame(width: AgentTimelineView.labelWidth, alignment: .leading)
            GeometryReader { geo in
                track(width: geo.size.width)
            }
            .padding(.trailing, DS.Space.l)
        }
        .frame(height: AgentTimelineView.rowHeight)
        .background {
            Rectangle().fill(over.open ? DS.insetFill : row.depth == 0 ? Color.clear : Color.primary.opacity(0.02))
        }
        .onHover { over.open = $0 }
        .contextMenu { menu }
    }

    // MARK: Label

    private var label: some View {
        Button { toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .rotationEffect(.degrees(row.open ? 90 : 0))
                    .foregroundStyle(.secondary)
                    .frame(width: 12)
                    .opacity(lane.children.isEmpty ? 0 : 1)
                    .accessibilityHidden(true)
                icon
                Text(lane.title)
                    .font(.system(size: 12, design: lane.kind == .files || lane.kind == .network ? .default : .monospaced))
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                if lane.flagged {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(DS.attention)
                        .help("Worth a look: " + lane.reasons.sorted().joined(separator: ", "))
                        .accessibilityHidden(true)
                }
                Text(count).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.leading, DS.Space.m + CGFloat(row.depth) * 16)
            .padding(.trailing, DS.Space.s)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(lane.detail.isEmpty ? lane.title : lane.detail)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint(lane.children.isEmpty ? "" : row.open ? "Folds the lane" : "Opens the lane")
    }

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

    private var accessibilityText: String {
        var parts = [lane.title]
        if lane.runs > 1 { parts.append("ran \(lane.runs) times") }
        let n = lane.allMarks.count
        if n > 0 { parts.append("\(n) call\(n == 1 ? "" : "s")") }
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
                let rect = CGRect(x: x0, y: mid - 5, width: max(3, x1 - x0), height: 10)
                let path = Path(roundedRect: rect, cornerRadius: 3)
                ctx.fill(path, with: .color(EventKind.exec.color.opacity(own.contains(s.event.seq) ? 0.55 : 0.22)))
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
        .onContinuousHover { phase in
            switch phase {
            case .active(let p):
                let e = nearest(p.x, width: width)
                if hover.event?.seq != e?.seq { hover.event = e; hover.lane = lane.title }
            case .ended:
                if hover.lane == lane.title { hover.event = nil }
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

/// Under the lanes: the call the pointer is on, or the one clicked, in words, with what you can do with it.
private struct TimelineDetailStrip: View {
    @ObservedObject var hover: TimelineHover
    @ObservedObject var state: AgentsState
    let project: String
    let actions: HUDActions

    var body: some View {
        let e = hover.event ?? state.pinned
        let lane = hover.event != nil ? hover.lane : state.pinnedLane
        HStack(spacing: DS.Space.s) {
            if let e {
                KindTile(kind: e.kind, size: 18)
                Text(SessionDetail.verb(e)).font(.callout.weight(.medium))
                Text(SessionDetail.object(e)).font(.system(size: 12, design: .monospaced))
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
                    Button { actions.askAI(e) } label: { Label("Ask AI…", systemImage: "sparkles") }
                        .help("Is this dangerous? The AI reads this call's evidence")
                    if e.kind == .exec { Button("Launch Chain…") { actions.showLaunchChain(e) } }
                    if state.pinned != nil {
                        Button("Clear") { state.pinned = nil }.help("Let go of the call you clicked")
                    }
                }
                .buttonStyle(.glass).controlSize(.small).fixedSize()
            } else {
                Image(systemName: "cursorarrow.rays").foregroundStyle(.secondary).accessibilityHidden(true)
                Text("Point at a mark to read the call. Click it to keep it here. Click a lane's name to open what is inside it.")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .frame(height: 24)
        .accessibilityElement(children: .contain)
    }
}
