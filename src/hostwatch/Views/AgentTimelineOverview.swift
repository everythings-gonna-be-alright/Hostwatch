import SwiftUI

// The timeline's frame: the overview of the whole session (drag it to move the window), the ruler, and the cursor
// that follows the pointer across every lane with the call under it.

/// What the pointer is over: kept out of `AgentsState`, so moving the mouse redraws the cursor and not the lanes.
@MainActor
final class TimelineHover: ObservableObject {
    /// Where the pointer is, in the lanes' space (`AgentTimelineView.space`).
    @Published var point: CGPoint?
    @Published var event: ActivityEvent?
    /// A prompt, a thought, a reply or a tool call under the pointer, in the conversation rows.
    @Published var note: TranscriptEntry?
    var lane = ""
    var laneID = ""
}

// MARK: - Overview

/// The whole session as a thin density strip, calls stacked by kind, and a bracket for the window the lanes show.
/// Drag it, or click, to move the window. Moved to the right end, it follows now again.
struct TimelineOverview: View {
    let slices: [AgentTimeline.Slice]
    let session: ClosedRange<Double>
    let window: ClosedRange<Double>
    let following: Bool
    let move: (Double?) -> Void

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            Canvas { ctx, size in
                let top = CGFloat(max(1, slices.map(\.total).max() ?? 1))
                let w = size.width / CGFloat(max(1, slices.count))
                for (i, s) in slices.enumerated() where s.total > 0 {
                    var y = size.height
                    for (n, kind) in [(s.exec, EventKind.exec), (s.file, .file), (s.net, .net)] where n > 0 {
                        let h = max(1, CGFloat(n) / top * (size.height - 4))
                        y -= h
                        ctx.fill(Path(CGRect(x: CGFloat(i) * w, y: y, width: max(1, w - 0.5), height: h)),
                                 with: .color(kind.color.opacity(0.75)))
                    }
                    if s.flagged {
                        ctx.fill(Path(CGRect(x: CGFloat(i) * w, y: 0, width: max(1, w - 0.5), height: 2)), with: .color(DS.attention))
                    }
                }
                let x0 = x(window.lowerBound, size.width), x1 = x(window.upperBound, size.width)
                let bracket = Path(roundedRect: CGRect(x: x0, y: 0.5, width: max(6, x1 - x0), height: size.height - 1), cornerRadius: 4)
                ctx.fill(bracket, with: .color(.primary.opacity(0.08)))
                ctx.stroke(bracket, with: .color(.primary.opacity(0.55)), lineWidth: 1)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let span = window.upperBound - window.lowerBound
                let center = session.lowerBound + Double(g.location.x / max(1, width)) * (session.upperBound - session.lowerBound)
                let edge = center + span / 2
                move(edge >= session.upperBound - span * 0.02 ? nil : edge)
            })
        }
        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.primary.opacity(0.04)))
        .help(following ? "The whole session. Drag the frame to look back" : "The whole session. Drag the frame to the right end to follow now")
        .accessibilityElement()
        .accessibilityLabel("Session overview")
        .accessibilityValue(following ? "Showing the latest" : "Showing an earlier stretch")
        .accessibilityAdjustableAction { direction in
            let span = window.upperBound - window.lowerBound
            let edge = window.upperBound + (direction == .increment ? span / 2 : -span / 2)
            move(edge >= session.upperBound ? nil : edge)
        }
    }

    private func x(_ t: Double, _ width: CGFloat) -> CGFloat {
        CGFloat((t - session.lowerBound) / max(1, session.upperBound - session.lowerBound)) * width
    }
}

// MARK: - Ruler

/// The times above the lanes, on the same scale as their tracks, with "now" at the right edge while it follows.
struct TimelineRuler: View {
    let window: ClosedRange<Double>
    let live: Bool

    var body: some View {
        Canvas { ctx, size in
            let span = window.upperBound - window.lowerBound
            let ticks = AgentTimeline.ticks(window)
            let seconds = ticks.count > 1 && ticks[1] - ticks[0] < 60
            // A label only where it has room: never closer than 64 points to the one before, or to "now".
            var lastLabel = -CGFloat.infinity
            for t in ticks {
                let x = CGFloat((t - window.lowerBound) / span) * size.width
                ctx.fill(Path(CGRect(x: x, y: size.height - 5, width: 0.5, height: 5)), with: .color(.secondary.opacity(0.6)))
                guard x > 28, x < size.width - (live ? 56 : 28), x - lastLabel >= 64 else { continue }
                lastLabel = x
                ctx.draw(Text(TimelineRuler.label(t, seconds: seconds)).font(.caption).monospacedDigit().foregroundStyle(.secondary),
                         at: CGPoint(x: x, y: size.height / 2 - 2))
            }
            if live {
                ctx.draw(Text("now").font(.caption.weight(.semibold)).foregroundStyle(.primary),
                         at: CGPoint(x: size.width - 4, y: size.height / 2 - 2), anchor: .trailing)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("From \(Date(timeIntervalSince1970: window.lowerBound).formatted(date: .omitted, time: .shortened)) to "
                            + (live ? "now" : Date(timeIntervalSince1970: window.upperBound).formatted(date: .omitted, time: .shortened)))
    }

    static func label(_ t: Double, seconds: Bool) -> String {
        let date = Date(timeIntervalSince1970: t)
        return seconds ? date.formatted(.dateTime.hour().minute().second()) : date.formatted(.dateTime.hour().minute())
    }
}

// MARK: - Cursor

/// A line through every lane at the pointer, its time on the ruler, and a card with the call under the pointer.
struct TimelineCursor: View {
    @ObservedObject var hover: TimelineHover
    let window: ClosedRange<Double>
    let project: String
    /// Where the tracks start and how wide they are, in the lanes' space.
    let trackX: CGFloat
    let trailing: CGFloat
    let rulerY: CGFloat

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width - trackX - trailing
            if let p = hover.point, p.x >= trackX, p.x <= trackX + width, width > 0 {
                let t = window.lowerBound + Double((p.x - trackX) / width) * (window.upperBound - window.lowerBound)
                Rectangle().fill(Color.primary.opacity(0.35))
                    .frame(width: 1, height: max(0, geo.size.height - rulerY))
                    .position(x: p.x, y: rulerY + (geo.size.height - rulerY) / 2)
                Text(TimelineRuler.label(t, seconds: true))
                    .font(.caption.weight(.semibold)).monospacedDigit()
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(.regularMaterial))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5))
                    .position(x: p.x, y: rulerY - 11)
                if hover.event != nil || hover.note != nil {
                    // Beside the pointer, turned to the side with room: near the right or bottom edge it flips.
                    let left = p.x > geo.size.width - 420, up = p.y > geo.size.height - 150
                    Group {
                        if let e = hover.event { card(e) } else if let n = hover.note { noteCard(n) }
                    }
                        .fixedSize()
                        .frame(width: geo.size.width, height: geo.size.height,
                               alignment: left ? (up ? .bottomTrailing : .topTrailing) : (up ? .bottomLeading : .topLeading))
                        .offset(x: left ? -(geo.size.width - p.x + 14) : p.x + 16,
                                y: up ? -(geo.size.height - p.y + 12) : p.y + 18)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func noteCard(_ n: TranscriptEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(TimelineCursor.noteTitle(n)).font(.callout.weight(.semibold))
                Text(Date(timeIntervalSince1970: n.ts).formatted(date: .omitted, time: .standard))
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                if let end = n.end, end - n.ts >= 0.5 {
                    Text(String(format: "%.1f s", end - n.ts)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                if n.failed { Label("Failed", systemImage: "xmark.circle").font(.caption).foregroundStyle(.secondary) }
            }
            if !n.target.isEmpty {
                Text(n.target).font(DS.Face.data).lineLimit(3).truncationMode(.middle)
                    .frame(maxWidth: 400, alignment: .leading)
            }
            if !n.text.isEmpty {
                Text(n.text).font(.caption).italic(n.kind == .thinking).foregroundStyle(.secondary).lineLimit(5)
                    .frame(maxWidth: 400, alignment: .leading)
            }
            Text("Click to read it in the trace").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
    }

    static func noteTitle(_ n: TranscriptEntry) -> String {
        switch n.kind {
        case .prompt: "You asked"
        case .thinking: "Thought"
        case .said: "Replied"
        case .tool: AgentTraceTitles.title(n.tool)
        }
    }

    private func card(_ e: ActivityEvent) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                KindTile(kind: e.kind, size: 16)
                Text(SessionDetail.verb(e)).font(.callout.weight(.semibold))
                Text(Date(timeIntervalSince1970: e.ts).formatted(date: .omitted, time: .standard))
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            Text(SessionDetail.object(e)).font(DS.Face.data)
                .lineLimit(2).truncationMode(.middle).frame(maxWidth: 380, alignment: .leading)
            if !hover.lane.isEmpty, hover.lane != SessionDetail.object(e) {
                Text("in \(hover.lane)").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: 380, alignment: .leading)
            }
            if let reason = AgentActivity.flagReason(e, project: project) {
                Label(reason.prefix(1).uppercased() + reason.dropFirst(), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(DS.attention)
            }
            Text("Click to keep it").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
    }
}

// MARK: - The conversation

/// Two rows above the lanes, from Claude Code's transcript: your prompts with the agent's reasoning and replies, and
/// its tool calls as bars from call to result. Calls that overlap in time get a track each, so their words never run
/// into each other. Click one to read it in the trace.
struct TimelineConversation: View {
    let entries: [TranscriptEntry]
    let window: ClosedRange<Double>
    let now: Double
    let hover: TimelineHover
    @ObservedObject var state: AgentsState

    static let trackHeight: CGFloat = 18
    static let maxTracks = 4

    var body: some View {
        let talk = entries.filter { $0.kind != .tool && $0.ts >= window.lowerBound && $0.ts <= window.upperBound }
        let tools = entries.filter { $0.kind == .tool && ($0.end ?? now) >= window.lowerBound && $0.ts <= window.upperBound }
        VStack(spacing: 0) {
            row("Prompts and reasoning", symbol: "person.fill", count: talk.filter { $0.kind == .prompt }.count, noun: "prompt",
                height: AgentTimelineView.rowHeight) { width, origin in talkTrack(talk, width: width, origin: origin) }
            // Tracks are worked out before layout, as if the track were 800 points wide: close enough to keep bars apart.
            let placed = AgentTimeline.tracks(tools.map { ($0.ts, $0.end ?? now) }, gap: gap(800), max: Self.maxTracks)
            let count = (placed.max() ?? 0) + 1
            row("Tool calls", symbol: "wrench.and.screwdriver.fill", count: tools.count, noun: "call",
                height: CGFloat(count) * Self.trackHeight + 10) { w, origin in toolTrack(tools, tracks: placed, width: w, origin: origin) }
        }
    }

    /// Seconds that make 8 points at this width: bars closer than that share no track either.
    private func gap(_ width: CGFloat) -> Double { (window.upperBound - window.lowerBound) / Double(width) * 8 }

    private func row(_ title: String, symbol: String, count: Int, noun: String, height: CGFloat,
                     @ViewBuilder track: @escaping (CGFloat, CGPoint) -> some View) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                SymbolTile(symbol: symbol, color: .secondary, size: 16)
                Text(title).font(.callout.weight(.medium)).lineLimit(1)
                Spacer(minLength: 4)
                Text(count.formatted()).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.leading, DS.Space.m + 18).padding(.trailing, DS.Space.s)
            .frame(width: state.timelineLabelWidth, alignment: .leading)
            GeometryReader { geo in track(geo.size.width, geo.frame(in: .named(AgentTimelineView.space)).origin) }
                .padding(.trailing, AgentTimelineView.trailing)
        }
        .frame(height: height)
        .background(Color.primary.opacity(0.03))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(count) \(noun)\(count == 1 ? "" : "s")")
    }

    private func x(_ t: Double, _ width: CGFloat) -> CGFloat {
        CGFloat((t - window.lowerBound) / (window.upperBound - window.lowerBound)) * width
    }

    // MARK: Prompts

    /// Each prompt as a mark with its first words on a button, up to the next prompt: a click shows only its stretch.
    /// Reasoning and replies as small dots below.
    private func talkTrack(_ list: [TranscriptEntry], width: CGFloat, origin: CGPoint) -> some View {
        let focus = state.traceFocus
        let prompts = list.filter { $0.kind == .prompt }
        let spans = AgentTimeline.promptSpans(entries)
        return ZStack(alignment: .topLeading) {
            talkMarks(list, prompts: prompts, focus: focus, width: width, origin: origin, spans: spans)
            ForEach(Array(prompts.enumerated()), id: \.element.id) { i, p in
                let x0 = x(p.ts, width)
                let room = (i + 1 < prompts.count ? x(prompts[i + 1].ts, width) : width) - x0 - 10
                if room > 40, let span = spans.first(where: { $0.id == p.id }) {
                    PromptPill(text: AgentGraph.flat(p.text), shown: state.promptSpan?.id == p.id, room: room) {
                        withAnimation(.snappy(duration: 0.25)) { state.promptSpan = span }
                    }
                    .offset(x: x0 + 5, y: 3)
                }
            }
        }
    }

    private func talkMarks(_ list: [TranscriptEntry], prompts: [TranscriptEntry], focus: String?, width: CGFloat,
                           origin: CGPoint, spans: [AgentTimeline.PromptSpan]) -> some View {
        Canvas { ctx, size in
            for p in prompts {
                let x0 = x(p.ts, width)
                ctx.fill(Path(roundedRect: CGRect(x: x0 - 1.5, y: 4, width: 3, height: size.height - 8), cornerRadius: 1.5),
                         with: .color(.primary.opacity(0.75)))
                if p.id == focus {
                    ctx.stroke(Path(roundedRect: CGRect(x: x0 - 5, y: 1, width: 10, height: size.height - 2), cornerRadius: 4),
                               with: .color(.primary), lineWidth: 1.5)
                }
            }
            var drawn: Set<Int> = []
            for e in list where e.kind != .prompt {
                let px = x(e.ts, width)
                guard drawn.insert(Int(px / 3)).inserted else { continue }
                let dot = CGRect(x: px - 2.5, y: size.height * 0.74 - 2.5, width: 5, height: 5)
                if e.kind == .thinking {
                    ctx.stroke(Path(ellipseIn: dot), with: .color(.secondary), lineWidth: 1)
                } else {
                    ctx.fill(Path(ellipseIn: dot), with: .color(.secondary))
                }
            }
        }
        .modifier(NoteHover(list: list, width: width, origin: origin, x: x, now: now, tools: false, hover: hover, state: state,
                            prompts: spans))
    }

    // MARK: Tool calls

    private func toolTrack(_ list: [TranscriptEntry], tracks: [Int], width: CGFloat, origin: CGPoint) -> some View {
        let focus = state.traceFocus
        return Canvas { ctx, size in
            for (i, e) in list.enumerated() {
                let x0 = max(0, x(e.ts, width)), x1 = min(width, x(e.end ?? now, width))
                let y = 5 + CGFloat(tracks[i]) * Self.trackHeight
                let rect = CGRect(x: x0, y: y, width: max(4, x1 - x0), height: Self.trackHeight - 4)
                let path = Path(roundedRect: rect, cornerRadius: 4)
                let tint = AgentTraceTitles.tint(e.tool)
                ctx.fill(path, with: .color(tint.opacity(e.failed ? 0.1 : 0.24)))
                ctx.stroke(path, with: .color(tint.opacity(0.75)), style: StrokeStyle(lineWidth: 1, dash: e.failed ? [3, 2] : []))
                if rect.width > 34 {
                    var inner = ctx
                    inner.clip(to: Path(rect.insetBy(dx: 4, dy: 0)))
                    let words = e.text.isEmpty ? (e.target.isEmpty ? e.tool : e.target) : e.text
                    inner.draw(Text(words).font(.caption.weight(.medium)).foregroundStyle(.primary),
                               at: CGPoint(x: rect.minX + 5, y: rect.midY), anchor: .leading)
                }
                if e.id == focus {
                    ctx.stroke(Path(roundedRect: rect.insetBy(dx: -2, dy: -2), cornerRadius: 5), with: .color(.primary), lineWidth: 1.5)
                }
            }
        }
        .overlay(alignment: .topLeading) {
            ToolBarHover(list: list, tracks: tracks, width: width, x: x, now: now, hover: hover).allowsHitTesting(false)
        }
        .modifier(NoteHover(list: list, width: width, origin: origin, x: x, now: now, tools: true, hover: hover, state: state,
                            tracks: tracks))
    }
}

/// The tool call under the pointer, lit as the prompt pills are: a brighter bar, an edge, and the trace's sign at its
/// end, so a bar reads as something that opens the trace and not as a drawing.
private struct ToolBarHover: View {
    let list: [TranscriptEntry]
    let tracks: [Int]
    let width: CGFloat
    let x: (Double, CGFloat) -> CGFloat
    let now: Double
    @ObservedObject var hover: TimelineHover

    var body: some View {
        if let e = hover.note, e.kind == .tool, let i = list.firstIndex(where: { $0.id == e.id }) {
            let x0 = max(0, x(e.ts, width)), x1 = min(width, x(e.end ?? now, width))
            let y = 5 + CGFloat(tracks.indices.contains(i) ? tracks[i] : 0) * TimelineConversation.trackHeight
            let rect = CGRect(x: x0, y: y, width: max(4, x1 - x0), height: TimelineConversation.trackHeight - 4)
            let tint = AgentTraceTitles.tint(e.tool)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(tint.opacity(0.18))
                    .strokeBorder(Color.primary.opacity(0.7), lineWidth: 1.5)
                    .frame(width: rect.width + 4, height: rect.height + 4)
                    .offset(x: rect.minX - 2, y: rect.minY - 2)
                Image(systemName: "text.book.closed.fill").font(DS.Face.mark).foregroundStyle(.primary)
                    .padding(3)
                    .background(Circle().fill(.regularMaterial))
                    .offset(x: min(rect.maxX + 4, width - 16), y: rect.midY - 8)
            }
            .transition(.opacity)
        }
    }
}

/// A prompt's first words over the timeline, as a button: a click narrows the lanes to its stretch. A quiet pill at
/// rest, lit with a zoom sign under the pointer, so it reads as something to click and not as a label.
private struct PromptPill: View {
    let text: String
    /// The lanes show this prompt now.
    let shown: Bool
    let room: CGFloat
    let action: () -> Void
    @StateObject private var hover = ExpandState()

    var body: some View {
        // As wide as its words, never past the next prompt: the spacer passes clicks through to the marks below.
        HStack(spacing: 0) {
            pill
            Spacer(minLength: 0)
        }
        .frame(width: room, alignment: .leading)
    }

    private var pill: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(text).font(.subheadline.weight(shown ? .semibold : .regular)).lineLimit(1).truncationMode(.tail)
                if hover.open || shown {
                    Image(systemName: shown ? "scope" : "plus.magnifyingglass").font(DS.Face.mark)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(Capsule().fill(shown ? DS.selectionFill : Color.primary.opacity(hover.open ? 0.14 : 0.06)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(shown ? 0.5 : hover.open ? 0.3 : 0.12), lineWidth: 0.5))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { hover.open = $0 }
        .animation(.snappy(duration: 0.15), value: hover.open)
        .help(shown ? "The lanes show this prompt" : "Show only this prompt: from it to the next one")
        .accessibilityLabel("Prompt: \(text)")
        .accessibilityHint("Shows only this prompt's time")
        .accessibilityAddTraits(shown ? [.isButton, .isSelected] : .isButton)
    }
}

/// Pointing at and clicking the conversation's marks: the cursor's card reads them, a click opens them in the trace.
private struct NoteHover: ViewModifier {
    let list: [TranscriptEntry]
    let width: CGFloat
    /// Where the track sits in the lanes' space: the cursor is drawn there.
    let origin: CGPoint
    let x: (Double, CGFloat) -> CGFloat
    let now: Double
    let tools: Bool
    let hover: TimelineHover
    let state: AgentsState
    var tracks: [Int] = []
    /// The talk row's prompts: a click on one's mark or words narrows the lanes to it.
    var prompts: [AgentTimeline.PromptSpan] = []
    /// Over something a click opens: the pointer says so.
    @StateObject private var clickable = ExpandState()

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let p):
                    hover.laneID = tools ? "conv|tools" : "conv|talk"
                    hover.lane = ""
                    if hover.event != nil { hover.event = nil }
                    let e = nearest(p)
                    if hover.note?.id != e?.id { hover.note = e }
                    let opens = e != nil || prompt(at: p) != nil
                    if clickable.open != opens { clickable.open = opens }
                    hover.point = CGPoint(x: p.x + origin.x, y: p.y + origin.y)
                case .ended:
                    guard hover.laneID.hasPrefix("conv|") else { return }
                    hover.point = nil
                    hover.note = nil
                    clickable.open = false
                }
            }
            .pointerStyle(clickable.open ? .link : nil)
            .onTapGesture(coordinateSpace: .local) { p in
                if let span = prompt(at: p) {
                    withAnimation(.snappy(duration: 0.25)) { state.promptSpan = span }
                    return
                }
                guard let e = nearest(p) else { return }
                state.show(entry: e.id)
            }
            .help(tools ? "Click to read it in the trace" : "Click a prompt to see only its time, a dot to read it in the trace")
    }

    /// The prompt whose mark or words are under a click on the upper half of the talk row: its words run to the next.
    private func prompt(at p: CGPoint) -> AgentTimeline.PromptSpan? {
        guard !tools, p.y < AgentTimelineView.rowHeight * 0.55 else { return nil }
        let shown = list.filter { $0.kind == .prompt && x($0.ts, width) - 6 <= p.x }
        guard let hit = shown.max(by: { $0.ts < $1.ts }) else { return nil }
        return prompts.first { $0.id == hit.id }
    }

    /// The bar under the pointer (on its track), else the nearest mark within a few points.
    private func nearest(_ p: CGPoint) -> TranscriptEntry? {
        if tools {
            let track = Int((p.y - 5) / TimelineConversation.trackHeight)
            return list.indices.last { i in
                (tracks.indices.contains(i) ? tracks[i] : 0) == track
                    && x(list[i].ts, width) - 2 <= p.x && p.x <= max(x(list[i].end ?? now, width), x(list[i].ts, width) + 4)
            }.map { list[$0] }
        }
        return list.map { (abs(x($0.ts, width) - p.x), $0) }.filter { $0.0 <= 6 }.min { $0.0 < $1.0 }?.1
    }
}
