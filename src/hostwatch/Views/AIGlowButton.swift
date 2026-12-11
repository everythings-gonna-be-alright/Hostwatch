import SwiftUI

/// The button for asking AI (Classify with AI): a Liquid Glass capsule with a violet light inside. Barely there at
/// rest; on hover it brightens and slowly turns through violet, indigo and magenta; pressed, it sinks in and glows. The
/// glass is the system's interactive glass, so it answers the pointer as other glass controls do. The light turns
/// only while the pointer is on it (nothing runs at rest), and not at all with Reduce Motion.
struct AIGlowButton: View {
    let title: String
    var systemImage = "sparkles"
    /// The icon alone, in a circle. The title is still what VoiceOver says.
    var iconOnly = false
    /// Stays bright, for the one way on.
    var lit = false
    /// Held down: what it opens is open.
    var on = false
    /// Exactly this high (a circle with `iconOnly`), its icon as large as a toolbar's.
    var side: CGFloat?
    let action: () -> Void
    @StateObject private var hover = AIGlowHover()
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Label {
                if !iconOnly { Text(title).lineLimit(1).fixedSize() }          // "Ask Again" wrapped to two lines in a full bar
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(enabled ? AnyShapeStyle(AIGlow.iconGradient) : AnyShapeStyle(.secondary))
            }
        }
        .labelStyle(AIGlowLabel(iconOnly: iconOnly))
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .buttonStyle(AIGlowButtonStyle(hovered: hover.on && enabled, lit: lit, on: on, iconOnly: iconOnly, side: side))
        .onHover { inside in withAnimation(.easeOut(duration: 0.25)) { hover.on = inside } }
    }
}

/// Whether the pointer is on the button (no @State macro with the command line tools).
final class AIGlowHover: ObservableObject { @Published var on = false }

private struct AIGlowLabel: LabelStyle {
    let iconOnly: Bool
    func makeBody(configuration: Configuration) -> some View {
        if iconOnly { configuration.icon } else { HStack(spacing: 6) { configuration.icon; configuration.title } }
    }
}

private struct AIGlowButtonStyle: ButtonStyle {
    let hovered: Bool
    var lit = false
    var on = false
    var iconOnly = false
    var side: CGFloat?
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlSize) private var size
    @Environment(\.accessibilityReduceMotion) private var still

    func makeBody(configuration: Configuration) -> some View {
        let pressed = enabled && configuration.isPressed
        let round = side ?? (size == .small || size == .mini ? 24 : 30)
        let strength: Double = !enabled ? 0 : pressed ? 0.7 : on ? 0.5 : hovered || lit ? 0.34 : 0.12
        configuration.label
            .font(size == .small || size == .mini ? .callout : .body)
            .imageScale(side == nil ? .medium : .large)
            .padding(.horizontal, iconOnly ? 0 : side != nil ? 13 : size == .small || size == .mini ? 11 : 14)
            .padding(.vertical, side != nil || iconOnly ? 0 : size == .small || size == .mini ? 4 : 6)
            // An icon alone sits in a true circle: padding round a tall arrow made an oval.
            .frame(width: iconOnly ? round : nil, height: iconOnly ? round : side)
            .background {
                AIGlow(strength: strength, moving: hovered || pressed).clipShape(Capsule())
            }
            .glassEffect(.regular.interactive(), in: Capsule())
            // Pushed in: darker, with an edge, and smaller while the mouse is down.
            .overlay {
                if pressed || on {
                    Capsule().fill(.black.opacity(pressed ? 0.22 : 0.10)).allowsHitTesting(false)
                    Capsule().strokeBorder(AIGlow.iconGradient, lineWidth: pressed ? 2 : 1.5).allowsHitTesting(false)
                }
            }
            .scaleEffect(pressed && !still ? 0.94 : 1)
            .opacity(enabled ? 1 : 0.55)
            .animation(.easeOut(duration: pressed ? 0.06 : 0.22), value: pressed)
            .contentShape(Capsule())
    }
}

/// The light inside: a soft turning blend of violet, indigo and magenta.
struct AIGlow: View {
    let strength: Double
    let moving: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let colors: [Color] = [Color(red: 0.55, green: 0.36, blue: 1.0), Color(red: 0.36, green: 0.42, blue: 1.0),
                                  Color(red: 0.86, green: 0.38, blue: 0.95), Color(red: 0.55, green: 0.36, blue: 1.0)]
    static let iconGradient = LinearGradient(colors: [Color(red: 0.62, green: 0.42, blue: 1.0), Color(red: 0.92, green: 0.42, blue: 0.9)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing)

    var body: some View {
        TimelineView(.animation(paused: !moving || reduceMotion)) { context in
            let turn = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6) / 6 * 360
            AngularGradient(colors: Self.colors, center: .center, angle: .degrees(turn))
                .scaleEffect(1.6)
                .blur(radius: 8)
                .opacity(strength)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
