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
            for t in ticks {
                let x = CGFloat((t - window.lowerBound) / span) * size.width
                ctx.fill(Path(CGRect(x: x, y: size.height - 5, width: 0.5, height: 5)), with: .color(.secondary.opacity(0.6)))
                guard x > 24, x < size.width - (live ? 44 : 24) else { continue }
                ctx.draw(Text(TimelineRuler.label(t, seconds: seconds)).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary),
                         at: CGPoint(x: x, y: size.height / 2 - 2))
            }
            if live {
                ctx.draw(Text("now").font(.system(size: 10, weight: .semibold)).foregroundStyle(.primary),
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
                    .font(.system(size: 10, weight: .semibold)).monospacedDigit()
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
                Text(n.target).font(.system(size: 11, design: .monospaced)).lineLimit(3).truncationMode(.middle)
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
            Text(SessionDetail.object(e)).font(.system(size: 11, design: .monospaced))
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
/// its tool calls as bars from call to result. Click one to read it in the trace.
struct TimelineConversation: View {
    let entries: [TranscriptEntry]
    let window: ClosedRange<Double>
    let now: Double
    let hover: TimelineHover
    @ObservedObject var state: AgentsState

    var body: some View {
        VStack(spacing: 0) {
            row("Prompts and reasoning", symbol: "person.fill", kinds: [.prompt, .thinking, .said])
            row("Tool calls", symbol: "wrench.and.screwdriver.fill", kinds: [.tool])
        }
    }

    private func row(_ title: String, symbol: String, kinds: Set<TranscriptEntry.Kind>) -> some View {
        let list = entries.filter { kinds.contains($0.kind) && ($0.end ?? now) >= window.lowerBound && $0.ts <= window.upperBound }
        return HStack(spacing: 0) {
            HStack(spacing: 6) {
                SymbolTile(symbol: symbol, color: .secondary, size: 16)
                Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Spacer(minLength: 4)
                Text(list.count.formatted()).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.leading, DS.Space.m + 18).padding(.trailing, DS.Space.s)
            .frame(width: AgentTimelineView.labelWidth, alignment: .leading)
            GeometryReader { geo in
                track(list, width: geo.size.width, tools: kinds.contains(.tool))
            }
            .padding(.trailing, AgentTimelineView.trailing)
        }
        .frame(height: AgentTimelineView.rowHeight)
        .background(Color.primary.opacity(0.03))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(list.count)")
    }

    private func x(_ t: Double, _ width: CGFloat) -> CGFloat {
        CGFloat((t - window.lowerBound) / (window.upperBound - window.lowerBound)) * width
    }

    private func track(_ list: [TranscriptEntry], width: CGFloat, tools: Bool) -> some View {
        let focus = state.traceFocus
        return Canvas { ctx, size in
            let mid = size.height / 2
            for e in list {
                let x0 = x(e.ts, width)
                switch e.kind {
                case .prompt:
                    ctx.fill(Path(roundedRect: CGRect(x: x0 - 1.5, y: 3, width: 3, height: size.height - 6), cornerRadius: 1.5),
                             with: .color(.primary.opacity(0.75)))
                case .thinking:
                    ctx.stroke(Path(ellipseIn: CGRect(x: x0 - 3, y: mid - 3, width: 6, height: 6)), with: .color(.secondary), lineWidth: 1)
                case .said:
                    ctx.fill(Path(ellipseIn: CGRect(x: x0 - 3, y: mid - 3, width: 6, height: 6)), with: .color(.secondary))
                case .tool:
                    let x1 = min(width, x(e.end ?? now, width))
                    let rect = CGRect(x: max(0, x0), y: mid - 7, width: max(4, x1 - max(0, x0)), height: 14)
                    let path = Path(roundedRect: rect, cornerRadius: 4)
                    let tint = AgentTraceTitles.tint(e.tool)
                    ctx.fill(path, with: .color(tint.opacity(e.failed ? 0.12 : 0.3)))
                    ctx.stroke(path, with: .color(tint.opacity(0.7)),
                               style: StrokeStyle(lineWidth: 1, dash: e.failed ? [3, 2] : []))
                    if rect.width > 46 {
                        let label = Text(e.target.isEmpty ? e.tool : e.target).font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.primary)
                        var inner = ctx
                        inner.clip(to: Path(rect.insetBy(dx: 4, dy: 0)))
                        inner.draw(label, at: CGPoint(x: rect.minX + 5, y: mid), anchor: .leading)
                    }
                }
                if e.id == focus {
                    ctx.stroke(Path(roundedRect: CGRect(x: x0 - 6, y: 1, width: max(12, x(e.end ?? e.ts, width) - x0 + 12), height: size.height - 2),
                                    cornerRadius: 5), with: .color(.primary), lineWidth: 1.5)
                }
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover(coordinateSpace: .named(AgentTimelineView.space)) { phase in
            switch phase {
            case .active(let p):
                let e = nearest(list, p.x - AgentTimelineView.labelWidth, width: width, tools: tools)
                hover.laneID = tools ? "conv|tools" : "conv|talk"
                hover.lane = ""
                if hover.event != nil { hover.event = nil }
                if hover.note?.id != e?.id { hover.note = e }
                hover.point = p
            case .ended:
                guard hover.laneID.hasPrefix("conv|") else { return }
                hover.point = nil
                hover.note = nil
            }
        }
        .onTapGesture(coordinateSpace: .local) { p in
            guard let e = nearest(list, p.x, width: width, tools: tools) else { return }
            // A prompt opens its turn, a reply or call its step.
            state.traceFocus = e.id
            state.view = .trace
        }
        .help("Click to read it in the trace")
    }

    private func nearest(_ list: [TranscriptEntry], _ px: CGFloat, width: CGFloat, tools: Bool) -> TranscriptEntry? {
        if tools, let inside = list.last(where: { x($0.ts, width) - 2 <= px && px <= max(x($0.end ?? now, width), x($0.ts, width) + 4) }) {
            return inside
        }
        return list.map { (abs(x($0.ts, width) - px), $0) }.filter { $0.0 <= 6 }.min { $0.0 < $1.0 }?.1
    }
}
