import AppKit
import QuartzCore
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
                .movingLight(in: shape, color: color.opacity(0.22))
                .overlay(shape.strokeBorder(color.opacity(0.35), lineWidth: 1).allowsHitTesting(false))
        } else {
            content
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

    /// A band of light crossing the shape every 2.2 s, then resting: work in progress. Still off screen and with
    /// Reduce Motion.
    func movingLight<S: Shape>(in shape: S, color: Color) -> some View {
        modifier(MovingLightIn(shape: shape, color: color))
    }
}

private struct MovingLightIn<S: Shape>: ViewModifier {
    let shape: S
    let color: Color
    @Environment(\.tabOnScreen) private var onScreen
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        content.background {
            MovingLight(color: NSColor(color), moving: onScreen && !still, outline: { shape.path(in: $0).cgPath })
                .allowsHitTesting(false)
        }
    }
}

/// The band itself, moved by Core Animation in the window server: the app draws nothing per frame. A SwiftUI keyframe
/// animation redrew the whole window every frame, its hidden tabs too: a full core while an agent worked.
struct MovingLight: NSViewRepresentable {
    let color: NSColor
    let moving: Bool
    let outline: (CGRect) -> CGPath
    static let period: CFTimeInterval = 2.2

    func makeNSView(context: Context) -> BandView { BandView() }
    func updateNSView(_ view: BandView, context: Context) { view.set(color: color, moving: moving, outline: outline) }

    final class BandView: NSView {
        private let band = CAGradientLayer()
        private let clip = CAShapeLayer()
        private var color = NSColor.clear, moving = false
        private var outline: ((CGRect) -> CGPath)?
        private var laidOut = CGSize.zero

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            band.startPoint = CGPoint(x: 0, y: 0.5)
            band.endPoint = CGPoint(x: 1, y: 0.5)
            layer?.addSublayer(band)
            layer?.mask = clip
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func set(color: NSColor, moving: Bool, outline: @escaping (CGRect) -> CGPath) {
            self.outline = outline
            guard color != self.color || moving != self.moving else { return }
            self.color = color
            self.moving = moving
            laidOut = .zero
            needsLayout = true
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            laidOut = .zero
            needsLayout = true
        }

        override func layout() {
            super.layout()
            guard bounds.width > 0, bounds.height > 0, bounds.size != laidOut else { return }
            laidOut = bounds.size
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            clip.frame = bounds
            clip.path = outline?(bounds)
            let width = max(24, bounds.width * 0.45)
            band.frame = CGRect(x: -width, y: 0, width: width, height: bounds.height)
            var lit = color.cgColor
            effectiveAppearance.performAsCurrentDrawingAppearance { lit = self.color.cgColor }
            band.colors = [lit.copy(alpha: 0) ?? lit, lit, lit.copy(alpha: 0) ?? lit]
            band.removeAnimation(forKey: "pass")
            band.isHidden = !moving
            if moving {
                // Crosses in the first two thirds of the period, rests out of sight for the last third: a pass, not a strobe.
                let pass = CAKeyframeAnimation(keyPath: "position.x")
                pass.values = [-width / 2, bounds.width + width / 2, bounds.width + width / 2]
                pass.keyTimes = [0, 0.66, 1]
                pass.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .linear)]
                pass.duration = MovingLight.period
                pass.repeatCount = .infinity
                pass.isRemovedOnCompletion = false
                band.add(pass, forKey: "pass")
            }
            CATransaction.commit()
        }
    }
}

/// What moved in the last seconds: a dot that breathes, in the kind's colour.
struct PulseDot: View {
    let color: EventKind
    @Environment(\.tabOnScreen) private var onScreen

    var body: some View {
        Image(systemName: "circle.fill")
            .font(.system(size: 7))
            .foregroundStyle(color.color)
            .symbolEffect(.breathe, options: .repeating, isActive: onScreen)
            .help("Active in the last seconds")
            .accessibilityLabel("Active now")
    }
}

extension View {
    /// The size of a session's state chip (Working, Idle, Paused, Waiting for you): the same in every state, large
    /// enough to read beside the session's title.
    func stateChip() -> some View {
        font(.subheadline.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 4)
    }
}

/// "Working" as a chip: a breathing dot and the word, light passing over it, a tint in the colour of running work.
/// The one look for an agent at work, in the session list, its header and the live trace.
struct WorkingChip: View {
    var title = "Working"

    var body: some View {
        HStack(spacing: 6) {
            PulseDot(color: .exec)
            Text(title)
        }
        .stateChip()
        .movingLight(in: Capsule(), color: EventKind.exec.color.opacity(0.3))
        .background(Capsule().fill(EventKind.exec.color.opacity(0.16)))
        .overlay(Capsule().strokeBorder(EventKind.exec.color.opacity(0.3), lineWidth: 0.5))
        .fixedSize()
    }
}
