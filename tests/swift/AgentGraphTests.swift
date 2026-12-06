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
}
