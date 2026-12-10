import Foundation
import Testing
@testable import Hostwatch

/// Events ▸ Agents ▸ Graph: agent → commands → what they touched, newest 12 per column, lines weighted by calls.
@Suite struct AgentGraphTests {
    let agent = 100
    let t0 = 1_800_000_000.0

    private func e(_ kind: EventKind, pid: Int, ppid: Int, name: String, target: String = "", args: String = "",
                   extra: String = "r", host: String = "", at: Double) -> ActivityEvent {
        var ev = ActivityEvent(kind: kind, time: "", pid: pid, ppid: ppid, name: name, proc: "/bin/\(name)", target: target,
                               extra: extra, parent: "", host: host, args: args)
        ev.ts = at
        return ev
    }

    private func graph(_ events: [ActivityEvent]) -> AgentGraph {
        AgentGraph.build(AgentActivity.tree(events, agentPid: agent, mode: .process))
    }

    @Test func aChildsFilesJoinTheTopCommand() {
        let g = graph([
            e(.exec, pid: 200, ppid: agent, name: "swift", args: "/usr/bin/swift build", at: t0),
            e(.exec, pid: 201, ppid: 200, name: "swift-frontend", args: "/x/swift-frontend -c", at: t0 + 1),
            e(.file, pid: 201, ppid: 200, name: "swift-frontend", target: "/repo/.build/a.o", extra: "w", at: t0 + 2),
            e(.net, pid: 200, ppid: agent, name: "swift", target: "140.82.112.3:443", host: "github.com", at: t0 + 3),
        ])
        #expect(g.commands.map(\.title) == ["swift build"])
        #expect(g.commands[0].nested == ["swift-frontend -c"])
        #expect(g.folders.map(\.title) == ["/repo/.build"] && g.folders[0].writes == 1)
        #expect(g.destinations.map(\.title) == ["github.com"])
        let cmd = g.commands[0].id
        #expect(Set(g.edges.map { "\($0.from)>\($0.to)" }) == ["agent>\(cmd)", "\(cmd)>f|/repo/.build", "\(cmd)>n|github.com"])
        #expect(g.related(to: "f|/repo/.build") == [cmd, "f|/repo/.build"])
    }

    @Test func aPlaceTwoCommandsReachedIsOneBox() {
        let g = graph([
            e(.exec, pid: 200, ppid: agent, name: "curl", args: "/usr/bin/curl https://github.com", at: t0),
            e(.net, pid: 200, ppid: agent, name: "curl", target: "140.82.112.3:443", host: "github.com", at: t0 + 1),
            e(.exec, pid: 300, ppid: agent, name: "git", args: "/usr/bin/git fetch", at: t0 + 2),
            e(.net, pid: 300, ppid: agent, name: "git", target: "140.82.112.4:443", host: "api.github.com", at: t0 + 3),
            e(.net, pid: agent, ppid: 1, name: "claude", target: "160.79.104.10:443", host: "api.anthropic.com", at: t0 + 4),
        ])
        let github = g.destinations.first { $0.title == "github.com" }
        #expect(g.destinations.count == 2 && github?.count == 2 && github?.touchedBy.count == 2)
        #expect(g.edges.contains { $0.from == AgentGraph.agentID && $0.to == "n|anthropic.com" })
    }

    @Test func eachColumnKeepsTheNewestTwelve() {
        let events = (0..<20).map { i in
            e(.exec, pid: 200 + i, ppid: agent, name: "tool\(i)", args: "/bin/tool\(i)", at: t0 + Double(i))
        }
        let g = graph(events)
        #expect(g.commands.count == 12 && g.moreCommands == 8)
        #expect(g.commands.first?.title == "tool19")
        #expect(g.edges.count == 12)              // lines only to boxes on screen
    }

    @Test func aPromptLeadsToTheCommandsItRan() throws {
        let build1 = e(.exec, pid: 200, ppid: agent, name: "swift", args: "/usr/bin/swift build", at: t0 + 2)
        let build2 = e(.exec, pid: 201, ppid: agent, name: "swift", args: "/usr/bin/swift build", at: t0 + 22)
        let ls = e(.exec, pid: 300, ppid: agent, name: "ls", args: "/bin/ls", at: t0 + 5)
        var g = graph([build1, ls, build2])
        func turn(_ id: String, at t: Double, thought: String, ran: [ActivityEvent]) -> TraceTurn {
            var call = TraceStep(entry: TranscriptEntry(id: id + "c", kind: .tool, ts: t + 1, tool: "Bash"))
            call.seen = ran
            return TraceTurn(prompt: TranscriptEntry(id: id, kind: .prompt, ts: t, text: "Fix the\nbuild " + id),
                             steps: [TraceStep(entry: TranscriptEntry(id: id + "t", kind: .thinking, ts: t, text: thought)), call],
                             start: t, end: t + 9)
        }
        let quiet = TraceTurn(prompt: TranscriptEntry(id: "q0", kind: .prompt, ts: t0 - 9, text: "Hello"), start: t0 - 9, end: t0 - 8)
        g.lead(from: [quiet, turn("q1", at: t0, thought: "Build first", ran: [build1, ls]),
                      turn("q2", at: t0 + 20, thought: "Again", ran: [build2])])
        let build = try #require(g.commands.first { $0.title == "swift build" }).id
        let list = try #require(g.commands.first { $0.title == "ls" }).id
        // Newest first, a prompt that ran nothing on screen left out.
        #expect(g.prompts.map(\.id) == ["q|q2", "q|q1"])
        #expect(g.prompts[1].commands == [build: 1, list: 1] && g.prompts[1].thinking == "Build first")
        // One level each: the agent → its prompts → the merged build, joined to both.
        #expect(Set(g.edges.map { "\($0.from)>\($0.to)" })
                == ["agent>q|q1", "agent>q|q2", "q|q1>\(build)", "q|q1>\(list)", "q|q2>\(build)"])
        #expect(g.own == nil)
        #expect(g.related(to: "q|q2") == ["q|q2", build, AgentGraph.agentID])
        #expect(AgentGraph.flat("Fix the\n  build") == "Fix the build")
        // Only the latest prompt, when none ran a command: no lines change.
        var alone = graph([ls])
        alone.lead(from: [quiet])
        #expect(alone.prompts.map(\.id) == ["q|q0"] && Set(alone.edges.map(\.from)) == [AgentGraph.agentID])
        #expect(alone.edges.contains { $0.to == "q|q0" } && alone.edges.count == 2)
        #expect(alone.own == nil)
    }

    @Test func whatNoPromptAskedForHangsFromItsOwnBox() throws {
        let build = e(.exec, pid: 200, ppid: agent, name: "swift", args: "/usr/bin/swift build", at: t0 + 2)
        let hook = e(.exec, pid: 300, ppid: agent, name: "bash", args: "/bin/bash /Users/me/.claude/hooks/check.sh", at: t0 + 3)
        let read = e(.file, pid: agent, ppid: 1, name: "claude", target: "/Users/me/src/app/README.md", at: t0 + 4)
        var g = graph([build, hook, read])
        var call = TraceStep(entry: TranscriptEntry(id: "c", kind: .tool, ts: t0 + 1, tool: "Bash"))
        call.seen = [build]
        g.lead(from: [TraceTurn(prompt: TranscriptEntry(id: "q", kind: .prompt, ts: t0, text: "Build it"), steps: [call],
                                start: t0, end: t0 + 9)])
        let built = try #require(g.commands.first { $0.title == "swift build" }).id
        let ran = try #require(g.commands.first { $0.id != built }).id
        let folder = try #require(g.folders.first).id
        // The agent leads only to boxes in the next column: the prompt and what no prompt asked for.
        #expect(Set(g.edges.filter { $0.from == AgentGraph.agentID }.map(\.to)) == ["q|q", AgentGraph.ownID])
        #expect(Set(g.edges.filter { $0.from == AgentGraph.ownID }.map(\.to)) == [ran, folder])
        #expect(g.edges.contains { $0.from == "q|q" && $0.to == built })
        #expect(g.own?.boxes == 2)
    }
}
