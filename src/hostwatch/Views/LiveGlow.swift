import SwiftUI

// What is happening now, lit: a light running round the element's edge, a soft halo and a faint tint, in the colour
// of running work. One look for every tab (the trace's running call and live step, a working session, the timeline's
// running lane, the graph's active command). With Reduce Motion, the edge stays lit and nothing moves.

struct LiveGlow<S: InsettableShape>: ViewModifier {
    let active: Bool
    let shape: S
    var color: Color = EventKind.exec.color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if active {
            content
                .background(shape.fill(color.opacity(0.07)))
                .overlay { edge.allowsHitTesting(false) }
                .shadow(color: color.opacity(0.28), radius: 6)
        } else {
            content
        }
    }

    @ViewBuilder private var edge: some View {
        if reduceMotion {
            shape.strokeBorder(color.opacity(0.6), lineWidth: 1.5)
        } else {
            Color.clear.keyframeAnimator(initialValue: 0.0, repeating: true) { _, angle in
                shape.strokeBorder(
                    AngularGradient(colors: [color.opacity(0.15), color, color.opacity(0.9), color.opacity(0.15), color.opacity(0.15)],
                                    center: .center, angle: .degrees(angle)),
                    lineWidth: 1.5)
            } keyframes: { _ in
                LinearKeyframe(360.0, duration: 2.4)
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
}

/// What moved in the last seconds: a dot that breathes, in the kind's colour.
struct PulseDot: View {
    let color: EventKind

    var body: some View {
        Image(systemName: "circle.fill")
            .font(.system(size: 7))
            .foregroundStyle(color.color)
            .symbolEffect(.pulse, options: .repeating)
            .help("Active in the last seconds")
            .accessibilityLabel("Active now")
    }
}
