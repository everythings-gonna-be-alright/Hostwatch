import Foundation
import Testing
@testable import Hostwatch

/// Events ▸ Agents: a session's events as a tree, repeats folded, commands named as typed.
@Suite struct AgentActivityTests {
    let agent = 100
    var clock = 1_800_000_000.0

    private func e(_ kind: EventKind, pid: Int, ppid: Int, name: String, target: String = "", args: String = "",
                   extra: String = "", host: String = "", at: Double) -> ActivityEvent {
        var ev = ActivityEvent(kind: kind, time: "", pid: pid, ppid: ppid, name: name, proc: "/bin/\(name)", target: target,
                               extra: extra, parent: "", host: host, args: args)
        ev.ts = at
        return ev
    }

    private var sample: [ActivityEvent] {
        let t = clock
        let zsh = "/bin/zsh -c -l source /Users/x/.claude/shell-snapshots/snapshot-zsh-1.sh && eval 'git status' \\< /dev/null && pwd -P >| /tmp/cwd"
        return [
            e(.exec, pid: 200, ppid: agent, name: "zsh", args: zsh, at: t),
            e(.exec, pid: 201, ppid: 200, name: "git", args: "/usr/bin/git status", at: t + 1),
            e(.file, pid: 201, ppid: 200, name: "git", target: "/repo/.git/index", extra: "r", at: t + 2),
            e(.file, pid: 201, ppid: 200, name: "git", target: "/repo/.git/HEAD", extra: "r", at: t + 3),
            e(.exec, pid: 300, ppid: agent, name: "ls", args: "/bin/ls -la", at: t + 4),
            e(.exec, pid: 301, ppid: agent, name: "ls", args: "/bin/ls -la", at: t + 5),
            e(.exec, pid: 302, ppid: agent, name: "ls", args: "/bin/ls -la", at: t + 6),
            e(.file, pid: agent, ppid: 1, name: "claude", target: "/repo/src/a.swift", extra: "w", at: t + 7),
            e(.net, pid: agent, ppid: 1, name: "claude", target: "160.79.104.10:443", host: "api.anthropic.com", at: t + 8),
        ]
    }

    @Test func commandInsideClaudesShellIsItsTitle() {
        let zsh = "/bin/zsh -c -l source /x.sh && eval 'grep -n '\\''a b'\\'' f.txt' \\< /dev/null && pwd -P >| /tmp/c"
        #expect(AgentActivity.evaluated(zsh) == "grep -n 'a b' f.txt")
        #expect(AgentActivity.commandTitle(e(.exec, pid: 1, ppid: 0, name: "ls", args: "/bin/ls -la /tmp", at: 0)) == "ls -la /tmp")
    }

    @Test func byCommandNestsWhatEachCommandDid() {
        let tree = AgentActivity.tree(sample, agentPid: agent, mode: .process)
        let shell = tree.first { $0.title == "git status" && $0.kind == .command && $0.id == "p200" }
        #expect(shell != nil)
        let git = shell?.children.first { $0.id == "p201" }
        #expect(git?.title == "git status")
        #expect(git?.children.first?.kind == .folder && git?.children.first?.title == "/repo/.git")
        #expect(git?.children.first?.children.count == 2)
    }

    @Test func repeatsFoldIntoOneNodeWithACount() {
        let tree = AgentActivity.tree(sample, agentPid: agent, mode: .process)
        let ls = tree.filter { $0.title == "ls -la" }
        #expect(ls.count == 1 && ls.first?.count == 3)
        // The agent's own write and connection sit at the top, newest first.
        #expect(tree.first?.kind == .destination && tree.first?.title == "anthropic.com")
        #expect(tree.contains { $0.kind == .folder && $0.writes == 1 })
    }

    @Test func manyCommandsOfOneProgramFoldUnderIt() {
        let t = clock
        let events = ["status", "diff", "log", "show", "branch"].enumerated().map { i, sub in
            e(.exec, pid: 400 + i, ppid: agent, name: "git", args: "/usr/bin/git \(sub)", at: t + Double(i))
        }
        let tree = AgentActivity.tree(events, agentPid: agent, mode: .process)
        #expect(tree.count == 1 && tree[0].kind == .program && tree[0].title == "git" && tree[0].children.count == 5)
        #expect(tree[0].children.first?.title == "git branch")       // newest first
    }

    @Test func byKindHasCommandsFilesAndNetwork() {
        let tree = AgentActivity.tree(sample, agentPid: agent, mode: .kind)
        #expect(tree.map(\.title) == ["Commands", "Files", "Network"])
        #expect(tree.first { $0.title == "Files" }?.total == 3)
    }

    @Test func minutesCountByKind() {
        let m = AgentActivity.minutes(sample, end: Date(timeIntervalSince1970: clock + 30), count: 5)
        #expect(m.count == 5)
        #expect(m.reduce(0) { $0 + $1.total } == sample.count)
    }
}
