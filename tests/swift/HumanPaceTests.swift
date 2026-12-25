import Foundation
import Testing
@testable import Hostwatch

/// Questions at a human pace (ADR 0049): while you answer, the others wait for you; a folder's burst is one answer;
/// three programs let into one folder offer your developer tools there.
@MainActor @Suite(.serialized) struct HumanPace {
    final class Box { var answers: [Int: Bool] = [:]; var deferred: [Int] = [] }

    func monitor() -> (ProtectionMonitor, Box, ProtectionReactive.Signals) {
        _ = TestEnv.ready
        let (m, s) = ProtectionReactive().monitor(path: "/usr/bin/curl")
        let box = Box()
        m.answer = { id, allow, _ in box.answers[id] = allow }
        m.deferHold = { box.deferred.append($0) }
        m.launchMode = .ask
        return (m, box, s)
    }

    /// A launch the collector holds, its own pattern each, due in `seconds`.
    func hold(_ m: ProtectionMonitor, _ id: Int, in seconds: TimeInterval = 10) {
        let e = ActivityEvent(record: ["kind": "exec", "pid": 6000 + id, "ppid": 9, "name": "curl", "proc": "/usr/bin/curl",
                                       "target": "/usr/bin/curl", "parent": "/usr/local/bin/runner\(id)", "args": "curl x"])!
        m.handleAsk(ProtectionAsk(id: id, event: e, area: .launches, reason: "", group: nil,
                                  deadline: Date().addingTimeInterval(seconds)), status: .unclassified)
    }

    @Test func withoutYouTheClockRunsAsBefore() {
        let (m, box, _) = monitor()
        hold(m, 1)
        m.tick(now: Date().addingTimeInterval(11))
        #expect(m.prompts.isEmpty && box.deferred.isEmpty)
    }

    @Test func whileYouAnswerAHeldQuestionIsPausedInstead() {
        let (m, box, s) = monitor()
        hold(m, 1); hold(m, 2)
        m.respond(1, .blockOnce)                                    // you're answering
        let soon = Date().addingTimeInterval(9.5)
        #expect(m.nextDue(now: Date())! <= soon)
        m.tick(now: soon)
        #expect(box.deferred == [2] && m.prompts.map(\.id) == [2])  // the collector lets it go and reports it late
        m.collectorLate(id: 2, pid: 6002)
        #expect(m.prompts.first?.reactive == true && s.sent.last?.1 == SIGSTOP)
        m.lastAnswer = Date().addingTimeInterval(31)                 // still answering: the pause waits too
        m.tick(now: Date().addingTimeInterval(31))
        #expect(m.prompts.count == 1)
    }

    @Test func notPastTheProgramsThatCanBePaused() {
        let (m, box, _) = monitor()
        for pid in 1...ReactiveEnforcer.maxPaused { _ = m.engine.pause(pid: 100 + pid, path: "/usr/bin/curl") }
        hold(m, 1); hold(m, 2)
        m.respond(1, .blockOnce)
        m.tick(now: Date().addingTimeInterval(9.5))
        #expect(box.deferred.isEmpty)                               // blocked at its deadline, as before
        m.tick(now: Date().addingTimeInterval(10.5))
        #expect(m.prompts.isEmpty)
    }

    @Test func noLongerThanTheLongestPause() {
        let (m, _, _) = monitor()
        hold(m, 1); hold(m, 2)
        m.respond(1, .blockOnce)
        m.collectorLate(id: 2, pid: 6002)
        let late = Date().addingTimeInterval(ReactiveEnforcer.longestPause + 1)
        m.lastAnswer = late
        m.tick(now: late)
        #expect(m.prompts.isEmpty)
    }

    @Test func strictIsBlockedAtTheDeadline() {
        let (m, box, _) = monitor()
        m.launchMode = .strict
        let e = ProtectionReactive().launch("/usr/bin/curl")
        let ask = ProtectionAsk(id: 9, event: e, area: .launches, reason: "", group: nil, deadline: Date())
        m.lastAnswer = Date()
        #expect(!m.mayWait(ask) && box.deferred.isEmpty)
    }

    @Test func aStopEndsTheOtherQuestionsAboutThatProgram() {
        let (m, _, s) = monitor()
        var a = ProtectionReactive().launch("/usr/bin/curl")
        var b = ActivityEvent(kind: .exec, time: "12:00:00", pid: a.pid, ppid: 9, name: "curl", proc: a.proc, target: a.target,
                              extra: "", parent: "/usr/local/bin/other")          // another starter: another pattern
        m.consider(&a, status: .unclassified)
        m.consider(&b, status: .unclassified)                       // one program, two questions
        #expect(m.prompts.count == 2 && s.sent.map(\.1) == [SIGSTOP])
        m.respond(m.prompts[0].id, .blockOnce)
        #expect(m.prompts.isEmpty && s.sent.map(\.1) == [SIGSTOP, SIGKILL])
    }

    /// Another program waiting on the same question wasn't stopped: it takes the question over.
    @Test func aStopLeavesOtherProgramsTheirQuestion() {
        let (m, _, s) = monitor()
        func launch(_ pid: Int, _ parent: String) -> ActivityEvent {
            ActivityEvent(kind: .exec, time: "12:00:00", pid: pid, ppid: 9, name: "curl", proc: "/usr/bin/curl", target: "/usr/bin/curl",
                          extra: "", parent: parent)
        }
        var a = launch(71, "/bin/zsh"), b = launch(71, "/usr/local/bin/other")
        m.consider(&a, status: .unclassified)
        m.consider(&b, status: .unclassified)                       // one program, two questions
        #expect(m.prompts.count == 2)
        var repeated = ProtectionAsk(id: 900, event: launch(72, "/usr/local/bin/other"), area: .launches, reason: "", group: nil, deadline: Date())
        repeated.reactive = true
        #expect(m.engine.pause(pid: 72, path: "/usr/bin/curl"))
        m.join(repeated, to: m.prompts[1].id)
        m.respond(m.prompts[0].id, .blockOnce)
        #expect(m.prompts.map(\.id) == [900] && m.prompts.first?.repeats == 0 && (m.prompts.first?.deadline ?? .distantPast) > Date())
        #expect(!s.sent.contains { $0.0 == 72 && $0.1 == SIGKILL })
        m.respond(900, .allowOnce)
        #expect(s.sent.contains { $0.0 == 72 && $0.1 == SIGCONT })
    }

    /// Letting it go would run it on: a terminal, another user's program.
    @Test func whatCantBePausedIsNotLetGo() {
        let (m, box, _) = monitor()
        m.engine.inspect = { _ in ProcessFacts(uid: 0, path: "/usr/bin/curl") }
        hold(m, 1); hold(m, 2)
        m.respond(1, .blockOnce)
        #expect(!m.waitsForYou(m.prompts[0]))                       // the card counts down
        m.tick(now: Date().addingTimeInterval(9.5))
        #expect(box.deferred.isEmpty && m.prompts.map(\.id) == [2])
    }

    @Test func whatWentOnUnpausedIsLogged() {
        let (m, _, _) = monitor()
        var logged: [ProtectionAsk] = []
        m.onExpired = { logged.append($0) }
        hold(m, 1)
        m.engine.inspect = { _ in nil }                             // gone, or not pausable, when the word comes
        m.collectorLate(id: 1, pid: 6001)
        #expect(m.prompts.isEmpty && logged.map(\.id) == [1] && logged.first?.reactive == true)
        #expect(m.findings.values.contains { $0.reason.contains("couldn't be paused") && !$0.enforced })
    }

    /// Block pressed after the collector let it go, before its word came: the program is stopped when it does.
    @Test func aBlockDuringTheHandOverStopsIt() {
        let (m, box, s) = monitor()
        hold(m, 1); hold(m, 2)
        m.respond(1, .allowOnce)
        m.tick(now: Date().addingTimeInterval(9.5))
        #expect(box.deferred == [2])
        m.respond(2, .blockOnce)
        m.collectorLate(id: 2, pid: 6002)
        #expect(s.sent.contains { $0.0 == 6002 && $0.1 == SIGKILL })
        m.collectorLate(id: 1, pid: 6001)                           // the one you allowed goes on
        #expect(!s.sent.contains { $0.0 == 6001 })
    }

    @Test func aSecretIsHeldNotLetGo() {
        let (m, _, _) = monitor()
        m.fileMode = .ask
        for path in [NSHomeDirectory() + "/.ssh/id_ed25519", "/Users/me/git/app/.env"] {
            #expect(!m.mayWait(file(1, "/usr/local/bin/tool", path)), "\(path)")
        }
        #expect(m.mayWait(file(1, "/usr/local/bin/tool", "/Users/me/git/app/a.ts")))
    }

    @Test func aProgramGoesOnWhenItsLastQuestionIsAnswered() {
        let (m, _, s) = monitor()
        #expect(m.engine.pause(pid: 77, path: "/usr/bin/curl") && m.engine.pause(pid: 77, path: "/usr/bin/curl"))
        m.engine.release(pid: 77, path: "/usr/bin/curl", stop: false)
        #expect(s.sent.map(\.1) == [SIGSTOP])
        m.engine.release(pid: 77, path: "/usr/bin/curl", stop: false)
        #expect(s.sent.map(\.1) == [SIGSTOP, SIGCONT] && m.engine.pausedCount == 0)
    }

    // MARK: A folder's burst

    func file(_ id: Int, _ program: String, _ target: String) -> ProtectionAsk {
        let e = ActivityEvent(kind: .file, time: "12:00:00", pid: 50 + id, ppid: 9, name: (program as NSString).lastPathComponent,
                              proc: program, target: target, extra: "r", parent: "/bin/zsh")
        return ProtectionAsk(id: id, event: e, area: .files, reason: "", group: nil, deadline: Date().addingTimeInterval(30))
    }

    @Test func threeInOneFolderAreOneAnswer() {
        let p = "/Users/me/git/app"
        let waiting = [file(1, "/opt/esbuild", p + "/src/a.ts"), file(2, "/opt/tsc", p + "/src/b.ts"),
                       file(3, "/opt/vite", p + "/c.json"), file(4, "/opt/vite", "/Users/me/other/d")]
        #expect(ProtectionQuestions.burst(of: waiting[0], in: waiting, folders: [p + "/src", p])?.0 == p)
        #expect(ProtectionQuestions.burst(of: waiting[0], in: waiting, folders: [p + "/src", p])?.1.map(\.id) == [1, 2, 3])
        #expect(ProtectionQuestions.burst(of: waiting[0], in: Array(waiting.prefix(2)), folders: [p]) == nil)
        // A secret and a shell keep their own question.
        let mixed = waiting + [file(5, "/opt/vite", p + "/.env"), file(6, "/bin/zsh", p + "/e.ts")]
        let ordinary: (ProtectionAsk) -> Bool = { ProtectionMonitor.isDeveloperTool($0.event.proc, quarantined: { _ in false }) }
        #expect(ProtectionQuestions.burst(of: mixed[0], in: mixed, folders: [p], together: ordinary)?.1.map(\.id) == [1, 2, 3])
        #expect(ProtectionQuestions.burst(of: mixed[4], in: mixed, folders: [p], together: ordinary) == nil)
        #expect(ProtectionQuestions.burst(of: mixed[5], in: mixed, folders: [p], together: ordinary) == nil)
    }

    // MARK: Your developer tools in a project

    @Test func developerToolsAreNotShellsInterpretersOrDownloads() {
        #expect(ProtectionMonitor.isDeveloperTool("/Users/me/git/app/node_modules/@esbuild/darwin-arm64/bin/esbuild", quarantined: { _ in false }))
        #expect(!ProtectionMonitor.isDeveloperTool("/usr/bin/python3", quarantined: { _ in false }))
        #expect(!ProtectionMonitor.isDeveloperTool("/opt/homebrew/bin/node", quarantined: { _ in false }))
        #expect(!ProtectionMonitor.isDeveloperTool("/bin/zsh", quarantined: { _ in false }))
        #expect(!ProtectionMonitor.isDeveloperTool(NSHomeDirectory() + "/Downloads/tool", quarantined: { _ in false }))
        #expect(!ProtectionMonitor.isDeveloperTool("/Users/me/bin/tool", quarantined: { _ in true }))
    }

    @Test func threeProgramsInAFolderOfferYourToolsThere() async {
        let (m, box, _) = monitor()
        let root = FileManager.default.temporaryDirectory.path + "/pace-\(UUID().uuidString)"
        m.customPlaces = [CustomPlace(path: root, isFolder: true)]
        m.fileMode = .ask
        for (n, tool) in ["esbuild", "tsc", "vite", "swc"].enumerated() {
            m.handleAsk(file(n + 1, "/usr/local/bin/\(tool)", root + "/app/\(tool).txt"), status: .unclassified)
        }
        try? await Task.sleep(for: .milliseconds(300))
        for id in 1...3 { m.respond(id, .allowFolder(root + "/app")) }
        guard let fourth = m.prompts.first(where: { $0.id == 4 }) else { Issue.record("not asked"); return }
        #expect(m.toolsOffer(fourth)?.folder == root + "/app" && m.toolsOffer(fourth)?.programs == 3)
        m.allowTools(in: root + "/app")
        #expect(m.prompts.isEmpty && box.answers[4] == true)
        m.handleAsk(file(5, "/usr/local/bin/rollup", root + "/app/x"), status: .unclassified)
        #expect(box.answers[5] == true && m.prompts.isEmpty)        // until you quit, without a question
        m.handleAsk(file(6, "/usr/bin/python3", root + "/app/x"), status: .unclassified)
        #expect(box.answers[6] == nil)                               // an interpreter is still asked
        m.handleAsk(file(7, "/usr/local/bin/rollup", root + "/app/.env"), status: .unclassified)
        #expect(box.answers[7] == nil && m.prompts.first { $0.id == 7 }.map { m.toolsOffer($0) == nil } == true)   // so is a secret
        for id in [6, 7] { m.respond(id, .blockOnce) }
    }
}
