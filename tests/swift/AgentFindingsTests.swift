import Foundation
import Testing
@testable import Hostwatch

/// What in a session needs a look: each thing once, gone when you call it fine, the same in every view.
@MainActor @Suite struct NeedsALook {
    let project = "\(home)/Documents/app"
    let claude = "\(home)/.local/share/claude/versions/2.1.316"
    let node = "/opt/homebrew/bin/node"

    func sensitive(_ path: String, at ts: Double = 100) -> ActivityEvent {
        var e = file(node, pid: 101, "r", path)
        e.ts = ts
        return e
    }

    @Test func fortyReadsOfOnePlaceAreOneFinding() throws {
        var list: [AgentFinding] = []
        for n in 0..<40 { AgentFindings.add(try #require(AgentFindings.of(sensitive("\(home)/.ssh/key\(n)", at: Double(n)), project: project)), to: &list) }
        let f = try #require(list.first)
        #expect(list.count == 1 && f.count == 40 && f.first == 0 && f.last == 39)
        #expect(f.kind == .secret && f.reason == "read SSH keys" && f.place == "group:ssh")
    }

    @Test func aSafePatternStaysQuietButAThreatListNever() {
        var e = sensitive("\(home)/.ssh/id_ed25519")
        e.quiet = .safe
        #expect(AgentFindings.of(e, project: project) == nil)
        e.knownBad = "URLhaus"
        #expect(AgentFindings.of(e, project: project)?.kind == .threat)
        e.quiet = .fine
        #expect(AgentFindings.of(e, project: project) == nil)
    }

    @Test func theMostSeriousComesFirst() {
        func f(_ kind: AgentFinding.Kind, _ last: Double) -> AgentFinding {
            AgentFinding(id: "\(kind.rawValue)\(last)", kind: kind, reason: "", what: "", program: "", first: 0, last: last)
        }
        let order = AgentFindings.ordered([f(.outside, 9), f(.secret, 1), f(.secret, 5), f(.threat, 0), f(.beacon, 8)])
        #expect(order.map(\.kind) == [.threat, .secret, .secret, .beacon, .outside] && order[1].last == 5)
    }

    @Test func writesElsewhereCountByFolder() {
        #expect(AgentFindings.area("\(home)/other/src/deep/a.swift") == "\(home)/other/src")
        #expect(AgentFindings.area("\(home)/.zshrc") == "\(home)/.zshrc")
        #expect(AgentFindings.area("\(home)/Library/LaunchAgents/x.plist") == "\(home)/Library/LaunchAgents")
        #expect(AgentFindings.area("/usr/local/lib/node/x.js") == "/usr/local/lib")
    }

    /// A worktree keeps its objects in the main repository. Its hooks and settings run programs.
    @Test func gitsOwnBooksAreNotOutsideButItsHooksAre() {
        func outside(_ path: String) -> Bool { AgentActivity.writesOutside(file("/usr/bin/git", pid: 1, "w", path), project: project) }
        #expect(!outside("\(home)/main/.git/objects/ab/cdef"))
        #expect(!outside("\(home)/main/.git/worktrees/x/index.lock"))
        #expect(outside("\(home)/main/.git/hooks/pre-commit"))
        #expect(outside("\(home)/main/.git/config"))
        #expect(outside("\(home)/main/README.md"))
        #expect(outside("\(home)/.cargo/bin/tool") && !outside("\(home)/.cargo/registry/cache/x"))
    }

    func engine() -> AgentSessions {
        _ = TestEnv.ready
        let s = AgentSessions(fileURL: nil)
        s.isAlive = { _ in true }
        s.workingDirectory = { [project] _ in project }
        return s
    }

    @Test func fineLeavesTheListAndTheCountAndStaysAway() throws {
        let s = engine()
        s.observe(exec(claude, pid: 100, ppid: 50, parent: "/bin/zsh", args: "claude"))
        s.observe(exec(node, pid: 101, ppid: 100, parent: claude, args: "node x.js"))
        let e = sensitive("\(home)/.ssh/id_ed25519")
        s.look(e)
        let session = try #require(s.session(100))
        let f = try #require(session.findings?.first)
        #expect(session.warnings == 1)
        s.markFine(f, in: session)
        s.look(e)
        #expect(s.session(100)?.warnings == 0)
        let quiet = s.fine.quieted([e], project: session.projectRoot, cwd: session.cwd)
        #expect(AgentActivity.flagReason(quiet[0], project: session.cwd) == nil)
        s.forgetFine(project: session.projectRoot)
        s.look(e)
        #expect(s.session(100)?.warnings == 1)
    }

    /// By process and time: pids come back.
    @Test func aStoryBelongsToTheSessionWhoseProcessMadeAStep() {
        let s = engine()
        let start = Date()
        s.observe(exec(claude, pid: 100, ppid: 50, parent: "/bin/zsh", args: "claude"))
        s.observe(exec(node, pid: 101, ppid: 100, parent: claude, args: "node x.js"))
        func story(pid: Int, at date: Date, fired: Bool = true) -> Story {
            var t = Story(rootPid: 50, originName: "zsh", originPath: "/bin/zsh", origin: .developer)
            t.fired = fired
            t.steps = [StoryStep(exec(node, pid: pid, ppid: 1, parent: ""), stage: .encodedCommand, note: "", date: date)]
            return t
        }
        let mine = story(pid: 101, at: start.addingTimeInterval(5))
        var decided = story(pid: 101, at: start.addingTimeInterval(5)); decided.dismissed = true
        s.learn(stories: [mine, story(pid: 999, at: start), story(pid: 101, at: start.addingTimeInterval(-9_000)), decided,
                          story(pid: 101, at: start, fired: false)])
        #expect(s.session(100)?.storyIDs == [mine.id] && s.session(100)?.warnings == 1)
        s.learn(stories: [])
        #expect(s.session(100)?.warnings == 0)
    }
}
