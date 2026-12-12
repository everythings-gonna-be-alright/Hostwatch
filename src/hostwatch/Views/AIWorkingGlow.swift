import AppKit
import QuartzCore
import SwiftUI

/// A comet running round the edge of a card or capsule while an AI looks at something: a white-hot head with a soft
/// bloom, and a tail that cools through Apple Intelligence's pink, purple and blue as it thins and fades. It runs at
/// one speed all the way round (a turning gradient raced along the short sides and crawled along the long ones), and
/// Core Animation moves it in the window server, so the app draws nothing per frame. With Reduce Motion it rests at
/// the top left. Never takes clicks.
struct AIWorkingGlow: NSViewRepresentable {
    /// The shape's corner radius. `.infinity` for a capsule.
    var cornerRadius: CGFloat
    /// One lap from this moment, then gone: a highlight shows where to look once and stays still (`SpotlightGlow`).
    /// A row scrolled away and back resumes the same lap, or shows none once it is over. Nil: round and round.
    var once: Date? = nil

    func makeNSView(context: Context) -> CometView { CometView(cornerRadius: cornerRadius, once: once) }
    func updateNSView(_ view: CometView, context: Context) {}

    /// One stroke of the comet: its colour, how much of the way round it reaches behind the head, how wide and how
    /// strong. Longest first, so the shorter, brighter ones lie on top: the tail tapers and warms towards the head.
    struct Stroke {
        let color: NSColor
        let length: CGFloat
        let width: CGFloat
        let alpha: Float
    }

    static func srgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    static let blue = srgb(0.36, 0.58, 1.00), violet = srgb(0.55, 0.42, 1.00), purple = srgb(0.70, 0.38, 1.00)
    static let pink = srgb(1.00, 0.42, 0.66), peach = srgb(1.00, 0.72, 0.62)

    /// The tail's colours from its end to the head, as stops along it (0 the faint end, 1 the head).
    static func stops(head: NSColor) -> [(CGFloat, NSColor)] {
        [(0, blue), (0.38, violet), (0.58, purple), (0.78, pink), (0.92, peach), (1, head)]
    }

    /// The tail in many fine steps, so no band shows: each a little shorter, wider, warmer and stronger than the one
    /// under it. Width and strength rise faster near the head (the powers), the way a comet's light gathers.
    static func tail(head: NSColor) -> [Stroke] {
        graded(steps: 28, reach: 0.30, head: head, width: (0.7, 2.8), widthPower: 1.8, alpha: (0.10, 1), alphaPower: 1.2)
            + [Stroke(color: head, length: 0.003, width: 3.4, alpha: 1)]          // the white-hot point
    }

    /// The glow round the head and the warm end of the tail, blurred.
    static func bloom(head: NSColor) -> [Stroke] {
        graded(steps: 12, reach: 0.18, head: head, width: (4, 18), widthPower: 2.2, alpha: (0.06, 0.95), alphaPower: 1.8)
    }

    static func graded(steps: Int, reach: CGFloat, head: NSColor, width: (CGFloat, CGFloat), widthPower: CGFloat,
                       alpha: (Float, Float), alphaPower: Float) -> [Stroke] {
        let stops = stops(head: head)
        return (0..<steps).map { i in
            let t = CGFloat(i) / CGFloat(steps - 1)
            return Stroke(color: color(at: t, stops),
                          length: reach * max(0.012, 1 - t),
                          width: width.0 + (width.1 - width.0) * pow(t, widthPower),
                          alpha: alpha.0 + (alpha.1 - alpha.0) * pow(Float(t), alphaPower))
        }
    }

    /// The colour at `t` along the stops, mixed in sRGB.
    static func color(at t: CGFloat, _ stops: [(CGFloat, NSColor)]) -> NSColor {
        guard let upper = stops.firstIndex(where: { $0.0 >= t }), upper > 0 else { return stops.first?.1 ?? .white }
        let (t0, c0) = stops[upper - 1], (t1, c1) = stops[upper]
        return c0.usingColorSpace(.sRGB)?.blended(withFraction: (t - t0) / max(0.0001, t1 - t0), of: c1.usingColorSpace(.sRGB) ?? c1) ?? c1
    }

    /// One lap, in seconds: unhurried, but quick enough that a check of a few seconds sees it go round.
    static let lap: CFTimeInterval = 2.6

    final class CometView: NSView {
        private let cornerRadius: CGFloat
        private let once: Date?
        private let comet = CALayer()
        private let bloom = CALayer()
        private var strokes: [(CAShapeLayer, Stroke)] = []
        private var laidOut: CGSize = .zero
        /// Room outside the shape for the bloom's blur, which is cut off at its layer's edge.
        private let room: CGFloat = 26

        init(cornerRadius: CGFloat, once: Date?) {
            self.cornerRadius = cornerRadius
            self.once = once
            super.init(frame: .zero)
            wantsLayer = true
            layerUsesCoreImageFilters = true
            layer?.masksToBounds = false
            if let blur = CIFilter(name: "CIGaussianBlur", parameters: [kCIInputRadiusKey: 7]) { bloom.filters = [blur] }
            comet.addSublayer(bloom)
            layer?.addSublayer(comet)
            build()
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            build()
            laidOut = .zero
            needsLayout = true
        }

        /// White-hot on dark glass, where white glows. On light glass white vanishes, so the head is the pink.
        private var head: NSColor {
            effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white : AIWorkingGlow.srgb(1.0, 0.30, 0.55)
        }

        private func build() {
            strokes.forEach { $0.0.removeFromSuperlayer() }
            strokes = []
            for (stroke, parent) in AIWorkingGlow.bloom(head: head).map({ ($0, bloom) }) + AIWorkingGlow.tail(head: head).map({ ($0, comet) }) {
                let shape = CAShapeLayer()
                shape.fillColor = nil
                shape.strokeColor = stroke.color.cgColor
                shape.lineWidth = stroke.width
                shape.lineCap = .round
                shape.opacity = stroke.alpha
                parent.addSublayer(shape)
                strokes.append((shape, stroke))
            }
        }

        override func layout() {
            super.layout()
            guard bounds.width > 0, bounds.height > 0, bounds.size != laidOut else { return }
            laidOut = bounds.size
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            comet.frame = bounds
            bloom.frame = bounds.insetBy(dx: -room, dy: -room)
            let edge = bounds.insetBy(dx: 1.2, dy: 1.2)
            let radius = max(0, min(cornerRadius, edge.height / 2, edge.width / 2) - 1.2)
            let path = Self.clockwise(edge, radius: radius)
            let around = Self.perimeter(edge, radius: radius)
            let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let elapsed = once.map { Date().timeIntervalSince($0) } ?? 0
            let over = once != nil && (elapsed >= AIWorkingGlow.lap || still)
            comet.isHidden = over
            for (shape, stroke) in strokes {
                let inBloom = shape.superlayer === bloom
                shape.frame = inBloom ? CGRect(x: room, y: room, width: bounds.width, height: bounds.height) : bounds
                shape.path = path
                // One dash as long as this stroke, ending at the head: the dash pattern repeats round the path, so
                // moving its phase by a whole lap brings it back seamlessly. Every stroke ends at the same head.
                let length = max(1, stroke.length * around)
                shape.lineDashPattern = [NSNumber(value: Double(length)), NSNumber(value: Double(around - length))]
                shape.lineDashPhase = length
                shape.removeAnimation(forKey: "run")
                guard !still, !over else { continue }
                let run = CABasicAnimation(keyPath: "lineDashPhase")
                run.fromValue = length
                run.toValue = length - around
                run.duration = AIWorkingGlow.lap
                run.repeatCount = once == nil ? .infinity : 1
                run.timeOffset = once == nil ? 0 : elapsed
                run.isRemovedOnCompletion = false
                shape.add(run, forKey: "run")
            }
            CATransaction.commit()
            if once != nil, !over {
                // The lap's end: the comet fades where it stopped, as it set off.
                let left = AIWorkingGlow.lap - elapsed
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 1
                fade.toValue = 0
                fade.beginTime = CACurrentMediaTime() + max(0, left - 0.35)
                fade.duration = 0.35
                fade.fillMode = .forwards
                fade.isRemovedOnCompletion = false
                comet.add(fade, forKey: "fade")
            }
            if !over, elapsed < 0.4, comet.animation(forKey: "appear") == nil {
                let appear = CABasicAnimation(keyPath: "opacity")
                appear.fromValue = 0
                appear.toValue = 1
                appear.duration = 0.4
                appear.timingFunction = CAMediaTimingFunction(name: .easeOut)
                comet.add(appear, forKey: "appear")
            }
        }

        /// The outline clockwise on screen from the top left corner (layers here count y upwards), so the comet sets
        /// off along the top edge, the way the eye reads.
        static func clockwise(_ r: CGRect, radius: CGFloat) -> CGPath {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: r.minX + radius, y: r.maxY))
            p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: radius)
            p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: radius)
            p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: radius)
            p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: radius)
            p.closeSubpath()
            return p
        }

        nonisolated static func perimeter(_ r: CGRect, radius: CGFloat) -> CGFloat {
            2 * (r.width + r.height) - 8 * radius + 2 * .pi * radius
        }
    }
}
