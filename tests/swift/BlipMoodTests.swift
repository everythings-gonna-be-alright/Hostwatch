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
        #expect(BlipMood.of(answer([row(nil), row(.quiet), row(.good)])) == .happy)
        #expect(BlipMood.of(answer([row(.quiet), row(.danger)])) == .alert && BlipMood.of(answer([row(.attention)])) == .alert)
        #expect(BlipMood.of(answer(problem: "Claude couldn't be reached")) == .idle)   // a failure isn't a finding
        #expect(BlipMood.of(M(kind: .command, text: "open the firewall")) == .happy)
        // The model's words can't make it look worried, or calm: only the records' tones count.
        #expect(BlipMood.of(answer(text: "DANGER! Something is very wrong.")) == .happy)
        #expect(BlipMood.of(answer([row(.danger)], text: "All fine, nothing to see.")) == .alert)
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

    @Test func onlyTheLargeOnesFloat() {
        #expect(Blip.motion(mood: .idle, t: 1, since: -1, floats: false) == .rest)
        #expect(Blip.motion(mood: .idle, t: 1, since: -1, floats: true).dy != 0)
    }
}
