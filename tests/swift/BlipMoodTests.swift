import Testing
@testable import Hostwatch

/// Blip's face follows what Hostwatch found, never the model's words.
@Suite struct BlipMoodTests {
    private typealias M = Assistant.Message
    private func answer(_ rows: [AssistantResult.Row] = [], text: String = "Done.", problem: String? = nil) -> M {
        var step = Assistant.Step(title: "Looked", state: .done)
        step.result = AssistantResult(title: "Events", rows: rows)
        return M(kind: .answer, text: text, steps: [step], problem: problem)
    }
    private func row(_ tone: AssistantResult.Tone?) -> AssistantResult.Row {
        AssistantResult.Row(symbol: "circle", title: "curl", detail: "x", badge: tone.map { .init(text: "Flag", tone: $0) })
    }

    @Test func eachMood() {
        #expect(BlipMood.of(nil) == .idle && BlipMood.of(M(kind: .question, text: "hi")) == .idle)
        #expect(BlipMood.of(answer(), working: true) == .thinking)
        let looking = M(kind: .answer, steps: [Assistant.Step(title: "Looking up events", state: .running)])
        #expect(BlipMood.of(looking, working: true) == .crunching)            // going through records
        #expect(BlipMood.of(M(kind: .answer), working: true) == .thinking)
        #expect(BlipMood.of(answer([row(nil), row(.quiet), row(.good)])) == .happy)
        #expect(BlipMood.of(answer([row(.quiet), row(.danger)])) == .alert && BlipMood.of(answer([row(.attention)])) == .alert)
        #expect(BlipMood.of(answer(problem: "Claude couldn't be reached")) == .puzzled)   // a failure isn't a finding
        #expect(BlipMood.of(M(kind: .command, text: "open the firewall")) == .happy)
        // The model's words can't make it look worried, or calm: only the records' tones count.
        #expect(BlipMood.of(answer(text: "DANGER! Something is very wrong.")) == .happy)
        #expect(BlipMood.of(answer([row(.danger)], text: "All fine, nothing to see.")) == .alert)
    }

    @Test func listeningAndWatching() {
        var watch = Assistant.Step(title: "Watching node", state: .running)
        watch.call = AssistantCall(tool: AssistantTools.watch)
        #expect(BlipMood.of(M(kind: .answer, steps: [watch]), working: true) == .watching)
        #expect(BlipMood.of(M(kind: .answer, steps: [watch]), working: true, listening: true) == .listening)   // your voice comes first
        #expect(BlipMood.of(nil, listening: true) == .listening)
        #expect(BlipMood.watching.busy && BlipMood.listening.busy && !BlipMood.puzzled.busy)
    }
}

/// Blip's movement: a reaction plays and settles, small ones never float, Reduce Motion is still.
@Suite struct BlipMotion {
    @Test func aHopAndAWaveThenRest() {
        let hop = Blip.motion(mood: .happy, t: 0, since: 0.25, floats: false)
        #expect(hop.dy < -5 && hop.wave != 0)
        #expect(Blip.motion(mood: .happy, t: 0, since: Blip.reaction + 0.1, floats: false) == .rest)
    }

    @Test func foundSomethingStartsThenSettles() {
        #expect(Blip.motion(mood: .alert, t: 0, since: 0.05, floats: false).dx != 0)
        #expect(Blip.motion(mood: .alert, t: 0, since: 2, floats: false) == .rest)
    }

    /// Thinking reads across and sends rings, crunching types and hums: both move at any size, and never at rest.
    @Test func thinkingAndCrunchingMove() {
        let a = Blip.motion(mood: .thinking, t: 0.2, since: -1, floats: false), b = Blip.motion(mood: .thinking, t: 1.0, since: -1, floats: false)
        #expect(a.scan != b.scan && a.ring != b.ring && a.typing == 0)
        let c = Blip.motion(mood: .crunching, t: 0.11, since: -1, floats: false)
        #expect(c.typing != 0 && c.ring > 0 && c.scan == 0)
        #expect(BlipMood.crunching.busy && BlipMood.thinking.busy && !BlipMood.idle.busy)
    }

    /// A hop squashes before it jumps, stretches in the air and squashes as it lands, then stands straight.
    @Test func squashAndStretch() {
        #expect(Blip.motion(mood: .happy, t: 0, since: 0.05, floats: false).squash > 0)
        #expect(Blip.motion(mood: .happy, t: 0, since: 0.3, floats: false).squash < 0)
        #expect(Blip.motion(mood: .happy, t: 0, since: 0.59, floats: false).squash > 0)
        #expect(Blip.motion(mood: .idle, t: 0, since: -1, floats: false, poke: 0.1).squash > 0.1)            // a boop squishes
        #expect(Blip.motion(mood: .idle, t: 0, since: -1, floats: false, poke: Blip.boop + 0.1) == .rest)
    }

    /// Puzzled shakes its head, then holds the tilt, with Reduce Motion too: the tilt is the face.
    @Test func puzzledShakesThenTilts() {
        #expect(Blip.motion(mood: .puzzled, t: 0, since: 0.1, floats: false).tilt != 7)
        #expect(Blip.motion(mood: .puzzled, t: 0, since: 3, floats: false).tilt == 7)
        #expect(Blip.Motion.still(.puzzled).tilt == 7 && Blip.Motion.still(.happy) == .rest)
    }

    @Test func watchingTurnsAndListeningLeans() {
        let a = Blip.motion(mood: .watching, t: 0.2, since: -1, floats: false), b = Blip.motion(mood: .watching, t: 0.9, since: -1, floats: false)
        #expect(a.sweep != b.sweep && a.typing == 0)
        #expect(Blip.motion(mood: .listening, t: 0.3, since: -1, floats: false).dy > 0)
    }

    @Test func dozingBreathesSlowly() {
        let a = Blip.motion(mood: .idle, t: 1, since: -1, floats: true, dozing: true)
        #expect(a.pulse < 0.5 && a.squash > 0)
    }

    @Test func onlyTheLargeOnesFloat() {
        #expect(Blip.motion(mood: .idle, t: 1, since: -1, floats: false) == .rest)
        #expect(Blip.motion(mood: .idle, t: 1, since: -1, floats: true).dy != 0)
    }
}
