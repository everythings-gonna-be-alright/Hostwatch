import Foundation
import Testing
@testable import Hostwatch

/// Events ▸ Agents ▸ Plain Words: commands asked of the AI in numbered lines, answers read back, the agent's own
/// words first.
@Suite struct CommandWordsTests {
    @Test func theQuestionNumbersTheCommandsAndMasksSecrets() {
        let q = CommandWords.prompt(["ls -la", "curl -H 'Authorization: Bearer ghp_abcdefghijklmnopqrstuvwxyz0123456789' x"])
        #expect(q.hasPrefix("1: ls -la\n2: curl"))
        #expect(!q.contains("ghp_"))
    }

    @Test func answersGoBackToTheirCommands() {
        let asked = ["ls -la", "git status", "swift build"]
        let words = CommandWords.parse("1: Lists the files here\n**2.** Shows what changed\n7: nothing asked\nSure!", for: asked)
        #expect(words == ["ls -la": "Lists the files here", "git status": "Shows what changed"])
    }

    @Test func theAgentsOwnWordsComeFirst() {
        let said = ["swift test --filter Foo": "Run the tests"]
        #expect(CommandWords.lookup("swift test --filter Foo", said: said, made: ["swift test --filter Foo": "AI"])?.byAI == false)
        #expect(CommandWords.lookup("swift test", said: said, made: [:])?.text == "Run the tests")
        #expect(CommandWords.lookup("ls", said: [:], made: ["ls": "Lists files"])?.byAI == true)
        #expect(CommandWords.lookup("pwd", said: said, made: [:]) == nil)
    }

    @Test func theTranscriptSaysWhatEachCommandWasFor() {
        let e = TranscriptEntry(id: "t", kind: .tool, ts: 0, text: "Build it", tool: "Bash", target: "swift build")
        #expect(CommandWords.said([e]) == ["swift build": "Build it"])
    }
}
