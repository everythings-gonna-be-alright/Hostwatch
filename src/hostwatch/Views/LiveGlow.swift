import SwiftUI

// What is happening now, as macOS shows work in progress: a faint tint in the colour of running work, a still edge,
// and a soft band of light passing across now and then. One look for every tab (the trace's running call and live
// step, a working session, the timeline's running lane, the graph's active command). It replaced a light spinning
// round the edge with a halo, which pulled the eye from everything else on screen. Reduce Motion: tint and edge only.

struct LiveGlow<S: InsettableShape>: ViewModifier {
    let active: Bool
    let shape: S
    var color: Color = EventKind.exec.color

    func body(content: Content) -> some View {
        if active {
            content
                .background(shape.fill(color.opacity(0.10)))
                .background { Shimmer.band(color: color.opacity(0.22)).clipShape(shape).allowsHitTesting(false) }
                .overlay(shape.strokeBorder(color.opacity(0.35), lineWidth: 1).allowsHitTesting(false))
        } else {
            content
        }
    }
}

/// A band of light that crosses its view every couple of seconds, then rests. On text it lights the letters (as
/// Apple Intelligence's "Writing…"), on a surface the fill. Still with Reduce Motion.
struct Shimmer: ViewModifier {
    var color = Color.white.opacity(0.85)
    var period = 2.2

    func body(content: Content) -> some View {
        content.overlay { Self.band(color: color, period: period).mask(content).allowsHitTesting(false) }
    }

    /// The moving band alone, for a surface to clip.
    static func band(color: Color, period: Double = 2.2) -> some View { ShimmerBand(color: color, period: period) }
}

private struct ShimmerBand: View {
    let color: Color
    let period: Double
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        if still {
            Color.clear
        } else {
            GeometryReader { geo in
                let width = geo.size.width, color = color
                // Crosses in the first two thirds of the period, rests for the last third: a pass, not a strobe.
                Color.clear.keyframeAnimator(initialValue: -1.0, repeating: true) { _, x in
                    LinearGradient(colors: [color.opacity(0), color, color.opacity(0)], startPoint: .leading, endPoint: .trailing)
                        .frame(width: max(24, width * 0.45))
                        .offset(x: x * width)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } keyframes: { _ in
                    CubicKeyframe(1.0, duration: period * 0.66)
                    LinearKeyframe(1.0, duration: period * 0.34)
                }
            }
        }
    }
}

extension View {
    /// Lights the view while `active`: something working now.
    func liveGlow<S: InsettableShape>(_ active: Bool, in shape: S, color: Color = EventKind.exec.color) -> some View {
        modifier(LiveGlow(active: active, shape: shape, color: color))
    }

    /// The same, in a rounded rectangle of `radius`.
    func liveGlow(_ active: Bool, radius: CGFloat = DS.Radius.chip) -> some View {
        modifier(LiveGlow(active: active, shape: RoundedRectangle(cornerRadius: radius, style: .continuous)))
    }

    /// A band of light crossing the view's own shape (its letters, for text): work in progress.
    func shimmer(_ on: Bool = true, color: Color = Color.white.opacity(0.85)) -> some View {
        modifier(ShimmerIf(on: on, color: color))
    }
}

private struct ShimmerIf: ViewModifier {
    let on: Bool
    let color: Color
    func body(content: Content) -> some View {
        if on { content.modifier(Shimmer(color: color)) } else { content }
    }
}

/// What moved in the last seconds: a dot that breathes, in the kind's colour.
struct PulseDot: View {
    let color: EventKind

    var body: some View {
        Image(systemName: "circle.fill")
            .font(.system(size: 7))
            .foregroundStyle(color.color)
            .symbolEffect(.breathe, options: .repeating)
            .help("Active in the last seconds")
            .accessibilityLabel("Active now")
    }
}

/// "Working" as a chip: a breathing dot, the word with light passing over it, a tint in the colour of running work.
/// The one look for an agent at work, in the session list, its header and the live trace.
struct WorkingChip: View {
    var title = "Working"

    var body: some View {
        HStack(spacing: 5) {
            PulseDot(color: .exec)
            Text(title).shimmer()
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 8).padding(.vertical, 2)
        .background(Capsule().fill(EventKind.exec.color.opacity(0.16)))
        .overlay(Capsule().strokeBorder(EventKind.exec.color.opacity(0.3), lineWidth: 0.5))
        .fixedSize()
    }
}
