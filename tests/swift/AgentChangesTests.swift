import Foundation
import Testing
@testable import Hostwatch

/// What a session changed: told from the disk and git, and a hostile repository runs nothing.
@Suite struct WhatASessionChanged {
    /// A repository with one commit made in 2001, under a folder that isn't a temporary one by its name.
    final class Repo {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("hostwatch-repo-\(UUID().uuidString)").path
        init(_ files: [String: String]) throws {
            try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
            git("init", "-q")
            for (name, text) in files { write(name, text) }
            git("add", "-A")
            git("commit", "-q", "-m", "first")
        }
        deinit { try? FileManager.default.removeItem(atPath: root) }

        func write(_ name: String, _ text: String) {
            let url = URL(fileURLWithPath: root + "/" + name)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(text.utf8).write(to: url)
        }

        func git(_ args: String...) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: GitReader.places.first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/usr/bin/git")
            p.arguments = ["-C", root, "-c", "user.name=T", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false"] + args
            p.environment = ["PATH": "/usr/bin:/bin", "HOME": root, "GIT_CONFIG_GLOBAL": "/dev/null",
                             "GIT_AUTHOR_DATE": "2001-01-01T00:00:00Z", "GIT_COMMITTER_DATE": "2001-01-01T00:00:00Z"]
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try? p.run(); p.waitUntilExit()
        }

        func changes(_ names: [String], project: String? = nil) -> [String: AgentChange.State] {
            let list = AgentChanges.resolve(names.map { AgentWrite(path: root + "/" + $0, last: 1, program: "x") },
                                            project: project ?? root, since: Date().addingTimeInterval(-60))
            return Dictionary(uniqueKeysWithValues: list.map { (String($0.path.dropFirst(root.count + 1)), $0.state) })
        }
    }

    @Test func createdEditedDeletedSameAndIgnored() throws {
        let r = try Repo(["a.txt": "one\n", "b.txt": "two\n", "same.txt": "x\n", ".gitignore": "build/\n"])
        r.write("a.txt", "one\nmore\n")
        r.write("new dir/ü.txt", "new\n")
        r.write("build/out.o", "o\n")
        try FileManager.default.removeItem(atPath: r.root + "/b.txt")
        let c = r.changes(["a.txt", "b.txt", "same.txt", "new dir/ü.txt", "build/out.o", "came-and-went"])
        #expect(c == ["a.txt": .edited, "b.txt": .deleted, "same.txt": .same, "new dir/ü.txt": .created, "build/out.o": .ignored,
                      "came-and-went": .same])
    }

    @Test func aCommitMadeInTheSessionStillCountsAsItsChange() throws {
        let r = try Repo(["a.txt": "one\n"])
        r.write("a.txt", "two\n")
        // Committed "now": the base is the commit before the session.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: try #require(GitReader()).path)
        p.arguments = ["-C", r.root, "-c", "user.name=T", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", "commit", "-qam", "second"]
        p.environment = ["PATH": "/usr/bin:/bin", "HOME": r.root]
        try p.run(); p.waitUntilExit()
        #expect(r.changes(["a.txt"]) == ["a.txt": .edited])
    }

    /// An agent can write the repository's settings: nothing they name may run when you look at its changes.
    @Test func aHostileRepositoryRunsNothing() throws {
        let r = try Repo(["a.txt": "one\n", ".gitattributes": "* filter=evil diff=evil\n"])
        let trap = r.root + "-trap"
        defer { try? FileManager.default.removeItem(atPath: trap) }
        for key in ["core.fsmonitor", "core.pager", "core.sshCommand", "filter.evil.clean", "filter.evil.smudge", "filter.evil.process",
                    "diff.evil.textconv", "diff.evil.command", "diff.external", "core.alternateRefsCommand", "gpg.program"] {
            r.git("config", key, "/usr/bin/touch '\(trap)' #")
        }
        r.git("config", "log.showSignature", "true")
        try? FileManager.default.removeItem(atPath: trap)          // setting them may have run one
        r.write("a.txt", "two\n")
        #expect(r.changes(["a.txt", "b.txt"])["a.txt"] == .edited)
        let git = try #require(GitReader()), base = try #require(git.commit(before: Date(), in: r.root))
        #expect(git.contents("a.txt", at: base, in: r.root) == Data("one\n".utf8))
        #expect(!FileManager.default.fileExists(atPath: trap))
    }

    /// Each file's +/− as git counts it, moving as the agent writes, and counted again only for a file that changed.
    @Test func linesAddedAndRemovedFollowTheWrites() throws {
        let r = try Repo(["a.txt": "one\ntwo\nthree\n", "b.txt": "keep\n"])
        r.write("a.txt", "one\n2\nthree\nfour\n")
        r.write("new.txt", "x\ny\n")
        let writes = ["a.txt", "b.txt", "new.txt"].map { AgentWrite(path: r.root + "/" + $0, last: 1, program: "x") }
        let since = Date().addingTimeInterval(-60)
        let (first, known) = AgentChangesState.counted(AgentChanges.resolve(writes, project: r.root, since: since), known: [:])
        let by = Dictionary(uniqueKeysWithValues: first.map { (($0.path as NSString).lastPathComponent, $0) })
        #expect(by["a.txt"]?.added == 2 && by["a.txt"]?.removed == 1)
        #expect(by["new.txt"]?.added == 2 && by["new.txt"]?.removed == 0)
        #expect(by["b.txt"]?.added == nil)                                  // unchanged: not counted
        #expect(AgentChanges.total(first) == (4, 1))
        // A count kept for a file that didn't change is used as it is, even when it is wrong: proof nothing ran again.
        var stale = known
        let a = r.root + "/a.txt"
        stale[a] = AgentChangesState.Counted(key: known[a]!.key, added: 99, removed: 0)
        let again = AgentChangesState.counted(AgentChanges.resolve(writes, project: r.root, since: since), known: stale).0
        #expect(again.first { $0.path == a }?.added == 99)
        // Written again: counted again.
        r.write("a.txt", "one\n2\nthree\nfour\nfive and more text\n")
        let after = AgentChangesState.counted(AgentChanges.resolve(writes, project: r.root, since: since), known: stale).0
        #expect(after.first { $0.path == a }?.added == 3)
    }

    @Test func fiveBlocksInProportion() {
        #expect(DiffStat.blocks(added: 0, removed: 0) == (0, 0, 5))
        #expect(DiffStat.blocks(added: 3, removed: 0) == (1, 0, 4))
        #expect(DiffStat.blocks(added: 300, removed: 1) == (4, 1, 0))        // a removal always shows
        #expect(DiffStat.blocks(added: 1, removed: 300) == (1, 4, 0))
        #expect(DiffStat.blocks(added: 20, removed: 20) == (2, 2, 1))
        #expect(LineDiff.count(old: Data("a\nb\n".utf8), new: Data("a\nc\nd\n".utf8))! == (2, 1))
    }

    @Test func outsideTheProjectComesFirst() {
        func c(_ path: String, _ last: Double, outside: Bool) -> AgentChange {
            AgentChange(write: AgentWrite(path: path, last: last, program: ""), state: .edited, outside: outside)
        }
        #expect(AgentChanges.ordered([c("/p/a", 9, outside: false), c("/x/b", 1, outside: true), c("/p/c", 10, outside: false)]).map(\.path)
                == ["/x/b", "/p/c", "/p/a"])
    }

    @Test func cachesAndReadsAreNotChanges() {
        var list: [String: AgentWrite] = [:]
        for e in [file("/x/n", pid: 1, "r", "/p/a"), file("/x/n", pid: 1, "w", "/tmp/a"), file("/x/n", pid: 1, "rw", "\(home)/.npm/_cacache/x"),
                  file("/x/n", pid: 1, "w", "/p/.git/index"), file("/x/n", pid: 1, "w", "/p/a"), file("/x/n", pid: 1, "rw", "/p/a")] {
            AgentWrite.add(e, to: &list)
        }
        #expect(list.keys.sorted() == ["/p/a"] && list["/p/a"]?.count == 2)
    }

    /// A worktree under /tmp is work (its `.git` is a file there): its writes count, under either name of the folder.
    /// The rest of /tmp stays temporary.
    @Test func aWorktreeUnderTmpCounts() throws {
        let tree = "/private/tmp/hostwatch-tree-\(UUID().uuidString)", loose = "/private/tmp/hostwatch-loose-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: tree + "/src", withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: loose, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: tree); try? FileManager.default.removeItem(atPath: loose) }
        try Data("gitdir: /elsewhere\n".utf8).write(to: URL(fileURLWithPath: tree + "/.git"))
        var list: [String: AgentWrite] = [:]
        for e in [file("/x/n", pid: 1, "w", tree + "/src/A.swift"), file("/x/n", pid: 1, "w", String(tree.dropFirst(8)) + "/src/A.swift"),
                  file("/x/n", pid: 1, "w", loose + "/out.log")] {
            AgentWrite.add(e, to: &list)
        }
        #expect(list.keys.sorted() == [tree + "/src/A.swift"] && list[tree + "/src/A.swift"]?.count == 2)
    }

    @Test func aDifferenceShowsTheChangeWithAFewLinesAround() throws {
        let old = (1...40).map { "line \($0)" }, new = old.map { $0 == "line 20" ? "line twenty" : $0 } + ["end"]
        let d = try #require(LineDiff.make(old: Data((old.joined(separator: "\n") + "\n").utf8), new: Data((new.joined(separator: "\n") + "\n").utf8)))
        #expect(d.added == 2 && d.removed == 1)
        #expect(d.lines.first?.kind == .gap && d.lines.first?.text == "16 unchanged lines")
        #expect(d.lines.filter { $0.kind == .removed }.map(\.text) == ["line 20"])
        #expect(d.lines.filter { $0.kind == .added }.map(\.number) == [20, 41])
        #expect(Set(d.lines.map(\.id)).count == d.lines.count)
        #expect(LineDiff.make(old: Data(), new: Data([0, 1, 2])) == nil)                     // not text
        #expect(try #require(LineDiff.make(old: Data("a\n".utf8), new: Data("a\n".utf8))).lines.isEmpty)
    }

    @Test func aSecretInAFileStaysMasked() throws {
        let key = "ghp_" + String(repeating: "a1B2", count: 9)
        let d = try #require(LineDiff.make(old: Data(), new: Data("token = \(key)\n".utf8)))
        #expect(!d.lines.contains { $0.text.contains(key) })
    }
}

/// Every session's tokens, read in pieces.
@Suite struct SessionTokenCounts {
    func reply(_ id: String, out: Int) -> String {
        #"{"type":"assistant","message":{"id":"\#(id)","usage":{"input_tokens":10,"output_tokens":\#(out)}}}"# + "\n"
    }

    @Test func eachReplyCountsOnceAndReadingGoesOn() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hostwatch-tokens-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        let half = reply("c", out: 4)
        try Data((reply("a", out: 5) + reply("a", out: 5) + #"{"type":"user"}"# + "\n" + reply("b", out: 7) + half.prefix(20)).utf8).write(to: url)
        let one = AgentTokenCount().updated(from: url.path)
        #expect(one.usage.output == 12 && one.usage.input == 20 && !one.partial)
        let h = try FileHandle(forWritingTo: url)
        try h.seekToEnd(); try h.write(contentsOf: Data(half.dropFirst(20).utf8)); try h.close()
        let two = one.updated(from: url.path)
        #expect(two.usage.output == 16)
        #expect(two.updated(from: url.path) == two)
        try Data(reply("z", out: 1).utf8).write(to: url)                                   // another conversation in its place
        #expect(two.updated(from: url.path).usage.output == 1)
    }
}

/// Which words changed in a line, and the colours of its code.
@Suite struct DiffWordsAndColours {
    func diff(_ old: String, _ new: String, name: String = "a.swift") throws -> LineDiff {
        try #require(LineDiff.make(old: Data(old.utf8), new: Data(new.utf8), name: name))
    }

    func cut(_ l: LineDiff.Line, _ r: Range<Int>) -> String { String(decoding: Array(l.text.utf8)[r], as: UTF8.self) }
    func marked(_ d: LineDiff, _ kind: LineDiff.Line.Kind) -> [[String]] { d.lines.filter { $0.kind == kind }.map { l in l.marks.map { cut(l, $0) } } }
    func inked(_ d: LineDiff, _ kind: CodeInk.Kind) -> [String] { d.lines.flatMap { l in l.ink.filter { $0.kind == kind }.map { cut(l, $0.range) } } }

    @Test func onlyTheChangedWordsAreMarked() throws {
        let d = try diff("let limit = 40 // lines\n", "let limit = 60 // lines\n")
        #expect(marked(d, .removed) == [["40"]] && marked(d, .added) == [["60"]])
    }

    /// Beside a space they read as one change, and a letter of two bytes stays whole.
    @Test func neighboursJoinAndLettersStayWhole() throws {
        let d = try diff("say(\"Добрий день, світе\")\n", "say(\"Добрий ранок тобі, світе\")\n")
        #expect(marked(d, .removed) == [["день"]] && marked(d, .added) == [["ранок тобі"]])
    }

    @Test func anotherLineIsNotAChangedOne() throws {
        let d = try diff("import Foundation\n", "struct Page: View { var body }\n")
        #expect(marked(d, .removed) == [[]] && marked(d, .added) == [[]])
    }

    /// Two lines in, one changed and one new: the changed one finds its own.
    @Test func aChangedLineFindsItsPartner() throws {
        let d = try diff("let width = compute(a, b)\n", "guard ready else { return }\nlet width = compute(a, c)\n")
        #expect(marked(d, .removed) == [["b"]] && marked(d, .added) == [[], ["c"]])
    }

    @Test func codeIsColouredByItsLanguage() throws {
        let d = try diff("", "func a() { b(\"if // no\", 12.5) } // if so\n")
        #expect(inked(d, .keyword) == ["func"] && inked(d, .string) == ["\"if // no\""])
        #expect(inked(d, .number) == ["12.5"] && inked(d, .comment) == ["// if so"])
        #expect(try diff("", "if this is prose, it's plain\n", name: "README.md").lines[0].ink.isEmpty)
        #expect(inked(try diff("", "url = http://x/#a # why\n", name: "a.toml"), .comment) == ["# why"])
    }

    /// Opened far above what is shown: still a comment here.
    @Test func aCommentRunsOverLines() throws {
        let top = "/* one\n" + (0..<20).map { "let x\($0)\n" }.joined()
        let d = try diff(top + "if a\n*/ if b\n", top + "if c\n*/ if b\n")
        #expect(d.lines.first { $0.kind == .added }?.ink == [.init(range: 0..<4, kind: .comment)])
        #expect(inked(d, .keyword) == ["if"])
    }

    /// The whole file is coloured for a small change: it must stay quick at the size limit.
    @Test func aLongFileStaysQuick() throws {
        let line = "    let value\(0) = compute(\"text\", 42) ?? fallback // note\n"
        let old = String(repeating: line, count: LineDiff.lineLimit - 2), start = Date()
        let d = try diff(old, old + "let last = 1\n")
        #expect(d.added == 1 && Date().timeIntervalSince(start) < 5)
    }
}

/// Changes while the agent works, and after Hostwatch was restarted.
@MainActor @Suite struct AgentChangesKeepUp {
    /// Told of new files faster than one look takes: the list still comes. Each look used to be cut short by the next.
    @Test func aBusyAgentStillGetsItsList() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("changes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var writes: [AgentWrite] = []
        for i in 0..<40 {
            let f = dir.appendingPathComponent("\(i).txt")
            try "x".write(to: f, atomically: true, encoding: .utf8)
            writes.append(AgentWrite(path: f.path, last: Double(i), program: "node"))
        }
        let state = AgentChangesState(), s = AgentSession(id: 7, agent: .claude, started: Date().addingTimeInterval(-60), lastSeen: Date(), pids: [7])
        let until = Date().addingTimeInterval(20)
        var n = 1
        while state.changes.isEmpty, Date() < until {                   // never a pause as long as a look
            state.follow(Array(writes.prefix(n)), session: s, pause: 0.05)
            n = min(n + 1, writes.count)
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(!state.changes.isEmpty && !state.looking)
        // And the last word is the whole list.
        state.follow(writes, session: s, pause: 0.05)
        while state.changes.count < writes.count, Date() < until { try await Task.sleep(for: .milliseconds(10)) }
        #expect(state.changes.count == writes.count)
    }

    @Test func theTranscriptRemembersWhatItWrote() {
        func call(_ tool: String, _ target: String, _ ts: Double, failed: Bool = false, done: Bool = true) -> TranscriptEntry {
            var e = TranscriptEntry(id: "\(ts)", kind: .tool, ts: ts)
            e.tool = tool; e.target = target; e.failed = failed; e.end = done ? ts + 1 : nil
            return e
        }
        let list = AgentWrite.said([call("Edit", "/p/old", 50), call("Edit", "/p/a", 110), call("Write", "/p/a", 120), call("Read", "/p/b", 130),
                                    call("Edit", "/p/c", 140, failed: true), call("Write", "/p/d", 150, done: false), call("Write", "/p/.git/index", 160)],
                                   since: Date(timeIntervalSince1970: 100))
        #expect(Array(list.keys) == ["/p/a"])
        #expect(list["/p/a"]?.count == 2 && list["/p/a"]?.last == 120)
    }
}

/// The trace draws only what is near the screen, so a jump goes by way of what it can find.
@Suite struct WayToACall {
    @Test func itGoesByThePromptAndTheReply() {
        func entry(_ id: String, _ kind: TranscriptEntry.Kind, _ ts: Double, message: String = "") -> TranscriptEntry {
            var e = TranscriptEntry(id: id, kind: kind, ts: ts); e.message = message; return e
        }
        let turns = AgentTrace.build([entry("p", .prompt, 1), entry("s", .said, 2, message: "m1"), entry("t1", .tool, 3, message: "m1"), entry("t2", .tool, 4, message: "m2")],
                                     events: [], agentPid: 1, project: "", now: 10)
        #expect(AgentTrace.way(to: "t2", in: turns) == ["p", "m2", "t2"])
        #expect(AgentTrace.way(to: "s", in: turns) == ["p", "m1", "s"])
        #expect(AgentTrace.way(to: "p", in: turns) == ["p"])
        #expect(AgentTrace.way(to: "else|p", in: turns) == ["p", "else|p"])
        #expect(AgentTrace.way(to: "gone", in: turns) == ["gone"])
    }
}
