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

    private func make(voice: VoiceSettings = VoiceSettings(defaults: scratchDefaults("hw-voice-\(UUID().uuidString)"))) -> (Assistant, Helper, Brain) {
        let settings = AssistantSettings(defaults: scratchDefaults("hw-voice-\(UUID().uuidString)"))
        settings.engine = .claude
        let a = Assistant(settings: settings, voice: VoiceInput(settings: voice)), h = Helper(), b = Brain()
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
        #expect(b.got.count == 1 && b.got[0].contains("What ran today?") && a.draft.isEmpty && !a.voice.on)
        #expect(a.panel.peek && !a.panel.shown)              // the answer shows above the field, the chat stays closed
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
        #expect(a.voice.problem == "Hostwatch Voice didn't start." && !a.voice.denied)
        a.speak()
        await say(h, #"{"event":"listening"}"#)
        h.ended?(); for _ in 0..<20 { await Task.yield() }
        #expect(a.voice.problem == "Hostwatch Voice stopped.")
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

    /// macOS counts a program inside an app as the app, which has no microphone: it runs from a copy outside, and only
    /// from one that is exactly what this build carries.
    @Test func itRunsFromACheckedCopyOutsideTheApp() throws {
        let files = FileManager.default, root = files.temporaryDirectory.appendingPathComponent("hw-voice-\(UUID().uuidString)")
        defer { try? files.removeItem(at: root) }
        func build(_ folder: String, _ version: String) throws -> URL {
            let app = root.appendingPathComponent(folder + "/" + VoiceCopy.name), model = app.appendingPathComponent("Contents/Resources/speech.tzf")
            for f in ["Contents/MacOS", "Contents/Resources"] { try files.createDirectory(at: app.appendingPathComponent(f), withIntermediateDirectories: true) }
            try files.copyItem(atPath: "/usr/bin/true", toPath: app.appendingPathComponent(VoiceCopy.program).path)
            try Data(version.utf8).write(to: model)
            let plist = ["CFBundleIdentifier": "test.voice", "CFBundleExecutable": "Hostwatch Voice", "CFBundlePackageType": "APPL", "CFBundleVersion": version]
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: app.appendingPathComponent("Contents/Info.plist"))
            _ = LocalCommand.run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
            #expect(VoiceCopy.isSame(app, as: app))
            return app
        }
        let one = try build("App one.app/Contents/Library/Helpers", "1"), two = try build("App two.app/Contents/Library/Helpers", "2")
        let data = root.appendingPathComponent("data"), copy = data.appendingPathComponent(VoiceCopy.name)
        let model = copy.appendingPathComponent("Contents/Resources/speech.tzf")
        func text() -> String? { try? String(contentsOf: model, encoding: .utf8) }
        _ = "0081;0;Safari;".withCString { setxattr(one.appendingPathComponent(VoiceCopy.program).path, "com.apple.quarantine", $0, 14, 0, 0) }

        let path = try #require(VoiceCopy.ready(from: one, in: data))
        #expect(path == copy.path + "/" + VoiceCopy.program && files.isExecutableFile(atPath: path) && text() == "1")
        #expect(getxattr(path, "com.apple.quarantine", nil, 0, 0, 0) < 0)
        let made = try files.attributesOfItem(atPath: copy.path)[.systemFileNumber] as? Int
        #expect(VoiceCopy.ready(from: one, in: data) != nil)
        #expect(try files.attributesOfItem(atPath: copy.path)[.systemFileNumber] as? Int == made)          // left alone when right

        try Data("changed".utf8).write(to: model)
        #expect(!VoiceCopy.isSame(copy, as: one) && VoiceCopy.ready(from: one, in: data) != nil && text() == "1")
        #expect(VoiceCopy.ready(from: two, in: data) != nil && text() == "2")                              // an update
        try files.removeItem(at: copy)
        try files.createSymbolicLink(at: copy, withDestinationURL: root)
        #expect(VoiceCopy.ready(from: two, in: data) != nil && text() == "2" && files.fileExists(atPath: one.path))

        try Data("broken".utf8).write(to: two.appendingPathComponent("Contents/Resources/speech.tzf"))
        #expect(VoiceCopy.ready(from: two, in: root.appendingPathComponent("other")) == nil)
        #expect(try files.contentsOfDirectory(atPath: data.path) == [VoiceCopy.name])
    }

    /// The signature is what keeps the voice on this Mac: the sandbox, the microphone, nothing else.
    @Test func theHelperMayOnlyListen() throws {
        let file = CodebaseStructure.sources.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("voice/voice.entitlements")
        let o = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Bool])
        #expect(o == ["com.apple.security.app-sandbox": true, "com.apple.security.device.audio-input": true])
    }

    // MARK: Settings

    @Test func settingsKeepAtLeastOneLanguage() {
        let v = VoiceSettings(defaults: scratchDefaults("hw-voice-\(UUID().uuidString)"))
        #expect(v.enabled && v.sendAfterPause && v.pause == 1.2 && v.argument == "en,uk")
        v.set(.en, false)
        #expect(v.argument == "uk" && v.spoken == "Ukrainian")
        v.set(.uk, false)
        #expect(v.argument == "uk")
        v.set(.en, true)
        #expect(v.spoken == "English or Ukrainian")
        #expect(VoiceSettings.read(["xx", "ru", "en"]) == [.en] && VoiceSettings.read([]) == VoiceLanguage.allCases)
        // Russian saved before it was taken out: never passed to the helper, the rest stays as you set it.
        #expect(VoiceSettings.read(["ru"]) == [.en, .uk] && VoiceSettings.read(["uk", "ru"]) == [.uk])
    }

    /// Send after a pause off: a pause sends nothing, it listens until you stop it.
    @Test func withoutSendAfterAPauseItKeepsListening() async {
        let v = VoiceSettings(defaults: scratchDefaults("hw-voice-\(UUID().uuidString)"))
        v.sendAfterPause = false
        let (a, h, b) = make(voice: v)
        a.speak()
        await say(h, #"{"event":"listening"}"#, #"{"event":"text","done":"What ran today?","open":""}"#, #"{"event":"turn"}"#)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(h.stops == 0 && a.voice.state == .listening)
        a.speak()
        await say(h, #"{"event":"final","text":"What ran today?"}"#)
        #expect(h.stops == 1 && a.draft == "What ran today?" && b.got.isEmpty && !a.voice.on)
    }

    /// Off takes the microphone away, and stops one that listens.
    @Test func turningVoiceOffStopsListening() async {
        let v = VoiceSettings(defaults: scratchDefaults("hw-voice-\(UUID().uuidString)"))
        let (a, h, _) = make(voice: v)
        a.speak()
        await say(h, #"{"event":"listening"}"#)
        v.enabled = false
        await until { !a.voice.on }
        #expect(!a.voice.available && h.kills == 1 && !a.voice.on)
    }
}
