import SwiftUI

/// Blip: a soft little robot with a terminal visor for a face and an antenna light. One Canvas, drawn on a 120-point
/// grid and scaled. Each mood has its own face and motion (`Blip.motion`), and a change of mood plays a moment: a hop
/// with squash and stretch when done, a start when it found something, a head shake when it couldn't get an answer.
/// Frames run only while it moves: busy moods, the large ones' float, a reaction, a blink or a glance. Reduce Motion:
/// still, every face kept.
struct BlipView: View {
    var mood: BlipMood = .idle
    var size: CGFloat = 28
    /// Moves now and then, follows the pointer, dozes in the large ones. Only the ones that stand for the assistant now.
    var lively = false
    /// A click boops it. Only where it isn't part of a button.
    var pokeable = false
    /// How loud you speak, 0 to 1, while it listens.
    var level = 0.5
    @Environment(\.accessibilityReduceMotion) private var still
    @StateObject private var eyes = BlipEyes()

    /// Big enough for a float to show: smaller, it moves less than a pixel and would only cost frames.
    private var floats: Bool { lively && size >= 40 }
    /// A boop shows a happy face for a moment, over a calm one only.
    private var shown: BlipMood { eyes.poked && mood == .idle ? .happy : eyes.dozing && mood == .idle ? .idle : mood }

    var body: some View {
        let running = !still && (shown.busy || floats || eyes.reacting || eyes.easing)
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !running)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { g, canvas in
                g.scaleBy(x: canvas.width / 120, y: canvas.height / 120)
                // The eyes' easing reads the clock now, not the frame's date: a paused timeline redraws once at the
                // end with an old date, which left a blink half shut.
                let now = Date().timeIntervalSinceReferenceDate
                let face = still ? Blip.Face(mood: shown) : eyes.face(mood: shown, now: now, level: level)
                let motion = still ? Blip.Motion.still(shown)
                    : Blip.motion(mood: shown, t: t, since: t - eyes.changed, floats: floats, dozing: face.dozing, poke: t - eyes.pokedAt)
                Blip.draw(in: &g, face: face, t: still ? 0 : t, motion: motion, detail: size >= 40)
            }
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .onAppear { if lively && !still { eyes.start(dozes: floats); if mood == .happy { eyes.react(to: mood) } } }   // a happy one greets with a wave
        .onDisappear { eyes.stop() }
        .onChange(of: mood) { if lively && !still { eyes.react(to: mood) } }
        .onContinuousHover { phase in
            guard lively, !still else { return }
            if case .active(let p) = phase { eyes.follow(max(-1, min(1, (p.x / size - 0.5) * 2.4))) } else { eyes.follow(nil) }
        }
        .onTapGesture { if pokeable && !still { eyes.poke() } }
        .accessibilityHidden(true)
    }
}

/// Blip's eyes and moments: blinks and glances on timers, eased; the pointer they follow; a doze after a while alone;
/// the moment after a change of mood or a boop when frames run.
@MainActor final class BlipEyes: ObservableObject {
    @Published private(set) var reacting = false
    /// A blink or a glance is under way: frames run for it.
    @Published private(set) var easing = false
    @Published private(set) var dozing = false
    @Published private(set) var poked = false
    /// When the mood last changed, and the last boop (seconds since the reference date). Read by the frames.
    private(set) var changed: Double = -100, pokedAt: Double = -100
    private var blinkAt: Double = -100
    private var lookFrom: CGFloat = 0, lookTo: CGFloat = 0, lookAt: Double = -100
    private var pointer: CGFloat?
    private var quietSince = Date().timeIntervalSinceReferenceDate
    private var dozes = false
    private var task: Task<Void, Never>?, moment: Task<Void, Never>?, ease: Task<Void, Never>?

    /// Alone this long, a large Blip dozes off. Any change, the pointer or a boop wakes it.
    static let doze = 45.0
    static let blink = 0.18, glance = 0.28

    private static var now: Double { Date().timeIntervalSinceReferenceDate }

    func start(dozes: Bool) {
        self.dozes = dozes
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 3...6)))
                guard let self, !Task.isCancelled else { return }
                if self.dozes && !self.dozing && Self.now - self.quietSince > Self.doze { self.dozing = true; continue }
                guard !self.dozing, self.pointer == nil else { continue }
                if Int.random(in: 0..<3) == 0 {                          // a look aside, then back
                    self.look(Bool.random() ? 1 : -1)
                    try? await Task.sleep(for: .milliseconds(Int.random(in: 700...1300)))
                    self.look(0)
                } else {
                    self.blinkAt = Self.now
                    self.run(Self.blink)
                    if Int.random(in: 0..<4) == 0 {                      // now and then a double blink
                        try? await Task.sleep(for: .milliseconds(240))
                        self.blinkAt = Self.now
                        self.run(Self.blink)
                    }
                }
            }
        }
    }

    func react(to mood: BlipMood) {
        wake()
        guard [.happy, .alert, .puzzled].contains(mood) else { return }  // the others move by themselves, or not at all
        changed = Self.now
        play(Blip.reaction)
    }

    /// The pointer over Blip: the eyes follow it. nil: it left.
    func follow(_ x: CGFloat?) {
        if x != nil { wake() }
        guard pointer.map({ abs($0 - (x ?? 0)) > 0.15 }) ?? true else { return }
        pointer = x
        look(x ?? 0)
    }

    func poke() {
        wake()
        pokedAt = Self.now
        poked = true
        play(Blip.boop)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Blip.boop))
            self?.poked = false
        }
    }

    func stop() {
        task?.cancel(); moment?.cancel(); ease?.cancel()
        task = nil; moment = nil; ease = nil
        reacting = false; easing = false; dozing = false
    }

    /// How the face is at a moment: eased blink and glance, dozing, the voice's level.
    func face(mood: BlipMood, now: Double, level: Double) -> Blip.Face {
        let b = (now - blinkAt) / Self.blink
        let open = b >= 0 && b < 1 ? 1 - sin(.pi * b) : 1
        let g = min(1, max(0, (now - lookAt) / Self.glance))
        let eased = g * g * (3 - 2 * g)                                       // smoothstep: starts and stops softly
        return Blip.Face(mood: mood, open: open, look: lookFrom + (lookTo - lookFrom) * eased,
                         level: level, dozing: dozing && mood == .idle)
    }

    private func wake() {
        quietSince = Self.now
        if dozing { dozing = false; changed = Self.now; play(0.6) }            // waking with a little start
    }

    private func look(_ x: CGFloat) {
        let current = face(mood: .idle, now: Self.now, level: 0).look
        lookFrom = current; lookTo = x; lookAt = Self.now
        run(Self.glance)
    }

    /// Frames for an eased blink or glance.
    private func run(_ seconds: Double) {
        easing = true
        ease?.cancel()
        ease = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds + 0.05))
            if !Task.isCancelled { self?.easing = false }
        }
    }

    /// Frames for a moment: a reaction, a boop, waking.
    private func play(_ seconds: Double) {
        reacting = true
        moment?.cancel()
        moment = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.reacting = false }
        }
    }
}

extension BlipMood {
    /// At work: frames run, the antenna sends rings.
    var busy: Bool { [.thinking, .crunching, .watching, .listening].contains(self) }
}

/// Blip for the assistant as it is now: listening while you speak, else the latest message's mood. `calm`: idle
/// whenever it isn't working (the Ask field shows no verdicts, the chat beside it does).
struct AssistantBlip: View {
    @ObservedObject var assistant: Assistant
    @ObservedObject var voice: VoiceInput
    var size: CGFloat
    var calm = false

    var body: some View {
        let listening = voice.state == .listening
        let mood = calm && !assistant.working && !listening ? BlipMood.idle
            : BlipMood.of(assistant.messages.last, working: assistant.working, listening: listening)
        BlipView(mood: mood, size: size, lively: true, level: voice.level)
    }
}
