import Foundation
import Testing
@testable import Hostwatch

/// Fewer repeat questions (ADR 0042): git fetches per host, Allow for This Session, test runs that go on.
@Suite struct GitFetchPerHost {
    let ssh = "/usr/bin/ssh"

    @Test func aFetchIsOnePatternPerHost() {
        let a = SignatureBuilder.launchPattern(target: ssh, args: "ssh -o SendEnv=GIT_PROTOCOL git@github.com 'git-upload-pack 'team/app.git''")
        let b = SignatureBuilder.launchPattern(target: ssh, args: "ssh -o SendEnv=GIT_PROTOCOL git@github.com 'git-upload-pack 'team/web.git''")
        #expect(a == "/usr/bin/ssh -o SendEnv=GIT_PROTOCOL git@github.com git-upload-pack ‹any repository›")
        #expect(a == b)
        let other = SignatureBuilder.launchPattern(target: ssh, args: "ssh git@gitlab.example.org git-upload-pack team/app.git")
        #expect(other.contains("gitlab.example") && other.hasSuffix("git-upload-pack ‹any repository›"))
    }

    @Test func aPushOrAnythingMoreKeepsItsWords() {
        let push = SignatureBuilder.launchPattern(target: ssh, args: "ssh git@github.com git-receive-pack team/app.git")
        #expect(push.hasSuffix("git-receive-pack team/app.git"))
        let more = SignatureBuilder.launchPattern(target: ssh, args: "ssh git@github.com 'git-upload-pack x.git; cat > /tmp/y'")
        #expect(!more.contains(GitFetch.anyRepository))
    }

    @Test func yourDecisionOnARepositoryMovesToItsHost() {
        let old = "/usr/bin/ssh git@github.com git-upload-pack team/app.git"
        let e = SignatureEntry(id: "exec|git|\(old)", kind: .exec, process: "git", pattern: old, count: 1, firstSeen: Date(),
                               lastSeen: Date(), status: .safe, source: "you", exampleName: "ssh", examplePid: 1,
                               exampleProc: ssh, exampleTarget: ssh, exampleExtra: "", exampleParent: "/usr/bin/git")
        #expect(SignatureStore.renamedKey(e) == "exec|git|/usr/bin/ssh git@github.com git-upload-pack ‹any repository›")
    }
}

@Suite struct SessionAllowCount {
    @Test func theSecondAllowOnceLastsTheSession() {
        var s = SessionAllow()
        #expect(!s.offered("k"))
        s.allowed("k")
        #expect(s.offered("k") && !s.allows("k"))
        s.allowed("k")
        #expect(s.allows("k"))
        s.blocked("k")
        #expect(!s.offered("k") && !s.allows("k"))
    }

    @Test func onlyTheToolsOwnRunnerCounts() {
        #expect(TestRun.isRunner("/Library/Developer/CommandLineTools/usr/libexec/swift/pm/swiftpm-testing-helper"))
        #expect(TestRun.isRunner("/Applications/Xcode.app/Contents/Developer/usr/bin/xctest"))
        #expect(!TestRun.isRunner("/Users/me/bin/swiftpm-testing-helper"))
        #expect(!TestRun.isRunner("/tmp/xctest"))
    }
}

@MainActor @Suite(.serialized) struct RepeatQuestions {
    func monitor() -> (ProtectionMonitor, Box) {
        _ = TestEnv.ready
        let suite = "rq-\(UUID().uuidString)"
        let m = ProtectionMonitor(defaults: UserDefaults(suiteName: suite)!,
                                  fileURL: FileManager.default.temporaryDirectory.appendingPathComponent(suite))
        let box = Box()
        m.answer = { id, allow, ttl in box.answers.append((id, allow, ttl)) }
        m.launchMode = .ask
        return (m, box)
    }

    final class Box { var answers: [(Int, Bool, TimeInterval)] = [] }

    func ask(_ m: ProtectionMonitor, _ id: Int, parent: String = "/bin/zsh", seconds: TimeInterval = 30,
             status: SignatureStatus = .unclassified) {
        let path = "/usr/bin/curl"
        let e = ActivityEvent(kind: .exec, time: "12:00:00", pid: 5000 + id, ppid: 9, name: "curl", proc: path, target: path,
                              extra: "", parent: parent, args: "curl https://example.com")
        m.handleAsk(ProtectionAsk(id: id, event: e, area: .launches, reason: "", group: nil,
                                  deadline: Date().addingTimeInterval(seconds)), status: status)
    }

    @Test func theThirdTimeIsNotAsked() {
        let (m, box) = monitor()
        ask(m, 1)
        #expect(m.prompts.first?.again == false)
        m.respond(1, .allowOnce)
        ask(m, 2)
        #expect(m.prompts.first?.again == true)                         // offered as Allow for This Session
        m.respond(2, .allowOnce)
        ask(m, 3)
        #expect(m.prompts.isEmpty && box.answers.last.map { $0.0 == 3 && $0.1 && $0.2 == 0 } == true)
    }

    @Test func aTestRunsLaunchGoesOnWithoutAQuestion() {
        let (m, box) = monitor()
        ask(m, 1, parent: "/Library/Developer/CommandLineTools/usr/libexec/swift/pm/swiftpm-testing-helper")
        #expect(m.prompts.isEmpty && box.answers.last.map { $0.0 == 1 && $0.1 && $0.2 == 0 } == true)
        #expect(m.findings.values.contains { $0.reason == TestRun.reason && !$0.enforced })   // still in Found
        ask(m, 2)                                                        // anyone else's: asked, and blocked unanswered
        #expect(m.prompts.count == 1)
        m.expire(2)
        #expect(box.answers.last?.0 != 2)
    }

    @Test func aTestRunsBlockedLaunchStillStops() {
        let (m, box) = monitor()
        ask(m, 1, parent: "/Library/Developer/CommandLineTools/usr/libexec/swift/pm/swiftpm-testing-helper", status: .dangerous)
        #expect(m.prompts.isEmpty && box.answers.last.map { $0.0 == 1 && !$0.1 } == true)
    }

    @MainActor @Test func theFirewallCountsTooAndABlockStartsOver() throws {
        _ = TestEnv.ready
        let fw = FirewallMonitor(prefs: scratchPrefs(), fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("rq-\(UUID()).json"))
        var answers: [(String, Bool)] = []
        fw.answer = { k, a, _ in answers.append((k, a)) }
        fw.markPattern = { _, _ in }
        fw.status = { _ in .unclassified }
        fw.mode = .ask
        func connect(_ key: String, pid: Int) { fw.handleAsk(key: key, event: net("/usr/bin/curl", pid: pid, to: "93.184.216.34:443", host: "api.example.com")) }
        connect("k1", pid: 1)
        fw.resolve(try #require(fw.prompts.first).id, allow: true, once: true)
        connect("k2", pid: 2)
        let second = try #require(fw.prompts.first)
        #expect(second.again)
        fw.resolve(second.id, allow: true, once: true)
        connect("k3", pid: 3)
        #expect(fw.prompts.isEmpty && answers.last.map { $0.0 == "k3" && $0.1 } == true)
    }
}

/// A hold that repeats a waiting question joins it: one card, and its answer settles every hold.
@MainActor @Suite(.serialized) struct RepeatHolds {
    final class Box { var answers: [(Int, Bool, TimeInterval)] = [] }

    func monitor() -> (ProtectionMonitor, Box) {
        _ = TestEnv.ready
        let suite = "rh-\(UUID().uuidString)"
        let m = ProtectionMonitor(defaults: UserDefaults(suiteName: suite)!,
                                  fileURL: FileManager.default.temporaryDirectory.appendingPathComponent(suite))
        let box = Box()
        m.answer = { id, allow, ttl in box.answers.append((id, allow, ttl)) }
        m.launchMode = .ask
        return (m, box)
    }

    /// As the collector reports it, so it carries its pattern.
    func hold(_ m: ProtectionMonitor, _ id: Int, url: String = "https://example.com") {
        let e = ActivityEvent(record: ["kind": "exec", "pid": 6000 + id, "ppid": 9, "name": "curl", "proc": "/usr/bin/curl",
                                       "target": "/usr/bin/curl", "parent": "/bin/zsh", "args": "curl \(url)"])!
        m.handleAsk(ProtectionAsk(id: id, event: e, area: .launches, reason: "", group: nil,
                                  deadline: Date().addingTimeInterval(30)), status: .unclassified)
    }

    @Test func theSameHoldAgainIsOneQuestion() {
        let (m, box) = monitor()
        hold(m, 1); hold(m, 2); hold(m, 3)
        #expect(m.prompts.map(\.id) == [1] && m.prompts.first?.repeats == 2)
        m.respond(1, .allowOnce)
        #expect(m.prompts.isEmpty)
        #expect(Set(box.answers.map(\.0)) == [1, 2, 3] && box.answers.allSatisfy(\.1))
    }

    @Test func blockSettlesTheRepeatsToo() {
        let (m, box) = monitor()
        hold(m, 1); hold(m, 2)
        m.respond(1, .block)
        #expect(box.answers.count == 2 && box.answers.allSatisfy { !$0.1 && $0.2 == 60 })
    }

    @Test func anotherPatternIsItsOwnQuestion() {
        let (m, _) = monitor()
        hold(m, 1); hold(m, 2, url: "https://other.example.org")
        #expect(m.prompts.count == 2 && m.prompts.allSatisfy { $0.repeats == 0 })
    }

    /// Files of one pattern share a question, and the card names them. A secret's answer is about that file only.
    @Test func aSecretRepeatsOnlyItself() {
        let (m, _) = monitor()
        let root = NSHomeDirectory() + "/git/rh-app/src"            // never on disk: files there share a folder's pattern
        m.customPlaces = [CustomPlace(path: root, isFolder: true)]
        m.fileMode = .ask
        m.projectFacts = nil
        for (n, name) in ["a.ts", "b.ts", ".env", ".env", "server.pem"].enumerated() {
            let e = ActivityEvent(kind: .file, time: "12:00:00", pid: 80 + n, ppid: 9, name: "esbuild", proc: "/usr/local/bin/esbuild",
                                  target: root + "/" + name, extra: "r", parent: "/bin/zsh")
            m.handleAsk(ProtectionAsk(id: n + 1, event: e, area: .files, reason: "", group: nil,
                                      deadline: Date().addingTimeInterval(30)), status: .unclassified)
        }
        #expect(m.prompts.map(\.id) == [1, 3, 5] && m.prompts.map(\.repeats) == [1, 1, 0])
        #expect(m.prompts.map(\.alsoFiles) == [[root + "/b.ts"], [], []])
        #expect(ProtectionPromptView.repeated(m.prompts[0]) == "Asked 2 times while waiting. Your answer also covers b.ts.")
        #expect(ProtectionPromptView.repeated(m.prompts[1]) == "Asked 2 times while waiting. Your answer covers each one.")
        for id in [1, 3, 5] { m.respond(id, .blockOnce) }
    }

    /// Out of time: the collector decides each hold it keeps by the mode, the repeats included. None is let go here.
    @Test func noAnswerLetsNoRepeatGo() {
        let (m, box) = monitor()
        hold(m, 1); hold(m, 2)
        m.expire(1)
        #expect(m.prompts.isEmpty && box.answers.isEmpty && m.repeats.isEmpty)
    }
}
