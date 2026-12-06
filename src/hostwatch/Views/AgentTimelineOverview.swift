import SwiftUI

// The timeline's frame: the overview of the whole session (drag it to move the window), the ruler, and the cursor
// that follows the pointer across every lane with the call under it.

/// What the pointer is over: kept out of `AgentsState`, so moving the mouse redraws the cursor and not the lanes.
@MainActor
final class TimelineHover: ObservableObject {
    /// Where the pointer is, in the lanes' space (`AgentTimelineView.space`).
    @Published var point: CGPoint?
    @Published var event: ActivityEvent?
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
                if let e = hover.event {
                    // Beside the pointer, turned to the side with room: near the right or bottom edge it flips.
                    let left = p.x > geo.size.width - 420, up = p.y > geo.size.height - 150
                    card(e)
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
