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

    @Test func aScriptKeepsAllItsLinesBesideItsFirst() {
        let lines = [
            line(["type": "assistant", "uuid": "a1", "timestamp": time(clock), "message": ["role": "assistant", "content": [
                ["type": "tool_use", "id": "t1", "name": "Bash",
                 "input": ["command": "python3 - <<'EOF'\nimport os\nprint(os.getcwd())\nEOF", "description": "Where"]],
                ["type": "tool_use", "id": "t2", "name": "Bash", "input": ["command": "ls -la"]],
            ]]]),
        ]
        let entries = AgentTranscript.parse(Data((lines.joined(separator: "\n") + "\n").utf8))
        #expect(entries[0].target == "python3 - <<'EOF'")
        #expect(entries[0].full.contains("print(os.getcwd())"))
        #expect(entries[1].full.isEmpty)
    }

    @Test func theAgentsOwnWorkBesideACallStaysOutOfIt() {
        let events = [
            e(.exec, pid: 200, ppid: agent, name: "zsh", args: "/bin/zsh -c swift test --filter Foo", at: clock + 2),
            e(.exec, pid: 210, ppid: agent, name: "security", args: "/usr/bin/security find-generic-password -s x", at: clock + 3),
            e(.exec, pid: 211, ppid: agent, name: "git", args: "/usr/bin/git -c core.quotepath=false status", at: clock + 4),
        ]
        let turns = AgentTrace.build(AgentTranscript.parse(transcript), events: events, agentPid: agent, project: "/repo",
                                     now: clock + 60)
        #expect(turns[0].steps.first { $0.entry.tool == "Bash" }?.seen.map(\.pid) == [200])
        #expect(turns[0].unexplained.map(\.pid) == [210, 211])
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

    /// A step of reply `m` (empty: a transcript without reply ids).
    private func part(_ id: String, _ kind: TranscriptEntry.Kind, _ m: String, tool: String = "", target: String = "",
                      text: String = "", side: Bool = false, at: Double = 0, end: Double? = nil, ends: Bool = false) -> TraceStep {
        var s = step(id, kind, tool: tool, target: target, text: text)
        s.entry.message = m; s.entry.sidechain = side; s.entry.endsTurn = ends
        s.entry.ts = clock + at; s.entry.end = end.map { clock + $0 }
        return s
    }

    @Test func callsAreTheChildrenOfTheReplyThatMadeThem() {
        let turn = TraceTurn(prompt: nil, steps: [
            part("a", .thinking, "m1", text: "Look first"),
            part("b", .tool, "m1", tool: "Read", target: "/repo/a"),
            part("c", .tool, "m1", tool: "Grep", target: "TODO"),
            part("d", .said, "m2", text: "Now the fix."),
            part("e", .tool, "m2", tool: "Edit", target: "/repo/a"),
            part("f", .tool, "m3", tool: "Agent", target: "Review", at: 10, end: 30),
            part("g", .tool, "s1", tool: "Read", target: "/repo/b", side: true, at: 12),
            part("h", .tool, "m4", tool: "Bash", target: "swift build", at: 31),
            part("i", .said, "m5", text: "Done, the build passes.", at: 40, ends: true),
        ], start: clock, end: clock + 40)
        let replies = AgentTrace.replies(turn)
        #expect(replies.map(\.id) == ["m1", "m2", "m3", "m4", "m5"])
        #expect(replies[0].calls.map(\.id) == ["b", "c"] && replies[0].thinking.map(\.id) == ["a"])
        #expect(replies[2].calls[0].childCalls.map(\.id) == ["g"])          // the subagent's read, under its call
        #expect(AgentTrace.closing(replies)?.id == "m5")
        // Without reply ids: reasoning and text start a reply, calls join it.
        let old = TraceTurn(prompt: nil, steps: [part("a", .thinking, ""), part("b", .tool, "", tool: "Read"),
                                                 part("c", .said, ""), part("d", .tool, "", tool: "Edit")], start: clock, end: clock)
        #expect(AgentTrace.replies(old).map { $0.calls.map(\.id) } == [["b"], ["d"]])
    }

    @Test func aClickOnTheTimelineLandsOnTheCallThatCausedIt() {
        let run1 = e(.exec, pid: 20, ppid: 10, name: "sh", args: "deploy.sh", at: clock + 2)
        let run2 = e(.exec, pid: 21, ppid: 10, name: "sh", args: "deploy.sh", at: clock + 20)
        let sub = e(.file, pid: 22, ppid: 10, name: "cat", target: "/repo/b", at: clock + 13)
        let loose = e(.net, pid: 10, ppid: 1, name: "claude", target: "1.2.3.4:443", at: clock + 5)
        var first = part("a", .tool, "m1", tool: "Bash", target: "./deploy.sh", at: 1, end: 3)
        first.seen = [run1]
        var agent = part("f", .tool, "m2", tool: "Agent", target: "Review", at: 10, end: 30)
        agent.seen = []
        var inside = part("g", .tool, "s1", tool: "Bash", target: "cat b", side: true, at: 12)
        inside.seen = [sub]
        var again = part("h", .tool, "m3", tool: "Bash", target: "./deploy.sh", at: 19, end: 21)
        again.seen = [run2]
        var one = TraceTurn(prompt: nil, steps: [first], start: clock, end: clock + 5)
        one.unexplained = [loose]
        let two = TraceTurn(prompt: nil, steps: [agent, inside, again], start: clock + 9, end: clock + 31)
        let turns = [one, two]
        // A script run twice: its last run.
        #expect(AgentTrace.spot(of: [run1, run2], in: turns) == TraceSpot(turn: two.id, call: "h"))
        #expect(AgentTrace.spot(of: [run1], in: turns) == TraceSpot(turn: one.id, call: "a"))
        // A subagent's call: its subagent opens on the way.
        #expect(AgentTrace.spot(of: [sub], in: turns) == TraceSpot(turn: two.id, call: "g", parent: "f"))
        // No call caused it: with what no call explains.
        #expect(AgentTrace.spot(of: [loose], in: turns) == TraceSpot(turn: one.id))
        // Not in the trace at all: the prompt running then.
        #expect(AgentTrace.spot(of: [e(.exec, pid: 30, ppid: 10, name: "ls", at: clock + 25)], in: turns) == TraceSpot(turn: two.id))
    }

    @Test func theGistSaysWhatChanged() {
        let turn = TraceTurn(prompt: nil, steps: [
            step("d", .tool, tool: "Edit", target: "/repo/a"),
            step("f", .tool, tool: "Bash", target: "swift build"),
            step("g", .said, text: "Done, the build passes."),
        ], start: clock, end: clock + 10)
        #expect(AgentTrace.outcome(turn)?.text == "Done, the build passes.")
        let gist = AgentTrace.gist(turn)
        #expect(gist.changed == ["/repo/a"])
        #expect(gist.commands == 1)
    }

    @Test func aCallReadsInWordsFirst() {
        let bash = step("a", .tool, tool: "Bash", target: "grep -n tip App/TipJar.swift", text: "find the support card").entry
        #expect(AgentTraceTitles.heading(bash) == ("Find the support card", "grep -n tip App/TipJar.swift"))
        let edit = step("b", .tool, tool: "Edit", target: home + "/src/app/TipJar.swift").entry
        #expect(AgentTraceTitles.heading(edit) == ("Edited TipJar.swift", "~/src/app"))
        let bare = step("c", .tool, tool: "Bash", target: "ls").entry
        #expect(AgentTraceTitles.heading(bare) == ("Ran a command", "ls"))
        #expect(railTime(12) == "+0:12" && railTime(100) == "+1:40" && railTime(3725) == "+62:05")
    }

    @Test func aSummaryCardSaysItInChips() {
        let g = AgentTrace.Gist(changed: ["/r/a.swift", "/r/b.swift", "/r/c.swift"], commands: 12, connections: 1, failed: 1)
        let chips = AgentTrace.chips(g, flags: 2)
        #expect(chips.map(\.text) == ["2 worth a look", "3 files changed", "12 commands", "1 connection", "1 failed"])
        #expect(chips.filter(\.warns).map(\.text) == ["2 worth a look"])      // only what needs a look has colour
        #expect(AgentTrace.chips(AgentTrace.Gist(changed: ["/r/a"]), flags: 0).map(\.text) == ["1 file changed"])
        #expect(AgentTrace.chips(AgentTrace.Gist(), flags: 0).isEmpty)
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
        let replies = AgentTrace.replies(turn)
        #expect(replies.map(\.id) == ["m1", "m2"] && replies.map { $0.tokens?.output } == [500, 500])
        #expect(AgentTrace.tokens(turn).output == 1_000)
        #expect(AgentTrace.live(turn) == .waiting(since: clock + 6))
        #expect(AgentTrace.live(entries: entries) == .waiting(since: clock + 6))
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
        #expect(AgentTrace.live(entries: [call]) == .thinking(since: clock + 4))
        #expect(AgentTrace.live(entries: []) == nil)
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

/// Summary folds every prompt, Detail opens the newest and those worth a look. Switching resets only the session on
/// screen.
@MainActor @Suite struct TraceFoldTests {
    private func turn(_ id: String) -> TraceTurn {
        TraceTurn(prompt: TranscriptEntry(id: id, kind: .prompt, ts: 0), start: 0, end: 0)
    }

    @Test func summaryFoldsAndDetailOpens() {
        let state = AgentsState()
        state.summary = true
        let a = [turn("a1"), turn("a2")], b = [turn("b1"), turn("b2")]
        #expect(!state.isOpen(a[1], newest: true))                          // Summary: even the newest is a card
        state.toggleTurn(a[0], newest: false)
        state.toggleTurn(b[0], newest: false)
        #expect(state.isOpen(a[0], newest: false))                          // a click opens one
        state.setSummary(false, turns: a)
        #expect(state.isOpen(a[1], newest: true) && !state.isOpen(a[0], newest: false))
        #expect(state.isOpen(b[0], newest: false))                          // the other session keeps what you opened
        state.summary = true
    }

    @Test func aSessionIsWorkingOrIdle() {
        let now = Date()
        var s = AgentSession(id: 1, agent: .claude, started: now.addingTimeInterval(-600), lastSeen: now, pids: [1])
        s.lastWork = now.addingTimeInterval(-5)
        #expect(s.activity(now: now) == .working)
        s.lastWork = now.addingTimeInterval(-300)
        #expect(s.activity(now: now) == .idle(since: now.addingTimeInterval(-300)))
        #expect(ActivityBadge.short(s.activity(now: now), now: now) == "Idle 5 min")
        s.ended = now
        #expect(s.activity(now: now) == .ended)
    }
}


/// Show picks which of what the Mac saw a call lists: one kind alone, never none.
@MainActor @Suite struct TraceKindsTests {
    @Test func oneKindAloneNeverNone() {
        let state = AgentsState()
        state.showKind(.exec).wrappedValue = false
        state.showKind(.net).wrappedValue = false
        #expect(state.seenKinds == [.file])
        state.showKind(.file).wrappedValue = false
        #expect(state.seenKinds == [.file])
        state.showKind(.net).wrappedValue = true
        #expect(state.seenKinds == [.file, .net])
    }
}
