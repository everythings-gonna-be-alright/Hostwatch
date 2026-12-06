import Foundation
import Testing
@testable import Hostwatch

/// Events ▸ Agents ▸ Trace: a transcript read into prompts, reasoning and tool calls, and each call joined to what the
/// Mac saw for it.
@Suite struct AgentTraceTests {
    let agent = 100
    let clock = 1_800_000_000.0

    private func time(_ t: Double) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: Date(timeIntervalSince1970: t))
    }

    private func line(_ obj: [String: Any]) -> String {
        String(data: try! JSONSerialization.data(withJSONObject: obj), encoding: .utf8)!
    }

    private var transcript: Data {
        let lines = [
            line(["type": "custom-title", "customTitle": "Fix the build"]),
            line(["type": "user", "uuid": "u1", "timestamp": time(clock),
                  "message": ["role": "user", "content": [["type": "text", "text": "Run the tests please"]]]]),
            line(["type": "user", "uuid": "u0", "isMeta": true, "timestamp": time(clock),
                  "message": ["role": "user", "content": "<system-reminder>ignore</system-reminder>"]]),
            line(["type": "assistant", "uuid": "a1", "timestamp": time(clock + 1), "message": ["role": "assistant", "content": [
                ["type": "thinking", "thinking": "I should run swift test."],
                ["type": "text", "text": "Running the tests."],
                ["type": "tool_use", "id": "t1", "name": "Bash",
                 "input": ["command": "swift test --filter Foo", "description": "Run the tests"]],
            ]]]),
            line(["type": "user", "uuid": "r1", "timestamp": time(clock + 9), "message": ["role": "user", "content": [
                ["type": "tool_result", "tool_use_id": "t1", "is_error": true, "content": "1 test failed, token=ghp_abcdefghijklmnopqrstuvwxyz0123456789"],
            ]]]),
            line(["type": "assistant", "uuid": "a2", "timestamp": time(clock + 10), "message": ["role": "assistant", "content": [
                ["type": "tool_use", "id": "t2", "name": "Read", "input": ["file_path": "/repo/Foo.swift"]],
            ]]]),
            line(["type": "user", "uuid": "r2", "timestamp": time(clock + 11), "message": ["role": "user", "content": [
                ["type": "tool_result", "tool_use_id": "t2", "content": "import Foo"],
            ]]]),
        ]
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    private func e(_ kind: EventKind, pid: Int, ppid: Int, name: String, target: String = "", args: String = "",
                   extra: String = "", at: Double) -> ActivityEvent {
        var ev = ActivityEvent(kind: kind, time: "", pid: pid, ppid: ppid, name: name, proc: "/bin/\(name)", target: target,
                               extra: extra, parent: "", args: args)
        ev.ts = at
        return ev
    }

    @Test func aTranscriptReadsAsPromptsReasoningRepliesAndCalls() {
        let entries = AgentTranscript.parse(transcript)
        #expect(entries.map(\.kind) == [.prompt, .thinking, .said, .tool, .tool])
        let bash = entries[3]
        #expect(bash.target == "swift test --filter Foo")
        #expect(bash.text == "Run the tests")
        #expect(bash.end == clock + 9)
        #expect(bash.failed)
        #expect(!bash.result.contains("ghp_"))
    }

    @Test func linesReadInPiecesGiveTheSameEntries() {
        let all = transcript
        let cut = all.firstIndex(of: 0x0A).map { all.index(after: $0) }!
        let mid = all[cut...].firstIndex(of: 0x0A).map { all.index(after: $0) }!
        var entries: [TranscriptEntry] = []
        AgentTranscript.apply(Data(all[..<mid]), to: &entries)
        AgentTranscript.apply(Data(all[mid...]), to: &entries)
        #expect(entries.map(\.kind) == AgentTranscript.parse(all).map(\.kind))
        #expect(entries.first { $0.id == "t1" }?.end == clock + 9)
    }

    @Test func aCommandBelongsToTheCallThatRanIt() {
        let events = [
            e(.exec, pid: 200, ppid: agent, name: "zsh", args: "/bin/zsh -c swift test --filter Foo", at: clock + 2),
            e(.exec, pid: 201, ppid: 200, name: "swift-build", args: "/usr/bin/swift-build", at: clock + 3),
            e(.file, pid: 201, ppid: 200, name: "swift-build", target: "/repo/.build/x.o", extra: "w", at: clock + 4),
            e(.file, pid: agent, ppid: 1, name: "claude", target: "/repo/Foo.swift", extra: "r", at: clock + 10.5),
            e(.exec, pid: 300, ppid: agent, name: "curl", args: "/usr/bin/curl https://example.com", at: clock + 30),
        ]
        let turns = AgentTrace.build(AgentTranscript.parse(transcript), events: events, agentPid: agent, project: "/repo",
                                     now: clock + 60)
        #expect(turns.count == 1)
        let bash = turns[0].steps.first { $0.entry.tool == "Bash" }
        #expect(bash?.seen.map(\.pid) == [200, 201, 201])
        #expect(turns[0].steps.first { $0.entry.tool == "Read" }?.seen.count == 1)
        #expect(turns[0].unexplained.map(\.pid) == [300])
    }

    @Test func theBestWordsWinBetweenCallsRunningTogether() {
        let a = TranscriptEntry(id: "a", kind: .tool, ts: 0, tool: "Bash", target: "git status")
        let b = TranscriptEntry(id: "b", kind: .tool, ts: 0, tool: "Bash", target: "ls -la")
        #expect(AgentTrace.match("git status", a) > AgentTrace.match("git status", b))
        #expect(AgentTrace.match("rg -n foo", TranscriptEntry(id: "g", kind: .tool, ts: 0, tool: "Grep", target: "TODO")) == 1)
    }

    private func step(_ id: String, _ kind: TranscriptEntry.Kind, tool: String = "", target: String = "",
                      text: String = "", seen: [ActivityEvent] = []) -> TraceStep {
        var entry = TranscriptEntry(id: id, kind: kind, ts: clock)
        entry.tool = tool; entry.target = target; entry.text = text
        return TraceStep(entry: entry, seen: seen)
    }

    @Test func lookingIsRoutineAndChangingIsKey() {
        #expect(AgentTrace.looksOnly("git status && ls -la 2>/dev/null | head -20"))
        #expect(AgentTrace.looksOnly("cd /repo && grep -rn TODO src"))
        #expect(!AgentTrace.looksOnly("cat a > b"))
        #expect(!AgentTrace.looksOnly("git commit -m x"))
        #expect(!AgentTrace.looksOnly("sed -i '' s/a/b/ f"))
        #expect(AgentTrace.weight(step("1", .tool, tool: "Read", target: "/repo/a")) == .routine)
        #expect(AgentTrace.weight(step("2", .tool, tool: "Edit", target: "/repo/a")) == .key)
        #expect(AgentTrace.weight(step("3", .tool, tool: "Bash", target: "ls")) == .routine)
        #expect(AgentTrace.weight(step("4", .tool, tool: "Bash", target: "swift build")) == .key)
        let wrote = e(.file, pid: 200, ppid: agent, name: "ls", target: "/repo/x", extra: "w", at: clock)
        #expect(AgentTrace.weight(step("5", .tool, tool: "Bash", target: "ls", seen: [wrote])) == .key)
        #expect(AgentTrace.weight(step("6", .thinking, text: "hmm")) == .routine)
    }

    @Test func routineRunsFoldAndTheLastReplyIsTheOutcome() {
        let turn = TraceTurn(prompt: nil, steps: [
            step("a", .thinking, text: "Look first"),
            step("b", .tool, tool: "Read", target: "/repo/a"),
            step("c", .tool, tool: "Grep", target: "TODO"),
            step("d", .tool, tool: "Edit", target: "/repo/a"),
            step("e", .tool, tool: "Read", target: "/repo/b"),
            step("f", .tool, tool: "Bash", target: "swift build"),
            step("g", .said, text: "Done, the build passes."),
        ], start: clock, end: clock + 10)
        let focus = AgentTrace.focus(turn)
        #expect(focus.map(\.id) == ["run|a", "d", "run|e", "f"])
        if case .folded(let run) = focus[0] { #expect(AgentTrace.describe(run) == "1 read, 1 search, 1 thought") }
        #expect(AgentTrace.outcome(turn)?.text == "Done, the build passes.")
        let gist = AgentTrace.gist(turn)
        #expect(gist.changed == ["/repo/a"])
        #expect(gist.commands == 1)
    }

    /// One reply per line part, as Claude Code writes it: each part repeats the reply's usage.
    private func reply(_ id: String, at t: Double, _ parts: [[String: Any]], stop: String) -> String {
        line(["type": "assistant", "uuid": UUID().uuidString, "timestamp": time(t), "message": [
            "id": id, "role": "assistant", "stop_reason": stop, "content": parts,
            "usage": ["input_tokens": 2, "cache_creation_input_tokens": 1_000, "cache_read_input_tokens": 100_000, "output_tokens": 500],
        ] as [String: Any]])
    }

    @Test func eachReplysTokensCountOnceOnItsLastStep() {
        let text = [
            line(["type": "user", "uuid": "p", "timestamp": time(clock), "message": ["role": "user", "content": "Build it"]]),
            reply("m1", at: clock + 1, [["type": "thinking", "thinking": "Let me build."]], stop: "tool_use"),
            reply("m1", at: clock + 1, [["type": "tool_use", "id": "t1", "name": "Bash", "input": ["command": "swift build"]]], stop: "tool_use"),
            line(["type": "user", "uuid": "r", "timestamp": time(clock + 5), "message": ["role": "user", "content": [
                ["type": "tool_result", "tool_use_id": "t1", "content": "ok"]]]]),
            reply("m2", at: clock + 6, [["type": "text", "text": "Built."]], stop: "end_turn"),
        ].joined(separator: "\n") + "\n"
        let entries = AgentTranscript.parse(Data(text.utf8))
        #expect(entries.map(\.message) == ["", "m1", "m1", "m2"])
        let total = AgentTranscript.usage(entries)
        #expect(total.output == 1_000 && total.cacheRead == 200_000 && total.context == 202_004)
        let turn = AgentTrace.build(entries, events: [], agentPid: agent, project: "/repo")[0]
        let billed = AgentTrace.billed(turn)
        #expect(Set(billed.keys) == ["t1", entries[3].id])                  // the call carries m1, not its reasoning
        #expect(AgentTrace.tokens(turn).output == 1_000)
        #expect(AgentTrace.live(turn) == .waiting(since: clock + 6))
        // Reasoning hidden: still on the call. Reasoning shown alone: on it.
        #expect(AgentTrace.lastShown(billed, in: turn, shown: ["t1"]).keys.contains("t1"))
    }

    @Test func aRunningSessionIsWorkingOrWaiting() {
        var prompt = TranscriptEntry(id: "p", kind: .prompt, ts: clock)
        prompt.text = "Go"
        var turn = TraceTurn(prompt: prompt, start: clock, end: clock)
        #expect(AgentTrace.live(turn) == .thinking(since: clock))
        var call = TranscriptEntry(id: "t", kind: .tool, ts: clock + 2)
        call.tool = "Bash"
        turn.steps = [TraceStep(entry: call)]
        #expect(AgentTrace.live(turn) == .running(call))
        call.end = clock + 4
        turn.steps = [TraceStep(entry: call)]
        #expect(AgentTrace.live(turn) == .thinking(since: clock + 4))       // the model reads the result
        #expect(LiveChip.ticking(75.6) == "1 min 15 s")
    }

    @Test func searchKeepsTheMatchingSteps() {
        let turns = AgentTrace.build(AgentTranscript.parse(transcript), events: [], agentPid: agent, project: "", now: clock + 60)
        let found = AgentTrace.filter(turns, "Foo.swift")
        #expect(found.first?.steps.map(\.entry.tool) == ["Read"])
    }
}

extension AgentTraceTests {
    @Test func askAIReadsWhatTheAgentSaidItDid() {
        var s = AgentSession(id: agent, agent: .claude, started: Date(timeIntervalSince1970: clock), lastSeen: Date(timeIntervalSince1970: clock), pids: [agent])
        s.cwd = "/repo"
        let entries = AgentTranscript.parse(transcript)
        let turns = AgentTrace.build(entries, events: [], agentPid: agent, project: "/repo", now: clock + 60)
        let text = AgentEvidence.gather(session: s, events: [], tree: [], turns: turns)
        #expect(text.contains("## What the agent said it did"))
        #expect(text.contains("- Bash: swift test --filter Foo  (Run the tests)  [failed]"))
        #expect(text.contains("prompt: Run the tests please"))
    }
}

/// A transcript longer than the reader's window is read from its end: the last prompts, not the whole file.
@MainActor @Suite struct TranscriptReaderTests {
    @Test func aHugeTranscriptIsReadFromItsEnd() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hw-huge-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        func prompt(_ text: String) -> String {
            "{\"type\":\"user\",\"uuid\":\"\(UUID().uuidString)\",\"timestamp\":\"2026-12-06T10:00:00.000Z\","
                + "\"message\":{\"role\":\"user\",\"content\":\"\(text)\"}}\n"
        }
        let filler = "{\"type\":\"progress\",\"data\":\"" + String(repeating: "x", count: 4_000) + "\"}\n"
        var text = prompt("The first prompt")
        text += String(repeating: filler, count: Int(TranscriptReader.window) / filler.utf8.count + 50)
        text += prompt("The last prompt")
        try Data(text.utf8).write(to: url)

        let reader = TranscriptReader()
        reader.follow(url.path, live: false)
        for _ in 0..<200 where reader.revision < 2 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(reader.skipped)
        #expect(reader.entries.map(\.text) == ["The last prompt"])
    }
}
