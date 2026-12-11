import SwiftUI

/// Blip: a soft little robot with a terminal visor for a face and an antenna light. One Canvas, drawn on a 120-point
/// grid and scaled. It moves only while thinking (every frame, as the working glow beside it does), otherwise it
/// blinks now and then when `lively`. Reduce Motion: still, a face for each mood.
struct BlipView: View {
    var mood: BlipMood = .idle
    var size: CGFloat = 28
    /// Blinks every few seconds. Only the ones that stand for the assistant now, not every answer above.
    var lively = false
    @Environment(\.accessibilityReduceMotion) private var still
    @StateObject private var eyes = BlipEyes()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: mood != .thinking || still)) { context in
            let t = still ? 0 : context.date.timeIntervalSinceReferenceDate
            Canvas { g, canvas in
                g.scaleBy(x: canvas.width / 120, y: canvas.height / 120)
                Blip.draw(in: &g, mood: mood, t: mood == .thinking ? t : 0, blink: eyes.closed, detail: size >= 40)
            }
        }
        .frame(width: size, height: size)
        .onAppear { if lively && !still { eyes.start() } }
        .onDisappear { eyes.stop() }
        .accessibilityHidden(true)
    }
}

/// The blink: closed for a moment every four to seven seconds. A timer, not a frame loop.
@MainActor final class BlipEyes: ObservableObject {
    @Published private(set) var closed = false
    private var task: Task<Void, Never>?

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 4...7)))
                self?.closed = true
                try? await Task.sleep(for: .milliseconds(140))
                self?.closed = false
            }
        }
    }

    func stop() { task?.cancel(); task = nil }
}

enum Blip {
    static let violet = Color(red: 0.62, green: 0.42, blue: 1.0), pink = Color(red: 0.92, green: 0.42, blue: 0.9)
    static let screen = Color(red: 0.09, green: 0.07, blue: 0.17), glow = Color(red: 0.49, green: 1.0, blue: 0.83)
    static let warm = Color(red: 1.0, green: 0.83, blue: 0.42), cheek = Color(red: 1.0, green: 0.56, blue: 0.78)

    static func draw(in g: inout GraphicsContext, mood: BlipMood, t: Double, blink: Bool, detail: Bool) {
        let bob = mood == .thinking ? sin(t * 2.4) * 2.5 : 0
        let pulse = mood == .thinking ? 0.55 + 0.45 * sin(t * 4) : 1
        g.translateBy(x: 0, y: bob)
        let fill = GraphicsContext.Shading.linearGradient(Gradient(colors: [violet, pink]), startPoint: CGPoint(x: 20, y: 25), endPoint: CGPoint(x: 100, y: 105))

        // Antenna, its light: warm when it found something.
        var stalk = Path(); stalk.move(to: CGPoint(x: 60, y: 31)); stalk.addLine(to: CGPoint(x: 60, y: 15))
        g.stroke(stalk, with: .color(violet), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        let light = mood == .alert ? warm : .white
        g.fill(Path(ellipseIn: CGRect(x: 51, y: 2, width: 18, height: 18)), with: .color(light.opacity(0.25 * pulse)))
        g.fill(Path(ellipseIn: CGRect(x: 54, y: 5, width: 12, height: 12)), with: .color(light.opacity(0.6 + 0.4 * pulse)))

        // Arms behind the body: the right one waves when content.
        var left = Path(); left.move(to: CGPoint(x: 21, y: 78)); left.addQuadCurve(to: CGPoint(x: 12, y: 92), control: CGPoint(x: 10, y: 80))
        var right = Path(); right.move(to: CGPoint(x: 99, y: 78))
        if mood == .happy { right.addQuadCurve(to: CGPoint(x: 110, y: 58), control: CGPoint(x: 112, y: 74)) }
        else { right.addQuadCurve(to: CGPoint(x: 108, y: 92), control: CGPoint(x: 110, y: 80)) }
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
        eyes(in: &g, mood: mood, blink: blink, pulse: pulse)

        if mood == .happy {
            g.fill(Path(ellipseIn: CGRect(x: 23, y: 76, width: 10, height: 10)), with: .color(cheek.opacity(0.75)))
            g.fill(Path(ellipseIn: CGRect(x: 87, y: 76, width: 10, height: 10)), with: .color(cheek.opacity(0.75)))
        }
        guard detail else { return }
        g.translateBy(x: 0, y: -bob)
        if mood == .thinking {
            for i in 0..<3 {
                let on = 0.3 + 0.7 * max(0, sin(t * 5 - Double(i) * 0.9))
                g.fill(Path(ellipseIn: CGRect(x: 84 + Double(i) * 10 - 3, y: 26 - Double(i) * 3 - 3, width: 6.4, height: 6.4)), with: .color(violet.opacity(on)))
            }
        }
        if mood == .alert { g.fill(spark(at: CGPoint(x: 99, y: 22), 1), with: .color(warm)) }
        if mood == .happy { g.fill(spark(at: CGPoint(x: 18, y: 26), 0.6), with: .color(warm)) }
    }

    private static func eyes(in g: inout GraphicsContext, mood: BlipMood, blink: Bool, pulse: Double) {
        let on = GraphicsContext.Shading.color(glow)
        switch mood {
        case .happy:
            var p = Path()
            p.move(to: CGPoint(x: 45, y: 66)); p.addQuadCurve(to: CGPoint(x: 57, y: 66), control: CGPoint(x: 51, y: 57))
            p.move(to: CGPoint(x: 63, y: 66)); p.addQuadCurve(to: CGPoint(x: 75, y: 66), control: CGPoint(x: 69, y: 57))
            g.stroke(p, with: on, style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
        case .thinking:                                                      // a block cursor and a line being typed
            g.fill(Path(roundedRect: CGRect(x: 46, y: 59, width: 9, height: 9), cornerRadius: 2), with: on)
            g.fill(Path(roundedRect: CGRect(x: 62, y: 65, width: 13, height: 3.6), cornerRadius: 1.5), with: .color(glow.opacity(0.4 + 0.6 * pulse)))
        case .alert:
            g.fill(Path(roundedRect: CGRect(x: 45, y: 54, width: 10, height: 15), cornerRadius: 3.5), with: on)
            g.fill(Path(roundedRect: CGRect(x: 65, y: 54, width: 10, height: 15), cornerRadius: 3.5), with: on)
        case .idle:
            let h: CGFloat = blink ? 2 : 11
            g.fill(Path(roundedRect: CGRect(x: 46, y: 62.5 - h / 2, width: 8, height: h), cornerRadius: min(3, h / 2)), with: on)
            g.fill(Path(roundedRect: CGRect(x: 66, y: 62.5 - h / 2, width: 8, height: h), cornerRadius: min(3, h / 2)), with: on)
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
