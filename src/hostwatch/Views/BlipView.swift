import SwiftUI

/// Blip: a soft little robot with a terminal visor for a face and an antenna light. One Canvas, drawn on a 120-point
/// grid and scaled. Thinking, its eyes read across the visor and the antenna sends out rings. Going through records
/// (crunching), data streams across the visor, its arms type and it hums. Both read at the field's 26 points, where
/// the thought dots of the large ones are too small. Frames run only while thinking or crunching, for a moment after its mood changes (a hop, a start), and in the
/// large ones, which float. A small one otherwise moves on a timer: a blink, a glance. Reduce Motion: still.
struct BlipView: View {
    var mood: BlipMood = .idle
    var size: CGFloat = 28
    /// Moves now and then. Only the ones that stand for the assistant now.
    var lively = false
    @Environment(\.accessibilityReduceMotion) private var still
    @StateObject private var eyes = BlipEyes()

    /// Big enough for a float to show: smaller, it moves less than a pixel and would only cost frames.
    private var floats: Bool { lively && size >= 40 }

    var body: some View {
        let running = !still && (mood.busy || floats || eyes.reacting)
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !running)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { g, canvas in
                g.scaleBy(x: canvas.width / 120, y: canvas.height / 120)
                let motion = still ? Blip.Motion.rest : Blip.motion(mood: mood, t: t, since: t - eyes.changed, floats: floats)
                Blip.draw(in: &g, mood: mood, t: still ? 0 : t, motion: motion, blink: eyes.closed, look: eyes.look, detail: size >= 40)
            }
        }
        .frame(width: size, height: size)
        .onAppear { if lively && !still { eyes.start() } }
        .onDisappear { eyes.stop() }
        .onChange(of: mood) { if lively && !still && (mood == .happy || mood == .alert) { eyes.react() } }   // idle and thinking have nothing to play
        .accessibilityHidden(true)
    }
}

/// The blink and the glance, on timers, and the moment after a change of mood when frames run.
@MainActor final class BlipEyes: ObservableObject {
    @Published private(set) var closed = false
    /// Where the eyes look: -1 left, 0 ahead, 1 right.
    @Published private(set) var look: CGFloat = 0
    @Published private(set) var reacting = false
    /// When the mood last changed (seconds since the reference date). Read by the frames, never drawn from alone.
    private(set) var changed: Double = -100
    private var task: Task<Void, Never>?, reaction: Task<Void, Never>?

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 3...6)))
                guard let self, !Task.isCancelled else { return }
                if Int.random(in: 0..<3) == 0 {                          // a look aside, then back
                    look = Bool.random() ? 1 : -1
                    try? await Task.sleep(for: .milliseconds(Int.random(in: 600...1200)))
                    look = 0
                } else {
                    closed = true
                    try? await Task.sleep(for: .milliseconds(140))
                    closed = false
                }
            }
        }
    }

    func react() {
        changed = Date().timeIntervalSinceReferenceDate
        reacting = true
        reaction?.cancel()
        reaction = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Blip.reaction))
            if !Task.isCancelled { self?.reacting = false }
        }
    }

    func stop() { task?.cancel(); task = nil; reaction?.cancel(); reaction = nil; reacting = false }
}

enum Blip {
    static let violet = Color(red: 0.62, green: 0.42, blue: 1.0), pink = Color(red: 0.92, green: 0.42, blue: 0.9)
    static let screen = Color(red: 0.09, green: 0.07, blue: 0.17), glow = Color(red: 0.49, green: 1.0, blue: 0.83)
    static let warm = Color(red: 1.0, green: 0.83, blue: 0.42), cheek = Color(red: 1.0, green: 0.56, blue: 0.78)

    /// How long a change of mood plays: a hop and a wave when done, a start when it found something.
    static let reaction = 1.6

    /// Where Blip is and how its light glows at a moment: pure, so tests can check it settles.
    struct Motion: Equatable {
        var dx: CGFloat = 0, dy: CGFloat = 0
        var pulse: Double = 1
        /// The waving arm's swing, -1...1, 0 at rest.
        var wave: Double = 0
        /// Where thinking eyes read, -1...1. The arms' typing, -1...1. The antenna ring's spread, 0...1.
        var scan: Double = 0, typing: Double = 0, ring: Double = 0
        static let rest = Motion()
    }

    static func motion(mood: BlipMood, t: Double, since: Double, floats: Bool) -> Motion {
        var m = Motion()
        switch mood {
        case .thinking:
            m.dy = sin(t * 2.4) * 2.5
            m.pulse = 0.55 + 0.45 * sin(t * 4)
            m.scan = sin(t * 1.9)
            m.ring = (t * 0.8).truncatingRemainder(dividingBy: 1)
        case .crunching:                                                       // quick and busy: a hum, typing, a fast light
            m.dy = sin(t * 9) * 1.4
            m.dx = sin(t * 23) * 0.5
            m.pulse = 0.5 + 0.5 * abs(sin(t * 7))
            m.typing = sin(t * 14)
            m.ring = (t * 1.7).truncatingRemainder(dividingBy: 1)
        default:
            if floats { m.dy = sin(t * 1.6) * 2; m.pulse = 0.78 + 0.22 * sin(t * 1.8) }
        }
        guard since >= 0, since < reaction else { return m }
        let fade = 1 - since / reaction
        switch mood {
        case .happy:
            if since < 0.5 { m.dy -= sin(.pi * since / 0.5) * 6 }                    // a hop
            m.wave = sin(since * 11) * fade
        case .alert:
            if since < 0.6 { m.dx = sin(since * 42) * 3 * (1 - since / 0.6) }       // a start
            m.pulse = 0.5 + 0.5 * abs(cos(since * 9))                               // the light flashes
        case .thinking, .crunching, .idle: break
        }
        return m
    }

    static func draw(in g: inout GraphicsContext, mood: BlipMood, t: Double, motion: Motion, blink: Bool, look: CGFloat, detail: Bool) {
        let bob = motion.dy, pulse = motion.pulse
        g.translateBy(x: motion.dx, y: bob)
        let fill = GraphicsContext.Shading.linearGradient(Gradient(colors: [violet, pink]), startPoint: CGPoint(x: 20, y: 25), endPoint: CGPoint(x: 100, y: 105))

        // Antenna, its light: warm when it found something.
        var stalk = Path(); stalk.move(to: CGPoint(x: 60, y: 31)); stalk.addLine(to: CGPoint(x: 60, y: 15))
        g.stroke(stalk, with: .color(violet), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        let light = mood == .alert ? warm : .white
        g.fill(Path(ellipseIn: CGRect(x: 51, y: 2, width: 18, height: 18)), with: .color(light.opacity(0.25 * pulse)))
        g.fill(Path(ellipseIn: CGRect(x: 54, y: 5, width: 12, height: 12)), with: .color(light.opacity(0.6 + 0.4 * pulse)))
        if mood.busy {                                                         // a signal going out, ring after ring
            let r = 7 + 9 * motion.ring
            g.stroke(Path(ellipseIn: CGRect(x: 60 - r, y: 11 - r, width: 2 * r, height: 2 * r)),
                     with: .color(glow.opacity(0.7 * (1 - motion.ring))), lineWidth: 2.2)
        }

        // Arms behind the body: the right one waves when content.
        let tapL = 7 * max(0, motion.typing), tapR = 7 * max(0, -motion.typing)          // typing: one arm, then the other
        var left = Path(); left.move(to: CGPoint(x: 21, y: 78)); left.addQuadCurve(to: CGPoint(x: 12, y: 92 - tapL), control: CGPoint(x: 10, y: 80))
        var right = Path(); right.move(to: CGPoint(x: 99, y: 78))
        if mood == .happy {
            right.addQuadCurve(to: CGPoint(x: 110 + 5 * motion.wave, y: 58 + 2 * abs(motion.wave)), control: CGPoint(x: 112, y: 74))
        }
        else { right.addQuadCurve(to: CGPoint(x: 108, y: 92 - tapR), control: CGPoint(x: 110, y: 80)) }
        g.stroke(left, with: .color(violet), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        g.stroke(right, with: .color(pink), style: StrokeStyle(lineWidth: 6, lineCap: .round))

        // The body, a soft drop with little feet, and light on its top left.
        let body = Self.body
        g.fill(body, with: fill)
        g.fill(body, with: .radialGradient(Gradient(colors: [.white.opacity(0.42), .white.opacity(0)]), center: CGPoint(x: 42, y: 40), startRadius: 0, endRadius: 46))

        // The visor: a little terminal.
        let visor = Path(roundedRect: CGRect(x: 33, y: 47, width: 54, height: 32), cornerRadius: 14)
        g.fill(visor, with: .color(screen))
        g.stroke(visor, with: .color(.white.opacity(0.2)), lineWidth: 1)
        eyes(in: &g, mood: mood, blink: blink, look: look, pulse: pulse, scan: motion.scan, t: t, visor: visor)

        if mood == .happy {
            g.fill(Path(ellipseIn: CGRect(x: 23, y: 76, width: 10, height: 10)), with: .color(cheek.opacity(0.75)))
            g.fill(Path(ellipseIn: CGRect(x: 87, y: 76, width: 10, height: 10)), with: .color(cheek.opacity(0.75)))
        }
        guard detail else { return }
        g.translateBy(x: -motion.dx, y: -bob)
        if mood.busy {
            for i in 0..<3 {
                let on = 0.3 + 0.7 * max(0, sin(t * 5 - Double(i) * 0.9))
                g.fill(Path(ellipseIn: CGRect(x: 84 + Double(i) * 10 - 3, y: 26 - Double(i) * 3 - 3, width: 6.4, height: 6.4)), with: .color(violet.opacity(on)))
            }
        }
        if mood == .alert { g.fill(spark(at: CGPoint(x: 99, y: 22), 0.8 + 0.25 * pulse), with: .color(warm)) }
        if mood == .happy { g.fill(spark(at: CGPoint(x: 18, y: 26), 0.6), with: .color(warm)) }
    }

    private static func eyes(in g: inout GraphicsContext, mood: BlipMood, blink: Bool, look: CGFloat, pulse: Double,
                             scan: Double, t: Double, visor: Path) {
        let on = GraphicsContext.Shading.color(glow)
        switch mood {
        case .happy:
            var p = Path()
            p.move(to: CGPoint(x: 45, y: 66)); p.addQuadCurve(to: CGPoint(x: 57, y: 66), control: CGPoint(x: 51, y: 57))
            p.move(to: CGPoint(x: 63, y: 66)); p.addQuadCurve(to: CGPoint(x: 75, y: 66), control: CGPoint(x: 69, y: 57))
            g.stroke(p, with: on, style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
        case .thinking:                                                      // eyes reading across, half closed in thought
            let x = 6 * scan
            g.fill(Path(roundedRect: CGRect(x: 46 + x, y: 58, width: 8, height: 7), cornerRadius: 2.5), with: on)
            g.fill(Path(roundedRect: CGRect(x: 66 + x, y: 58, width: 8, height: 7), cornerRadius: 2.5), with: on)
            g.fill(Path(roundedRect: CGRect(x: 52, y: 70, width: 16, height: 2.6), cornerRadius: 1.3), with: .color(glow.opacity(0.25 + 0.5 * pulse)))
        case .crunching:                                                     // rows of data streaming past
            var screen = g
            screen.clip(to: visor)
            for row in 0..<3 {
                let speed = 22.0 + Double(row) * 13
                for k in 0..<6 {
                    let w = 3 + Double((k * 7 + row * 3) % 5) * 1.6
                    let x = 30 + (Double(k) * 11 + t * speed).truncatingRemainder(dividingBy: 66)
                    let lit = 0.35 + 0.65 * Double((k + row) % 3) / 2
                    screen.fill(Path(roundedRect: CGRect(x: x, y: 53 + Double(row) * 8, width: w, height: 3.6), cornerRadius: 1.4),
                                with: .color(glow.opacity(lit)))
                }
            }
        case .alert:
            g.fill(Path(roundedRect: CGRect(x: 45, y: 54, width: 10, height: 15), cornerRadius: 3.5), with: on)
            g.fill(Path(roundedRect: CGRect(x: 65, y: 54, width: 10, height: 15), cornerRadius: 3.5), with: on)
        case .idle:
            let h: CGFloat = blink ? 2 : 11
            let x = 4 * look                                                   // a glance, inside the visor
            g.fill(Path(roundedRect: CGRect(x: 46 + x, y: 62.5 - h / 2, width: 8, height: h), cornerRadius: min(3, h / 2)), with: on)
            g.fill(Path(roundedRect: CGRect(x: 66 + x, y: 62.5 - h / 2, width: 8, height: h), cornerRadius: min(3, h / 2)), with: on)
        }
    }

    private static let body: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 18, y: 74))
        p.addCurve(to: CGPoint(x: 60, y: 30), control1: CGPoint(x: 18, y: 46), control2: CGPoint(x: 36, y: 30))
        p.addCurve(to: CGPoint(x: 102, y: 74), control1: CGPoint(x: 84, y: 30), control2: CGPoint(x: 102, y: 46))
        p.addCurve(to: CGPoint(x: 80, y: 104), control1: CGPoint(x: 102, y: 94), control2: CGPoint(x: 92, y: 104))
        p.addCurve(to: CGPoint(x: 66, y: 99), control1: CGPoint(x: 74, y: 104), control2: CGPoint(x: 72, y: 99))
        p.addCurve(to: CGPoint(x: 52, y: 104), control1: CGPoint(x: 62, y: 99), control2: CGPoint(x: 58, y: 104))
        p.addCurve(to: CGPoint(x: 38, y: 99), control1: CGPoint(x: 46, y: 104), control2: CGPoint(x: 44, y: 99))
        p.addCurve(to: CGPoint(x: 18, y: 74), control1: CGPoint(x: 26, y: 99), control2: CGPoint(x: 18, y: 92))
        p.closeSubpath()
        return p
    }()

    private static func spark(at c: CGPoint, _ s: CGFloat) -> Path {
        var p = Path()
        let pts: [(CGFloat, CGFloat)] = [(0, -7), (2, -2), (7, 0), (2, 2), (0, 7), (-2, 2), (-7, 0), (-2, -2)]
        for (i, (x, y)) in pts.enumerated() {
            let q = CGPoint(x: c.x + x * s, y: c.y + y * s)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        return p
    }
}

extension BlipMood {
    /// At work: frames run, the antenna sends rings.
    var busy: Bool { self == .thinking || self == .crunching }
}
