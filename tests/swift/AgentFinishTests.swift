import Foundation
import Testing
@testable import Hostwatch

/// An agent finished what you asked: read from the end of its transcript, said once, and only when it is news.
@MainActor @Suite struct AgentFinishes {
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
        #expect(AgentFinish.finished(from: .init(start: time("10:00:00")), to: stopped!, now: time("10:06:05")) == nil)
        let entries = AgentTranscript.parse(Data((asked + ask("10:06:00", "[Request interrupted by user]")).utf8))
        #expect(entries.filter { $0.kind == .prompt }.count == 1)
        #expect(AgentTrace.live(entries: entries) == .waiting(since: entries.last!.ts))
    }

    @Test func onlyALongTurnThatJustEndedIsNews() {
        let start = time("10:00:00"), end = time("10:14:00"), running = AgentBrief.Turn(start: start), over = AgentBrief.Turn(start: start, end: end)
        let soon = end.addingTimeInterval(9)
        #expect(AgentFinish.finished(from: running, to: over, now: soon)?.end == end)
        #expect(AgentFinish.finished(from: nil, to: over, now: soon) == nil)                                  // found so at launch
        #expect(AgentFinish.finished(from: over, to: over, now: soon) == nil)                                 // said already
        #expect(AgentFinish.finished(from: running, to: over, now: end.addingTimeInterval(600)) == nil)       // the Mac slept
        #expect(AgentFinish.finished(from: running, to: .init(start: start, end: start.addingTimeInterval(60)), now: start.addingTimeInterval(65)) == nil)
    }

    /// The part that is read may begin after your prompt: known from before, its time stands. A new turn's doesn't.
    @Test func aLongTurnKeepsItsStart() throws {
        _ = TestEnv.ready
        let s = AgentSessions(fileURL: nil)
        let session = AgentSession(id: 7, agent: .claude, started: time("09:00:00"), lastSeen: time("10:00:00"), pids: [7])
        var said: [AgentBrief.Turn] = []
        s.onTurn = { _, _, now in said.append(now) }
        s.learn(.init(start: time("10:00:00")), of: session)
        s.learn(.init(), of: session)                                                                         // still running: nothing new
        s.learn(.init(end: time("10:14:00")), of: session)
        #expect(said.count == 2 && s.turns[7] == .init(start: time("10:00:00"), end: time("10:14:00")))
        s.learn(.init(end: time("10:40:00")), of: session)                                                    // another turn, its prompt unseen
        #expect(s.turns[7]?.start == nil)
    }

    @Test func theNoticeCountsThisTurnOnly() {
        let start = time("10:00:00"), from = start.timeIntervalSince1970
        var s = AgentSession(id: 7, agent: .claude, started: time("09:00:00"), lastSeen: start, project: "app", pids: [7])
        func finding(_ id: String, _ last: Double) -> AgentFinding {
            AgentFinding(id: id, kind: .outside, reason: "", what: "", program: "", first: 0, last: last)
        }
        func change(_ path: String, _ state: AgentChange.State) -> AgentChange {
            AgentChange(write: AgentWrite(path: path, last: from + 1, program: "node"), state: state, outside: false)
        }
        s.findings = [finding("a", from - 60), finding("b", from + 60)]
        let run = AgentFinish.run(s, start: start, end: time("10:14:00"),
                                  changes: [change("/p/a", .edited), change("/p/b", .created), change("/p/o", .ignored), change("/p/c", .same)], stories: [])
        #expect(run.words == "Done in 14 min: 2 files changed, 1 thing needs a look.")
        s.findings = nil
        #expect(AgentFinish.run(s, start: start, end: time("10:14:00"), changes: [], stories: []).words == "Done in 14 min: no files changed, nothing unusual.")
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
