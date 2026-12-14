import SwiftUI

/// Blip as a line drawing, the way the website draws it: thin strokes in the text colour, the eyes and the antenna's
/// tip filled. It blinks now and then, and rings leave its antenna while the assistant works or listens. The motion runs
/// in Core Animation, so the app draws nothing per frame. For the Ask bar, where a coloured Blip pulled the eye.
struct BlipLine: NSViewRepresentable {
    var mood: BlipMood
    var size: CGFloat = 26
    @Environment(\.accessibilityReduceMotion) private var still

    /// Moods with something going on: the antenna sends out rings.
    static func busy(_ mood: BlipMood) -> Bool { [.thinking, .crunching, .watching, .listening].contains(mood) }

    func makeNSView(context: Context) -> LineView { LineView() }
    func updateNSView(_ view: LineView, context: Context) { view.set(busy: Self.busy(mood), moving: !still) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LineView, context: Context) -> CGSize? { CGSize(width: size, height: size) }

    final class LineView: NSView {
        private let lines = CAShapeLayer(), thin = CAShapeLayer(), eyes = CAShapeLayer(), tip = CAShapeLayer()
        private let rings = [CAShapeLayer(), CAShapeLayer()]
        private var busy = false, moving = true
        private var laidOut = CGSize.zero

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            for l in [lines, thin] { l.fillColor = nil; l.lineCap = .round; l.lineJoin = .round }
            for r in rings { r.fillColor = nil; r.opacity = 0 }
            for l in [lines, thin, eyes, tip] + rings { layer?.addSublayer(l) }
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func set(busy: Bool, moving: Bool) {
            guard busy != self.busy || moving != self.moving else { return }
            self.busy = busy
            self.moving = moving
            laidOut = .zero
            needsLayout = true
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            laidOut = .zero
            needsLayout = true
        }

        // The drawing is the website's, on its 300 × 220 grid: this square of it holds Blip and its widest ring.
        private static let origin = CGPoint(x: 62, y: 4), side: CGFloat = 176

        override func layout() {
            super.layout()
            guard bounds.width > 0, bounds.size != laidOut else { return }
            laidOut = bounds.size
            let k = bounds.width / Self.side
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - Self.origin.x) * k, y: bounds.height - (y - Self.origin.y) * k) }
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                let a = p(x, y + h)
                return CGRect(x: a.x, y: a.y, width: w * k, height: h * k)
            }
            func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius * k, cornerHeight: radius * k, transform: nil) }

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            var ink = NSColor.labelColor.cgColor
            effectiveAppearance.performAsCurrentDrawingAppearance { ink = NSColor.labelColor.cgColor }

            let outline = CGMutablePath()
            outline.move(to: p(150, 58)); outline.addLine(to: p(150, 37))                        // antenna
            outline.addPath(rounded(box(88, 58, 124, 96), 30))                                  // head
            outline.addPath(rounded(box(78, 92, 10, 28), 5))                                    // ears
            outline.addPath(rounded(box(212, 92, 10, 28), 5))
            outline.move(to: p(118, 154)); outline.addLine(to: p(118, 164))                     // body
            outline.addArc(center: p(130, 164), radius: 12 * k, startAngle: .pi, endAngle: 1.5 * .pi, clockwise: false)
            outline.addLine(to: p(170, 176))
            outline.addArc(center: p(170, 164), radius: 12 * k, startAngle: 1.5 * .pi, endAngle: 0, clockwise: false)
            outline.addLine(to: p(182, 154))
            lines.path = outline
            lines.lineWidth = 1.25                                                              // points, not scaled: crisp at any size
            lines.strokeColor = ink
            thin.path = rounded(box(104, 78, 92, 52), 14)                                       // visor
            thin.lineWidth = 0.9
            thin.strokeColor = ink

            let eyeBox = box(124, 96, 52, 16)
            eyes.frame = eyeBox
            let eyePath = CGMutablePath()
            eyePath.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 12 * k, height: 16 * k), cornerWidth: 4 * k, cornerHeight: 4 * k, transform: nil))
            eyePath.addPath(CGPath(roundedRect: CGRect(x: 40 * k, y: 0, width: 12 * k, height: 16 * k), cornerWidth: 4 * k, cornerHeight: 4 * k, transform: nil))
            eyes.path = eyePath
            eyes.fillColor = ink

            let top = p(150, 30)
            tip.path = CGPath(ellipseIn: CGRect(x: top.x - 6 * k, y: top.y - 6 * k, width: 12 * k, height: 12 * k), transform: nil)
            tip.fillColor = ink
            for r in rings {
                r.frame = CGRect(x: top.x - 14 * k, y: top.y - 14 * k, width: 28 * k, height: 28 * k)
                r.path = CGPath(ellipseIn: r.bounds, transform: nil)
                r.strokeColor = ink
                r.lineWidth = thin.lineWidth
            }

            eyes.removeAllAnimations()
            for r in rings { r.removeAllAnimations() }
            if moving {
                // A blink every few seconds: shut for a moment, then open, the rest of the time still.
                let blink = CAKeyframeAnimation(keyPath: "transform.scale.y")
                blink.values = [1, 1, 0.1, 1]
                blink.keyTimes = [0, 0.94, 0.97, 1]
                blink.duration = 4.2
                blink.repeatCount = .infinity
                eyes.add(blink, forKey: "blink")
            }
            if moving && busy {
                for (i, r) in rings.enumerated() {
                    let grow = CABasicAnimation(keyPath: "transform.scale")
                    grow.fromValue = 0.4; grow.toValue = 1.6
                    let fade = CABasicAnimation(keyPath: "opacity")
                    fade.fromValue = 0.9; fade.toValue = 0
                    let ring = CAAnimationGroup()
                    ring.animations = [grow, fade]
                    ring.duration = 1.6
                    ring.beginTime = CACurrentMediaTime() + Double(i) * 0.8
                    ring.repeatCount = .infinity
                    ring.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    r.add(ring, forKey: "ring")
                }
            }
            CATransaction.commit()
        }
    }
}

/// The line Blip for the assistant as it is now: listening while you speak, else the latest message's mood.
struct AssistantBlipLine: View {
    @ObservedObject var assistant: Assistant
    @ObservedObject var voice: VoiceInput
    var size: CGFloat = 26

    var body: some View {
        BlipLine(mood: BlipMood.of(assistant.messages.last, working: assistant.working, listening: voice.state == .listening), size: size)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
