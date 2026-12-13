import SwiftUI

/// How Blip is drawn and moves: pure, on a 120-point grid, so tests can check that every moment settles.
enum Blip {
    static let violet = Color(red: 0.62, green: 0.42, blue: 1.0), pink = Color(red: 0.92, green: 0.42, blue: 0.9)
    static let screen = Color(red: 0.09, green: 0.07, blue: 0.17), glow = Color(red: 0.49, green: 1.0, blue: 0.83)
    static let warm = Color(red: 1.0, green: 0.83, blue: 0.42), cheek = Color(red: 1.0, green: 0.56, blue: 0.78)

    /// How long a change of mood plays: a hop and a wave when done, a start when it found something, a shake when stuck.
    static let reaction = 1.6
    /// A boop: a squish, a bounce and a happy face.
    static let boop = 0.9

    /// The face at a moment. `open`: the eyes, 1 open, 0 shut mid-blink. `look`: -1 left, 0 ahead, 1 right.
    struct Face: Equatable {
        var mood: BlipMood
        var open: Double = 1
        var look: CGFloat = 0
        var level: Double = 0.5
        var dozing = false
    }

    /// Where Blip is and how its light glows at a moment.
    struct Motion: Equatable {
        var dx: CGFloat = 0, dy: CGFloat = 0
        var pulse: Double = 1
        /// The waving arm's swing, -1...1, 0 at rest.
        var wave: Double = 0
        /// Where thinking eyes read, -1...1. The arms' typing, -1...1. The antenna ring's spread, 0...1.
        var scan: Double = 0, typing: Double = 0, ring: Double = 0
        /// Squash (above 0) and stretch (below), from the feet. The head's tilt, in degrees.
        var squash: Double = 0, tilt: Double = 0
        /// The radar's turn while watching, 0...1.
        var sweep: Double = 0
        static let rest = Motion()

        /// Reduce Motion: no movement, but a pose that carries meaning stays (the puzzled tilt).
        static func still(_ mood: BlipMood) -> Motion { mood == .puzzled ? Motion(tilt: 7) : rest }
    }

    static func motion(mood: BlipMood, t: Double, since: Double, floats: Bool, dozing: Bool = false, poke: Double = -1) -> Motion {
        var m = Motion()
        switch mood {
        case .thinking:                                                        // a slow bob, the head tilting in thought
            m.dy = sin(t * 2.4) * 2.5
            m.pulse = 0.55 + 0.45 * sin(t * 4)
            m.scan = sin(t * 1.9)
            m.ring = (t * 0.8).truncatingRemainder(dividingBy: 1)
            m.tilt = sin(t * 0.9) * 4
        case .crunching:                                                       // quick and busy: a hum, typing, a fast light
            m.dy = sin(t * 9) * 1.4
            m.dx = sin(t * 23) * 0.5
            m.pulse = 0.5 + 0.5 * abs(sin(t * 7))
            m.typing = sin(t * 14)
            m.ring = (t * 1.7).truncatingRemainder(dividingBy: 1)
            m.squash = abs(sin(t * 9)) * 0.03
        case .watching:                                                        // still and intent, the radar turning
            m.sweep = (t * 0.55).truncatingRemainder(dividingBy: 1)
            m.pulse = 0.6 + 0.4 * sin(t * 2.2)
            m.ring = (t * 0.45).truncatingRemainder(dividingBy: 1)
            m.dy = sin(t * 1.2) * 0.8
        case .listening:                                                       // leaning in, nodding a little
            m.dy = 1.5 + sin(t * 3.1) * 1
            m.tilt = -3 + sin(t * 1.4) * 2
            m.pulse = 0.6 + 0.4 * abs(sin(t * 6))
            m.ring = (t * 1.1).truncatingRemainder(dividingBy: 1)
        case .puzzled:
            m.tilt = 7
        case .idle, .alert, .happy:
            if dozing { m.dy = sin(t * 0.9) * 2.5; m.squash = 0.025 + 0.025 * sin(t * 0.9); m.pulse = 0.3 }
            else if floats { m.dy = sin(t * 1.6) * 2; m.pulse = 0.78 + 0.22 * sin(t * 1.8); m.squash = sin(t * 1.6) * 0.012 }
        }
        if poke >= 0, poke < boop { applyBoop(&m, poke) }
        guard since >= 0, since < reaction else { return m }
        let fade = 1 - since / reaction
        switch mood {
        case .happy:
            hop(&m, since)
            m.wave = sin(since * 11) * fade
        case .alert:
            if since < 0.6 { m.dx = sin(since * 42) * 3 * (1 - since / 0.6) }       // a start
            m.squash = since < 0.15 ? -0.08 * sin(.pi * since / 0.15) : 0          // jumps up tall
            m.pulse = 0.5 + 0.5 * abs(cos(since * 9))                               // the light flashes
        case .puzzled:
            if since < 0.9 { m.tilt = 7 + sin(since * 16) * 6 * (1 - since / 0.9) } // a shake of the head
        case .idle:
            if since < 0.6 { m.dy -= sin(.pi * since / 0.6) * 3 }                   // waking: a little start
        case .thinking, .crunching, .watching, .listening: break
        }
        return m
    }

    /// A hop with squash and stretch: down before it jumps, tall in the air, squashed as it lands.
    private static func hop(_ m: inout Motion, _ s: Double) {
        if s < 0.1 { m.squash = 0.12 * sin(.pi * s / 0.1) }
        else if s < 0.5 { m.dy -= sin(.pi * (s - 0.1) / 0.4) * 7; m.squash = -0.07 * sin(.pi * (s - 0.1) / 0.4) }
        else if s < 0.68 { m.squash = 0.1 * sin(.pi * (s - 0.5) / 0.18) }
    }

    private static func applyBoop(_ m: inout Motion, _ s: Double) {
        if s < 0.22 { m.squash = 0.2 * sin(.pi * s / 0.22) }
        else { hop(&m, s - 0.22); m.dy *= 0.7 }
    }

    // MARK: Drawing

    static func draw(in g: inout GraphicsContext, face: Face, t: Double, motion: Motion, detail: Bool) {
        let mood = face.mood, pulse = motion.pulse
        g.translateBy(x: motion.dx, y: motion.dy)
        // Squash and stretch from the feet, the tilt round the middle of the body.
        if motion.squash != 0 || motion.tilt != 0 {
            g.translateBy(x: 60, y: 104)
            g.scaleBy(x: 1 + motion.squash * 0.7, y: 1 - motion.squash)
            g.translateBy(x: 0, y: -34)
            g.rotate(by: .degrees(motion.tilt))
            g.translateBy(x: -60, y: -70)
        }
        let fill = GraphicsContext.Shading.linearGradient(Gradient(colors: [violet, pink]), startPoint: CGPoint(x: 20, y: 25), endPoint: CGPoint(x: 100, y: 105))

        antenna(in: &g, face: face, motion: motion)

        // Arms behind the body: the right one waves when content, both type when crunching, one cups an ear listening.
        let tapL = 7 * max(0, motion.typing), tapR = 7 * max(0, -motion.typing)
        var left = Path(); left.move(to: CGPoint(x: 21, y: 78))
        if mood == .puzzled { left.addQuadCurve(to: CGPoint(x: 26, y: 56), control: CGPoint(x: 6, y: 70)) }   // scratching its head
        else { left.addQuadCurve(to: CGPoint(x: 12, y: 92 - tapL), control: CGPoint(x: 10, y: 80)) }
        var right = Path(); right.move(to: CGPoint(x: 99, y: 78))
        if mood == .happy {
            right.addQuadCurve(to: CGPoint(x: 110 + 5 * motion.wave, y: 58 + 2 * abs(motion.wave)), control: CGPoint(x: 112, y: 74))
        } else if mood == .listening {
            right.addQuadCurve(to: CGPoint(x: 100, y: 52), control: CGPoint(x: 116, y: 66))
        } else { right.addQuadCurve(to: CGPoint(x: 108, y: 92 - tapR), control: CGPoint(x: 110, y: 80)) }
        g.stroke(left, with: .color(violet), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        g.stroke(right, with: .color(pink), style: StrokeStyle(lineWidth: 6, lineCap: .round))

        // The body, a soft drop with little feet, and light on its top left.
        g.fill(body, with: fill)
        g.fill(body, with: .radialGradient(Gradient(colors: [.white.opacity(0.42), .white.opacity(0)]), center: CGPoint(x: 42, y: 40), startRadius: 0, endRadius: 46))

        // The visor: a little terminal.
        let visor = Path(roundedRect: CGRect(x: 33, y: 47, width: 54, height: 32), cornerRadius: 14)
        g.fill(visor, with: .color(screen))
        g.stroke(visor, with: .color(.white.opacity(0.2)), lineWidth: 1)
        eyes(in: &g, face: face, pulse: pulse, motion: motion, t: t, visor: visor)

        if mood == .happy {
            g.fill(Path(ellipseIn: CGRect(x: 23, y: 76, width: 10, height: 10)), with: .color(cheek.opacity(0.75)))
            g.fill(Path(ellipseIn: CGRect(x: 87, y: 76, width: 10, height: 10)), with: .color(cheek.opacity(0.75)))
        }
        guard detail else { return }
        signs(in: &g, face: face, motion: motion, t: t)
    }

    private static func antenna(in g: inout GraphicsContext, face: Face, motion: Motion) {
        let mood = face.mood, pulse = motion.pulse
        var stalk = Path(); stalk.move(to: CGPoint(x: 60, y: 31))
        stalk.addQuadCurve(to: CGPoint(x: 60 + motion.tilt * 0.4, y: 15), control: CGPoint(x: 60, y: 22))   // bends with the head
        g.stroke(stalk, with: .color(violet), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        let light: Color = mood == .alert ? warm : mood == .listening ? glow : mood == .puzzled ? violet : .white
        let strength = mood == .listening ? 0.35 + 0.65 * face.level : face.dozing ? 0.15 : pulse
        let x = 60 + motion.tilt * 0.4
        g.fill(Path(ellipseIn: CGRect(x: x - 9, y: 2, width: 18, height: 18)), with: .color(light.opacity(0.25 * strength)))
        g.fill(Path(ellipseIn: CGRect(x: x - 6, y: 5, width: 12, height: 12)), with: .color(light.opacity(0.5 + 0.5 * strength)))
        if mood.busy {                                                         // a signal going out, ring after ring
            let r = 7 + 9 * motion.ring
            g.stroke(Path(ellipseIn: CGRect(x: x - r, y: 11 - r, width: 2 * r, height: 2 * r)),
                     with: .color(glow.opacity(0.7 * (1 - motion.ring))), lineWidth: 2.2)
        }
    }

    private static func eyes(in g: inout GraphicsContext, face: Face, pulse: Double, motion: Motion, t: Double, visor: Path) {
        let on = GraphicsContext.Shading.color(glow)
        switch face.mood {
        case .happy:
            var p = Path()
            p.move(to: CGPoint(x: 45, y: 66)); p.addQuadCurve(to: CGPoint(x: 57, y: 66), control: CGPoint(x: 51, y: 57))
            p.move(to: CGPoint(x: 63, y: 66)); p.addQuadCurve(to: CGPoint(x: 75, y: 66), control: CGPoint(x: 69, y: 57))
            g.stroke(p, with: on, style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
        case .thinking:                                                      // eyes reading across, half closed in thought
            let x = 6 * motion.scan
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
        case .watching:                                                      // a radar: the sweep and a blip it finds
            var screen = g
            screen.clip(to: visor)
            let c = CGPoint(x: 60, y: 63), angle = motion.sweep * 2 * .pi
            screen.stroke(Path(ellipseIn: CGRect(x: c.x - 13, y: c.y - 13, width: 26, height: 26)), with: .color(glow.opacity(0.25)), lineWidth: 1)
            screen.stroke(Path(ellipseIn: CGRect(x: c.x - 6.5, y: c.y - 6.5, width: 13, height: 13)), with: .color(glow.opacity(0.18)), lineWidth: 1)
            for k in 0..<7 {                                                 // the sweep with its fading trail
                let a = angle - Double(k) * 0.13
                var line = Path(); line.move(to: c); line.addLine(to: CGPoint(x: c.x + cos(a) * 15, y: c.y + sin(a) * 15))
                screen.stroke(line, with: .color(glow.opacity(0.8 * (1 - Double(k) / 7))), lineWidth: k == 0 ? 2 : 1.6)
            }
            let spot = 2.3, since = (angle - spot).truncatingRemainder(dividingBy: 2 * .pi)
            let seen = max(0, 1 - (since < 0 ? since + 2 * .pi : since) / 3)
            screen.fill(Path(ellipseIn: CGRect(x: c.x + cos(spot) * 9 - 2.2, y: c.y + sin(spot) * 9 - 2.2, width: 4.4, height: 4.4)),
                        with: .color(warm.opacity(seen)))
        case .listening:                                                     // the voice as bars, as loud as you are
            var screen = g
            screen.clip(to: visor)
            let loud = 0.2 + 0.8 * face.level
            for i in 0..<5 {
                let h = 3 + 16 * loud * (0.45 + 0.55 * abs(sin(t * 8 + Double(i) * 1.7)))
                screen.fill(Path(roundedRect: CGRect(x: 41 + Double(i) * 8.2, y: 63 - h / 2, width: 5, height: h), cornerRadius: 2.5), with: on)
            }
        case .alert:
            g.fill(Path(roundedRect: CGRect(x: 45, y: 54, width: 10, height: 15), cornerRadius: 3.5), with: on)
            g.fill(Path(roundedRect: CGRect(x: 65, y: 54, width: 10, height: 15), cornerRadius: 3.5), with: on)
        case .puzzled:                                                       // one eye wide, one squinting under a raised brow
            g.fill(Path(roundedRect: CGRect(x: 46, y: 57, width: 8, height: 12), cornerRadius: 3), with: on)
            g.fill(Path(roundedRect: CGRect(x: 66, y: 62, width: 8, height: 4), cornerRadius: 2), with: on)
            var brow = Path(); brow.move(to: CGPoint(x: 64, y: 56)); brow.addLine(to: CGPoint(x: 76, y: 53))
            g.stroke(brow, with: on, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        case .idle:
            if face.dozing {                                                 // eyes shut, curved down
                var p = Path()
                p.move(to: CGPoint(x: 45, y: 62)); p.addQuadCurve(to: CGPoint(x: 55, y: 62), control: CGPoint(x: 50, y: 67))
                p.move(to: CGPoint(x: 65, y: 62)); p.addQuadCurve(to: CGPoint(x: 75, y: 62), control: CGPoint(x: 70, y: 67))
                g.stroke(p, with: .color(glow.opacity(0.7)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                return
            }
            let h = max(2, 11 * face.open)
            let x = 4 * face.look                                            // a glance, inside the visor
            g.fill(Path(roundedRect: CGRect(x: 46 + x, y: 62.5 - h / 2, width: 8, height: h), cornerRadius: min(3, h / 2)), with: on)
            g.fill(Path(roundedRect: CGRect(x: 66 + x, y: 62.5 - h / 2, width: 8, height: h), cornerRadius: min(3, h / 2)), with: on)
        }
    }

    /// What floats beside the large ones: thought dots, a spark, a question mark, sleepy z's, sound waves.
    private static func signs(in g: inout GraphicsContext, face: Face, motion: Motion, t: Double) {
        var g = g
        g.rotate(by: .degrees(-motion.tilt))                                  // signs float upright, not with the head
        switch face.mood {
        case .thinking, .crunching:
            for i in 0..<3 {
                let on = 0.3 + 0.7 * max(0, sin(t * 5 - Double(i) * 0.9))
                g.fill(Path(ellipseIn: CGRect(x: 84 + Double(i) * 10 - 3, y: 26 - Double(i) * 3 - 3, width: 6.4, height: 6.4)), with: .color(violet.opacity(on)))
            }
        case .alert: g.fill(spark(at: CGPoint(x: 99, y: 22), 0.8 + 0.25 * motion.pulse), with: .color(warm))
        case .happy:
            g.fill(spark(at: CGPoint(x: 18, y: 26), 0.6), with: .color(warm))
            g.fill(spark(at: CGPoint(x: 100, y: 34), 0.4 + 0.15 * sin(t * 6)), with: .color(cheek))
        case .puzzled:
            g.draw(Text("?").font(.system(size: 26, weight: .heavy, design: .rounded)).foregroundStyle(violet), at: CGPoint(x: 98, y: 26))
        case .listening:                                                      // sound arriving at the cupped hand
            for i in 0..<3 {
                let phase = (t * 1.2 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                let r = 6 + 12 * phase
                var arc = Path()
                arc.addArc(center: CGPoint(x: 118, y: 46), radius: r, startAngle: .degrees(150), endAngle: .degrees(210), clockwise: false)
                g.stroke(arc, with: .color(glow.opacity(0.7 * (1 - phase))), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        case .idle where face.dozing:
            for i in 0..<3 {
                let phase = (t * 0.35 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                let p = CGPoint(x: 90 + 14 * phase + 3 * sin(t + Double(i)), y: 34 - 30 * phase)
                g.draw(Text("z").font(.system(size: 9 + 9 * phase, weight: .bold, design: .rounded))
                    .foregroundStyle(violet.opacity(phase < 0.15 ? phase / 0.15 : 1 - phase)), at: p)
            }
        case .idle, .watching: break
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
