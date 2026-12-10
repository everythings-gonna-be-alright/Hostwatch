import Foundation
import Testing
@testable import Hostwatch

/// Agents: a write outside the project is worth a look, sessions count what is, and Ask AI gets the whole session.
@Suite @MainActor struct AgentEvidenceTests {
    let home = AppPaths.userHome
    var project: String { home + "/Documents/app" }

    private func write(_ path: String, pid: Int = 200, at ts: Double = 1_800_000_000) -> ActivityEvent {
        var e = ActivityEvent(kind: .file, time: "", pid: pid, ppid: 100, name: "zsh", proc: "/bin/zsh", target: path,
                              extra: "w", parent: "")
        e.ts = ts
        return e
    }

    @Test func writesOutsideTheProjectAreWorthALook() {
        #expect(AgentActivity.writesOutside(write(home + "/.zshrc"), project: project))
        #expect(AgentActivity.writesOutside(write(home + "/Library/LaunchAgents/x.plist"), project: project))
        #expect(!AgentActivity.writesOutside(write(project + "/src/a.swift"), project: project))
        #expect(!AgentActivity.writesOutside(write("/private/tmp/claude-1/cwd"), project: project))
        #expect(!AgentActivity.writesOutside(write(home + "/.claude/todos/a.json"), project: project))
        // A sibling whose name starts the same is still outside.
        #expect(AgentActivity.writesOutside(write(home + "/Documents/app-old/a"), project: project))
        // Unknown project, or the home folder itself: no rule.
        #expect(!AgentActivity.writesOutside(write(home + "/.zshrc"), project: ""))
        #expect(!AgentActivity.writesOutside(write(home + "/.zshrc"), project: home))
        // A plain file elsewhere: the reason is the place. (~/.zshrc is a high-risk pattern first.)
        #expect(AgentActivity.flagReason(write(home + "/Documents/other/notes.txt"), project: project) == "wrote outside its project folder")
    }

    @Test func theTreeCarriesTheReason() {
        let tree = AgentActivity.tree([write(home + "/Documents/other/notes.txt")], agentPid: 100, mode: .kind, project: project)
        #expect(tree.first?.allReasons == ["wrote outside its project folder"])
    }

    @Test func evidenceHasTheSessionTheSignalsAndTheWrites() {
        let s = AgentSession(id: 100, agent: .claude, started: Date(timeIntervalSince1970: 1_800_000_000),
                             lastSeen: Date(timeIntervalSince1970: 1_800_000_100), project: "app", cwd: project, pids: [100])
        var git = ActivityEvent(kind: .exec, time: "", pid: 200, ppid: 100, name: "git", proc: "/usr/bin/git",
                                target: "/usr/bin/git", extra: "", parent: "claude", args: "/usr/bin/git status")
        git.ts = 1_800_000_001
        let events = [git, write(home + "/Documents/other/notes.txt", at: 1_800_000_002), write(project + "/a.swift", at: 1_800_000_003)]
        let text = AgentEvidence.gather(session: s, events: events,
                                        tree: AgentActivity.tree(events, agentPid: 100, mode: .process, project: project))
        for heading in ["## Session", "## Hostwatch signals", "## Commands", "## Files written"] {
            #expect(text.contains(heading), "missing \(heading)")
        }
        #expect(text.contains("- wrote outside its project folder: \(home)/Documents/other/notes.txt"))
        #expect(text.contains("\(home)/Documents/other/notes.txt  [outside the project]"))
        #expect(!text.contains("a.swift  [outside"))
        #expect(text.contains("- git status"))
        #expect(AgentEvidence.instructions.contains("RISK:"))
    }
}
