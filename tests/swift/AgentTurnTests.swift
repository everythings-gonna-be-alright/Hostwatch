import Foundation
import Testing
@testable import Hostwatch

/// Whether an agent works or waits for you, read from the end of its transcript.
@MainActor @Suite struct AgentTurns {
    func line(_ type: String, _ at: String, _ message: String, _ more: String = "") -> String {
        #"{"type":"\#(type)","uuid":"\#(UUID())","timestamp":"2026-12-10T\#(at).000Z"\#(more),"message":\#(message)}"# + "\n"
    }
    func ask(_ at: String, _ text: String = "Fix it") -> String { line("user", at, #"{"content":"\#(text)"}"#) }
    func call(_ at: String) -> String {
        line("assistant", at, #"{"id":"m\#(at)","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t\#(at)","name":"Bash","input":{"command":"ls"}}]}"#)
    }
    func result(_ at: String, of: String, more: String = "") -> String {
        line("user", at, #"{"content":[{"type":"tool_result","tool_use_id":"t\#(of)","content":"ok"}]}"#, more)
    }
    func done(_ at: String, more: String = "") -> String {
        line("assistant", at, #"{"id":"m\#(at)","stop_reason":"end_turn","content":[{"type":"text","text":"Done"}]}"#, more)
    }
    func time(_ at: String) -> Date { ISO8601DateFormatter().date(from: "2026-12-10T\(at)Z")! }
    func turn(_ text: String) -> AgentBrief.Turn? { AgentSessions.turn(in: Data(text.utf8)) }

    @Test func theEndOfATranscriptSaysWhetherItIsDone() {
        let asked = ask("10:00:00") + call("10:00:05")
        #expect(turn(asked) == .init(start: time("10:00:00")))
        #expect(turn(asked + result("10:00:09", of: "10:00:05")) == .init(start: time("10:00:00")))
        let finished = asked + result("10:00:09", of: "10:00:05") + done("10:14:00")
        #expect(turn(finished) == .init(start: time("10:00:00"), end: time("10:14:00")))
        #expect(turn(finished + ask("10:20:00", "And now?")) == .init(start: time("10:20:00")))
        #expect(turn("") == nil)
    }

    /// Both readers agree: the trace's, which reads it all, and this one.
    @Test func itAgreesWithTheTrace() {
        for text in [ask("10:00:00"), ask("10:00:00") + call("10:00:05"), ask("10:00:00") + call("10:00:05") + result("10:00:09", of: "10:00:05"),
                     ask("10:00:00") + done("10:14:00"), ask("10:00:00") + call("10:00:05") + ask("10:01:00", "[Request interrupted by user for tool use]")] {
            let whole = AgentBrief.turn(AgentTranscript.parse(Data(text.utf8)))
            #expect(turn(text)?.end == nil ? whole?.end == nil : whole?.end != nil)
            #expect(turn(text)?.stopped == whole?.stopped)
        }
    }

    /// A subagent's end isn't the agent's, and what you stopped isn't done.
    @Test func aSubagentOrEscIsNotAFinish() {
        let asked = ask("10:00:00") + call("10:00:05")
        #expect(turn(asked + done("10:05:00", more: #","isSidechain":true"#))?.end == nil)
        let stopped = turn(asked + ask("10:06:00", "[Request interrupted by user]"))
        #expect(stopped?.stopped == true && stopped?.end != nil)
        let entries = AgentTranscript.parse(Data((asked + ask("10:06:00", "[Request interrupted by user]")).utf8))
        #expect(entries.filter { $0.kind == .prompt }.count == 1)
        #expect(AgentTrace.live(entries: entries) == .waiting(since: entries.last!.ts))
    }

    /// The part that is read may begin after your prompt: known from before, its time stands. A new turn's doesn't.
    @Test func aLongTurnKeepsItsStart() throws {
        _ = TestEnv.ready
        let s = AgentSessions(fileURL: nil)
        let session = AgentSession(id: 7, agent: .claude, started: time("09:00:00"), lastSeen: time("10:00:00"), pids: [7])
        #expect(s.learn(.init(start: time("10:00:00")), of: session))
        #expect(!s.learn(.init(), of: session))                                                               // still running: nothing new
        #expect(s.learn(.init(end: time("10:14:00")), of: session))
        #expect(s.turns[7] == .init(start: time("10:00:00"), end: time("10:14:00")))
        s.learn(.init(end: time("10:40:00")), of: session)                                                    // another turn, its prompt unseen
        #expect(s.turns[7]?.start == nil)
    }

    @Test func theMenuBarLineSaysWhoWaits() {
        let now = time("10:17:00")
        var s = AgentSession(id: 7, agent: .claude, started: time("09:00:00"), lastSeen: now, project: "app", pids: [7])
        s.title = String(repeating: "long title ", count: 8)
        s.findings = [AgentFinding(id: "a", kind: .outside, reason: "", what: "", program: "", first: 0, last: 0)]
        let m = AgentBrief.menu(s, AgentBrief.doing(s, turn: .init(start: time("10:00:00"), end: time("10:14:00")), now: now), now: now)
        #expect(m.title.count <= 48 && m.title.hasSuffix("…"))
        #expect(m.subtitle == "Done in 14 min, waiting for you for 3 min · app · 1 thing needs a look")
    }
}
