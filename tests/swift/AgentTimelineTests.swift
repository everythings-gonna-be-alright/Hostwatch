import Foundation
import Testing
@testable import Hostwatch

/// Events ▸ Agents ▸ Timeline: a lane per command, repeats as runs on one lane, calls as marks, folded lanes summing up.
@Suite struct AgentTimelineTests {
    let agent = 100
    let clock = 1_800_000_000.0

    private func e(_ kind: EventKind, pid: Int, ppid: Int, name: String, target: String = "", args: String = "",
                   extra: String = "", host: String = "", at: Double) -> ActivityEvent {
        var ev = ActivityEvent(kind: kind, time: "", pid: pid, ppid: ppid, name: name, proc: "/bin/\(name)", target: target,
                               extra: extra, parent: "", host: host, args: args)
        ev.ts = at
        return ev
    }

    @Test func aPromptRunsToTheNext() {
        let entries = [
            TranscriptEntry(id: "b", kind: .prompt, ts: clock + 100, text: "Then this"),
            TranscriptEntry(id: "t", kind: .thinking, ts: clock + 5),
            TranscriptEntry(id: "a", kind: .prompt, ts: clock, text: "First"),
        ]
        let spans = AgentTimeline.promptSpans(entries)
        #expect(spans.map(\.id) == ["a", "b"])
        #expect(spans[0].end == clock + 100 && spans[1].end == nil)
        // Its stretch with a little room, the latest to now, a quick one never under 20 s.
        let w = AgentTimeline.window(spans[0], now: clock + 500)
        #expect(w.lowerBound == clock - 3 && w.upperBound == clock + 103)
        #expect(AgentTimeline.window(spans[1], now: clock + 300).upperBound == clock + 306)
        #expect(AgentTimeline.window(AgentTimeline.PromptSpan(id: "q", text: "", start: clock, end: clock + 2), now: clock)
            .upperBound > clock + 20)
    }

    private var sample: [ActivityEvent] {
        let t = clock
        return [
            e(.exec, pid: 200, ppid: agent, name: "git", args: "/usr/bin/git status", at: t),
            e(.file, pid: 200, ppid: agent, name: "git", target: "/repo/.git/index", extra: "r", at: t + 2),
            e(.file, pid: 200, ppid: agent, name: "git", target: "/repo/.git/HEAD", extra: "r", at: t + 5),
            e(.exec, pid: 300, ppid: agent, name: "ls", args: "/bin/ls -la", at: t + 10),
            e(.exec, pid: 301, ppid: agent, name: "ls", args: "/bin/ls -la", at: t + 20),
            e(.file, pid: agent, ppid: 1, name: "claude", target: "/repo/src/a.swift", extra: "w", at: t + 30),
            e(.net, pid: agent, ppid: 1, name: "claude", target: "160.79.104.10:443", host: "api.anthropic.com", at: t + 40),
        ]
    }

    @Test func aCommandIsALaneAndItsRepeatsAreRuns() {
        let lanes = AgentTimeline.build(sample, agentPid: agent)
        let ls = lanes.first { $0.title == "ls -la" }
        #expect(ls?.runs == 2)
        #expect(ls?.spans.map(\.start) == [clock + 10, clock + 20])
    }

    @Test func aRunLastsUntilTheLastThingItDid() {
        let git = AgentTimeline.build(sample, agentPid: agent).first { $0.title == "git status" }
        #expect(git?.spans.first?.end == clock + 5)
        #expect(git?.children.first?.kind == .folder)
        #expect(git?.allMarks.count == 2)
    }

    @Test func theAgentsOwnCallsHaveTheirLanesAndTheNewestStartIsOnTop() {
        let lanes = AgentTimeline.build(sample, agentPid: agent)
        #expect(lanes.map(\.title) == ["The agent's connections", "Files the agent opened", "ls -la", "git status"])
        #expect(lanes[1].allMarks.first?.write == true)
    }

    @Test func manyCommandsOfOneProgramFoldUnderIt() {
        let lanes = AgentTimeline.build((0..<AgentTimeline.programFold).map {
            e(.exec, pid: 400 + $0, ppid: agent, name: "git", args: "/usr/bin/git cmd\($0)", at: clock + Double($0))
        }, agentPid: agent)
        #expect(lanes.count == 1)
        #expect(lanes[0].kind == .program)
        #expect(lanes[0].children.count == AgentTimeline.programFold)
    }

    @Test func aWriteOutsideTheProjectIsWorthALook() {
        let events = sample + [e(.file, pid: 200, ppid: agent, name: "git", target: "/Users/x/Documents/other/n.txt",
                                 extra: "w", at: clock + 6)]
        let git = AgentTimeline.build(events, agentPid: agent, project: "/repo").first { $0.title == "git status" }
        #expect(git?.flagged == true)
        #expect(git?.reasons.contains("wrote outside its project folder") == true)
    }

    @Test func searchKeepsTheLanesThatLeadToAMatch() {
        let lanes = AgentTimeline.filter(AgentTimeline.build(sample, agentPid: agent), "HEAD")
        #expect(lanes.map(\.title) == ["git status"])
        #expect(lanes[0].allMarks.map(\.event.target) == ["/repo/.git/HEAD"])
    }

    @Test func rowsShowOpenLanesAndLeaveOutWhatEndedBeforeTheWindow() {
        let lanes = AgentTimeline.build(sample, agentPid: agent)
        let folded = AgentTimeline.rows(lanes, open: [], allOpen: false, in: (clock + 8)...(clock + 100))
        #expect(folded.map(\.lane.title) == ["The agent's connections", "Files the agent opened", "ls -la"])
        let open = AgentTimeline.rows(lanes, open: AgentTimeline.openable(lanes), allOpen: false, in: 0...(clock + 100))
        #expect(open.contains { $0.depth == 1 && $0.lane.kind == .folder })
    }

    @Test func theOverviewCountsEveryCallOnce() {
        let lanes = AgentTimeline.build(sample, agentPid: agent)
        let slices = AgentTimeline.density(lanes, over: clock...(clock + 60), count: 6)
        #expect(slices.count == 6)
        #expect(slices.reduce(0) { $0 + $1.total } == sample.count)
        #expect(slices[0].exec == 1 && slices[0].file == 2)
    }

    @Test func aMovedWindowStaysInsideTheSession() {
        let w = AgentTimeline.window(.five, sessionStart: clock, end: clock + 3600, edge: clock + 60)
        #expect(w == clock...(clock + 300))
        #expect(AgentTimeline.window(.five, sessionStart: clock, end: clock + 3600, edge: clock + 9999).upperBound == clock + 3600)
    }

    @Test func callsAtTheSameTimeGetATrackEach() {
        let t = AgentTimeline.tracks([(0, 10), (2, 5), (6, 8), (11, 12), (1, 9), (3, 4)], gap: 0.5, max: 3)
        #expect(t == [0, 2, 2, 0, 1, 2])
    }

    @Test func aBusySessionIsQuickToLayOut() {
        // 400 commands, each with files and children: what a long Claude Code session leaves in the list.
        var events: [ActivityEvent] = []
        for c in 0..<400 {
            let pid = 1000 + c * 10, t = clock + Double(c) * 3
            events.append(e(.exec, pid: pid, ppid: agent, name: "zsh", args: "/bin/zsh -c cmd\(c % 40) x", at: t))
            events.append(e(.exec, pid: pid + 1, ppid: pid, name: "git", args: "/usr/bin/git status", at: t + 0.1))
            for f in 0..<10 {
                events.append(e(.file, pid: pid + 1, ppid: pid, name: "git", target: "/repo/d\(f % 3)/f\(f).txt", extra: "r", at: t + 0.2))
            }
        }
        let start = Date()
        let lanes = AgentTimeline.build(events, agentPid: agent, project: "/repo")
        let rows = AgentTimeline.rows(lanes, open: AgentTimeline.openable(lanes), allOpen: false, in: clock...(clock + 2000))
        _ = AgentTimeline.density(lanes, over: clock...(clock + 2000), count: 120)
        let seconds = Date().timeIntervalSince(start)
        #expect(!rows.isEmpty)
        #expect(seconds < 1.0, "laying out \(events.count) events took \(seconds) s")
    }

    @Test func theRulerTicksAreRoundAndInside() {
        let w = AgentTimeline.window(.fifteen, sessionStart: clock, end: clock + 3600)
        let ticks = AgentTimeline.ticks(w)
        #expect(ticks.allSatisfy { w.contains($0) && $0.truncatingRemainder(dividingBy: 60) == 0 })
        #expect((3...8).contains(ticks.count))
    }
}
