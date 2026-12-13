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
    /// The main way to the AI (Chat) glows at rest. The others glow only under the pointer, or Chat stopped standing out.
    var main = false
    /// Exactly this high (a circle with `iconOnly`), its icon as large as a toolbar's.
    var side: CGFloat?
    let action: () -> Void
    @StateObject private var hover = AIGlowHover()
    @Environment(\.isEnabled) private var enabled

    @Environment(\.controlSize) private var size

    /// Send's role: an icon alone that stays lit, at the size of the field beside it.
    private var sends: Bool { iconOnly && lit && side == nil }

    @ViewBuilder var body: some View {
        if sends {
            button.buttonStyle(SendStyle(side: size == .small || size == .mini ? 24 : 28, hovered: hover.on && enabled))
                .onHover { inside in withAnimation(.easeOut(duration: 0.18)) { hover.on = inside } }
        } else {
            button.buttonStyle(AIGlowButtonStyle(hovered: hover.on && enabled, lit: lit, on: on, main: main, iconOnly: iconOnly, side: side))
                .onHover { inside in withAnimation(.easeOut(duration: 0.25)) { hover.on = inside } }
        }
    }

    private var button: some View {
        Button(action: action) {
            Label {
                if !iconOnly { Text(title).lineLimit(1).fixedSize() }          // "Ask Again" wrapped to two lines in a full bar
            } icon: {
                Image(systemName: systemImage)
                    .fontWeight(sends ? .semibold : nil)
                    .foregroundStyle(sends ? (enabled ? AnyShapeStyle(Color.white) : AnyShapeStyle(.tertiary))
                                     : enabled ? AnyShapeStyle(AIGlow.iconGradient) : AnyShapeStyle(.secondary))
            }
        }
        .labelStyle(AIGlowLabel(iconOnly: iconOnly))
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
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
    var main = false
    var iconOnly = false
    var side: CGFloat?
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlSize) private var size
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let pressed = enabled && configuration.isPressed
        let light = scheme == .light
        let round = side ?? (size == .small || size == .mini ? 24 : 30)
        let strength: Double = !enabled ? 0 : pressed ? (light ? 0.42 : 0.7) : on ? (light ? 0.16 : 0.24) : hovered || lit ? 0.34 : main ? 0.12 : 0
        configuration.label
            .font(size == .small || size == .mini ? .callout : .body)
            .imageScale(side == nil ? .medium : .large)
            .padding(.horizontal, iconOnly ? 0 : side != nil ? 13 : CapsuleActionStyle.padding(small: size == .small || size == .mini))
            // An icon alone sits in a true circle: padding round a tall arrow made an oval.
            .frame(width: iconOnly ? round : nil, height: iconOnly ? round : side ?? CapsuleActionStyle.height(small: size == .small || size == .mini))
            .background {
                AIGlow(strength: strength, moving: hovered || pressed).clipShape(Capsule())
            }
            .glassEffect(.regular.interactive(), in: Capsule())
            // Pushed in: darker, with an edge, and smaller while the mouse is down. On a light window black over the
            // glow turned it a muddy grey: there it is a clear violet tint with a thin violet edge instead. Held (what
            // it opens is open) is quieter: a faint tint and a hairline, as a selected toolbar button. A bright ring
            // and a strong glow shouted beside the open chat.
            .overlay {
                if pressed {
                    if light {
                        Capsule().fill(AIGlow.held.opacity(0.16)).allowsHitTesting(false)
                        Capsule().strokeBorder(AIGlow.held.opacity(0.7), lineWidth: 1).allowsHitTesting(false)
                    } else {
                        Capsule().fill(.black.opacity(0.22)).allowsHitTesting(false)
                        Capsule().strokeBorder(AIGlow.iconGradient, lineWidth: 2).allowsHitTesting(false)
                    }
                } else if on {
                    Capsule().fill(DS.selectionFill.opacity(0.5)).allowsHitTesting(false)
                    Capsule().strokeBorder(light ? AIGlow.held.opacity(0.25) : Color.primary.opacity(0.14), lineWidth: 0.5)
                        .allowsHitTesting(false)
                }
            }
            .scaleEffect(pressed && !still ? 0.94 : 1)
            .opacity(enabled ? 1 : 0.55)
            .animation(.easeOut(duration: pressed ? 0.06 : 0.22), value: pressed)
            .contentShape(Capsule())
    }
}

/// Send: solid in the AI's colours with a white arrow when there is something to send, a faint circle when there
/// isn't. Glass at half strength read as a grey blob beside the field.
private struct SendStyle: ButtonStyle {
    let side: CGFloat
    let hovered: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var still

    func makeBody(configuration: Configuration) -> some View {
        let pressed = enabled && configuration.isPressed
        configuration.label
            .font(side < 28 ? .callout : .body)
            .frame(width: side, height: side)
            .background {
                if enabled {
                    Circle().fill(AIGlow.iconGradient)
                        .brightness(pressed ? -0.12 : hovered ? 0.06 : 0)
                        .shadow(color: AIGlow.colors[0].opacity(hovered ? 0.45 : 0.25), radius: hovered ? 6 : 3)
                } else {
                    Circle().fill(Color.primary.opacity(0.07))
                }
            }
            .scaleEffect(pressed && !still ? 0.92 : 1)
            .animation(.easeOut(duration: pressed ? 0.06 : 0.18), value: pressed)
            .animation(.easeOut(duration: 0.18), value: enabled)
            .contentShape(Circle())
    }
}

/// The light inside: a soft turning blend of violet, indigo and magenta.
struct AIGlow: View {
    let strength: Double
    let moving: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let colors: [Color] = [Color(red: 0.55, green: 0.36, blue: 1.0), Color(red: 0.36, green: 0.42, blue: 1.0),
                                  Color(red: 0.86, green: 0.38, blue: 0.95), Color(red: 0.55, green: 0.36, blue: 1.0)]
    /// The edge and tint of a held button on a light window: one violet, deep enough to read on white.
    static let held = Color(red: 0.48, green: 0.32, blue: 0.92)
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
