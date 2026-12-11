import Foundation
import SwiftUI
import Testing
@testable import Hostwatch

/// Speaking to the assistant, with a helper that says what the test says.
@MainActor @Suite struct VoiceTests {
    private final class Helper: @unchecked Sendable {            // only touched on the main thread
        var line: (@Sendable (String) -> Void)?, ended: (@Sendable () -> Void)?
        var starts = 0, stops = 0, kills = 0
    }
    private final class Brain: AssistantBrain {
        var identity = "test", limits = AssistantLimits.claude, problem: String?, got: [String] = []
        func reply(_ turns: [AssistantTurn], instructions: String, partial: @escaping @MainActor (String) -> Void) async throws -> String {
            got.append(turns.last?.text ?? ""); return "ok"
        }
        func stop() {}
    }

    private func make() -> (Assistant, Helper, Brain) {
        let settings = AssistantSettings(defaults: scratchDefaults("hw-voice-\(UUID().uuidString)"))
        settings.engine = .claude
        let a = Assistant(settings: settings), h = Helper(), b = Brain()
        a.makeBrain = { _ in b }
        a.open = { _ in "a page" }
        a.voice.available = true
        a.voice.pause = .milliseconds(5)
        a.voice.launch = { line, ended in
            (h.line, h.ended) = (line, ended); h.starts += 1
            return VoiceHelper(stop: { MainActor.assumeIsolated { h.stops += 1 } }, kill: { MainActor.assumeIsolated { h.kills += 1 } })
        }
        return (a, h, b)
    }
    private func say(_ h: Helper, _ lines: String...) async {
        for l in lines { h.line?(l) }
        for _ in 0..<20 { await Task.yield() }
    }
    private func until(_ done: () -> Bool) async { for _ in 0..<400 where !done() { try? await Task.sleep(for: .milliseconds(5)) } }

    @Test func linesAreReadStrictly() {
        #expect(VoiceEvent(#"{"event":"text","done":"Show","open":"my agents"}"#) == .text("Show my agents"))
        #expect(VoiceEvent(#"{"event":"final","text":"a\nb‮"}"#) == .final("ab") && VoiceEvent(#"{"event":"level","value":7}"#) == .level(1))
        for bad in ["", "hello", "[]", #"{"event":"run"}"#, #"{"text":"x"}"#] { #expect(VoiceEvent(bad) == nil) }
        let long = String(repeating: "a ", count: 5_000)
        if case .final(let t) = VoiceEvent(#"{"event":"final","text":"\#(long)"}"#) { #expect(t.count <= VoiceEvent.most + 1) } else { Issue.record("no text") }
    }

    /// You talk, stop, and it is asked. Not before.
    @Test func whatYouSayIsAskedWhenYouFinish() async {
        let (a, h, b) = make()
        a.speak()
        #expect(a.voice.state == .starting)
        await say(h, #"{"event":"listening"}"#, #"{"event":"text","done":"","open":"What ran"}"#)
        #expect(a.draft == "What ran" && a.voice.state == .listening && b.got.isEmpty)
        await say(h, #"{"event":"text","done":"What ran today?","open":""}"#, #"{"event":"turn"}"#)
        await until { h.stops == 1 }
        #expect(h.stops == 1 && b.got.isEmpty)
        await say(h, #"{"event":"final","text":"What ran today?"}"#)
        await until { !b.got.isEmpty && !a.working }
        #expect(b.got.count == 1 && b.got[0].contains("What ran today?") && a.draft.isEmpty && a.panel.shown && !a.voice.on)
    }

    /// More words after the pause began: it isn't over.
    @Test func talkingOnKeepsListening() async {
        let (a, h, _) = make()
        a.voice.pause = .milliseconds(80)
        a.speak()
        await say(h, #"{"event":"listening"}"#, #"{"event":"turn"}"#, #"{"event":"text","done":"One.","open":"And"}"#)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(h.stops == 0 && a.voice.state == .listening)
    }

    @Test func pressingAgainKeepsTheWordsAndSendsNothing() async {
        let (a, h, b) = make()
        a.draft = "About curl:"
        a.speak()
        await say(h, #"{"event":"listening"}"#, #"{"event":"text","done":"","open":"what did"}"#)
        a.speak()
        #expect(h.stops == 1 && a.voice.state == .finishing)
        await say(h, #"{"event":"final","text":"what did it do?"}"#)
        #expect(a.draft == "About curl: what did it do?" && b.got.isEmpty && !a.voice.on)
    }

    @Test func escapeDropsWhatWasSaidAndLateWordsToo() async {
        let (a, h, b) = make()
        a.speak()
        await say(h, #"{"event":"listening"}"#, #"{"event":"text","done":"secret","open":""}"#)
        a.unspeak()
        await say(h, #"{"event":"text","done":"secret again","open":""}"#, #"{"event":"final","text":"secret again"}"#)
        #expect(h.kills == 1 && a.draft.isEmpty && b.got.isEmpty && !a.voice.on)
    }

    @Test func whatYouTypeMeanwhileWins() async {
        let (a, h, b) = make()
        a.speak()
        await say(h, #"{"event":"listening"}"#, #"{"event":"text","done":"one","open":""}"#)
        a.draft = "mine"
        await say(h, #"{"event":"text","done":"one two","open":""}"#)
        #expect(a.draft == "mine" && h.kills == 1 && b.got.isEmpty)
    }

    @Test func noMicrophoneSaysWhy() async {
        let (a, h, _) = make()
        a.speak()
        await say(h, #"{"event":"failed","why":"denied"}"#)
        #expect(a.voice.denied && a.voice.problem != nil && !a.voice.on)
        a.speak()
        #expect(a.voice.problem == nil && h.starts == 2)
        h.ended?(); for _ in 0..<20 { await Task.yield() }
        #expect(a.voice.problem == "Hostwatch Voice stopped." && !a.voice.denied)
    }

    /// Cleared or turned off, it doesn't listen on.
    @Test func offMeansNotListening() async {
        let (a, h, _) = make()
        a.speak(); a.clear()
        #expect(h.kills == 1 && !a.voice.on)
        a.speak(); a.settings.enabled = false
        #expect(h.kills == 2 && !a.voice.on)
        a.speak()
        #expect(h.starts == 2)
    }

    /// Started as responsible for itself, so macOS asks about it and not about the app.
    @Test func aHelperAnswersForItself() throws {
        let p = try Spawned.start("/bin/echo", ["hi"], ownPrivacy: true)
        var b = [UInt8](repeating: 0, count: 8)
        let n = read(try #require(p.stdout), &b, 8)
        p.wait()
        #expect(String(decoding: b.prefix(max(n, 0)), as: UTF8.self) == "hi\n")
        #expect(VoiceInput.helper(in: URL(fileURLWithPath: "/nowhere")) == nil)
    }

    /// The signature is what keeps the voice on this Mac: the sandbox, the microphone, nothing else.
    @Test func theHelperMayOnlyListen() throws {
        let file = CodebaseStructure.sources.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("voice/voice.entitlements")
        let o = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Bool])
        #expect(o == ["com.apple.security.app-sandbox": true, "com.apple.security.device.audio-input": true])
    }
}
