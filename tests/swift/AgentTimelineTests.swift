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
        let folded = AgentTimeline.rows(lanes, open: [], allOpen: false, after: clock + 8)
        #expect(folded.map(\.lane.title) == ["The agent's connections", "Files the agent opened", "ls -la"])
        let open = AgentTimeline.rows(lanes, open: AgentTimeline.openable(lanes), allOpen: false, after: 0)
        #expect(open.contains { $0.depth == 1 && $0.lane.kind == .folder })
    }

    @Test func theRulerTicksAreRoundAndInside() {
        let w = AgentTimeline.window(.fifteen, sessionStart: clock, end: clock + 3600)
        let ticks = AgentTimeline.ticks(w)
        #expect(ticks.allSatisfy { w.contains($0) && $0.truncatingRemainder(dividingBy: 60) == 0 })
        #expect((3...8).contains(ticks.count))
    }
}
