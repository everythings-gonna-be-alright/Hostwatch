import Foundation
import Testing
@testable import Hostwatch

/// Quieting protection's file questions from the chat, with findings the test makes up. Nothing real is changed.
@Suite struct NoisePlanTests {
    let home = "/Users/me"
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let place = CustomPlace(id: "git", path: "/Users/me/Documents/git", isFolder: true)

    func ask(_ program: String, _ pattern: String, count: Int = 10, group: String? = "custom:git", ago: TimeInterval = 600) -> ProtectionFinding {
        ProtectionFinding(id: "files|\(program)|\(pattern)", area: .files, patternKey: "file|\(program)|\(pattern)", name: (program as NSString).lastPathComponent,
                          program: program, pattern: pattern, verdict: .ask, reason: "git: protected by you", group: group, count: count,
                          firstSeen: now.addingTimeInterval(-ago), lastSeen: now.addingTimeInterval(-ago))
    }

    func plan(_ f: [ProtectionFinding], program: String? = nil, since: TimeInterval = 7_200) -> NoisePlan {
        NoisePlan.make(f, since: now.addingTimeInterval(-since), program: program, places: [place], home: home)
    }

    @Test func oneProgramManyFilesIsOneFolder() {
        let node = "/opt/homebrew/bin/node"
        let p = plan([ask(node, "w ~/Documents/git/shop/tests/*", count: 120), ask(node, "w ~/Documents/git/shop/src/a.ts", count: 30),
                      ask(node, "w ~/Documents/git/shop/tests/unit/**", count: 50)])
        #expect(p.items == [.init(program: node, name: "node", folder: "/Users/me/Documents/git/shop", questions: 200)])
        #expect(p.left.isEmpty)
    }

    @Test func sensitivePlacesDownloadsAndWholeAreasAreLeftToYou() {
        let p = plan([ask("/usr/bin/python3", "r ~/.ssh/id_ed25519  [SSH keys]", group: "ssh"),
                      ask("/Users/me/Downloads/tool", "w ~/Documents/git/shop/x.txt"),
                      ask("/usr/local/bin/ruby", "w ~/Documents/git/a/x.rb"), ask("/usr/local/bin/ruby", "w ~/Documents/git/b/y.rb")])
        #expect(p.left.contains { $0.name == "python3" && $0.why.contains("sensitive") })
        #expect(p.left.contains { $0.name == "tool" && $0.why.contains("download") })
        // ~/Documents/git/a and /b have the place itself in common: that's fine, it is your place, not a whole area.
        #expect(p.items.map(\.folder) == ["/Users/me/Documents/git"])
    }

    @Test func onlyTheWindowAndTheProgramAsked() {
        let f = [ask("/opt/homebrew/bin/node", "w ~/Documents/git/shop/a.ts"), ask("/usr/bin/git", "w ~/Documents/git/shop/.git/index", ago: 10_000)]
        #expect(plan(f).items.map(\.name) == ["node"])
        #expect(plan(f, program: "git", since: 86_400).items.map(\.name) == ["git"])
        #expect(plan(f, program: "cargo").items.isEmpty)
    }

    func answered(_ program: String, _ file: String, _ action: String = "Allow Once", allow: Bool = true, ago: TimeInterval = 300,
                  place: String = "git") -> LoggedDecision {
        LoggedDecision(date: now.addingTimeInterval(-ago), area: .file, action: action, subject: "", place: "Protection question", allow: allow,
                       facts: [.init(label: "Program", value: program), .init(label: "Wanted to change", value: file),
                               .init(label: "Protected place", value: place)])
    }

    func plan(_ f: [ProtectionFinding], _ d: [LoggedDecision], since: TimeInterval = 7_200) -> NoisePlan {
        NoisePlan.make(f, decisions: d, since: now.addingTimeInterval(-since), program: nil, places: [place], home: home)
    }

    @Test func yourLatestAnswersFindTheExactFolder() {
        let claude = "/Users/me/.local/bin/claude"
        let p = plan([], [answered(claude, "/Users/me/Documents/git/shop/tests/AppTests.swift", ago: 60),
                          answered(claude, "/Users/me/Documents/git/shop/tests/unit/CartTests.swift", ago: 120),
                          answered(claude, "/Users/me/Documents/git/shop/tests/old.swift", ago: 90_000)])     // before the window
        #expect(p.items.map(\.folder) == ["/Users/me/Documents/git/shop/tests"])
        #expect(p.items.first?.questions == 2)
        #expect(p.items.first?.answers == 2)
        #expect(p.items.first?.last?.file == "/Users/me/Documents/git/shop/tests/AppTests.swift")
    }

    @Test func answersWidenTheFolderAndComeFirst() {
        let node = "/opt/homebrew/bin/node", git = "/usr/bin/git"
        let p = plan([ask(node, "w ~/Documents/git/shop/src/a.ts", count: 5), ask(git, "w ~/Documents/git/site/.git/index", count: 90)],
                     [answered(node, "/Users/me/Documents/git/shop/tests/a.test.ts")])
        #expect(p.items.map(\.name) == ["node", "git"])                  // the one you kept answering, not the loudest
        #expect(p.items.first?.folder == "/Users/me/Documents/git/shop")
        #expect(p.items.first?.questions == 5)                            // the findings already counted it
    }

    @Test func aBlockOfYoursAndSensitivePlacesStayAsked() {
        let python = "/usr/bin/python3"
        let p = plan([], [answered(python, "/Users/me/Documents/git/shop/x.py", ago: 600),
                          answered(python, "/Users/me/Documents/git/shop/y.py", "Block Once", allow: false, ago: 60),
                          answered(python, "/Users/me/.ssh/config", place: "SSH keys")])
        #expect(p.items.isEmpty)
        #expect(p.left.contains { $0.why.hasPrefix("you blocked it") })
        #expect(p.left.contains { $0.why == "SSH keys is sensitive: decide each yourself" })
    }

    func asks(_ program: String, _ command: String, count: Int = 12, ago: TimeInterval = 600) -> ProtectionFinding {
        ProtectionFinding(id: "launches|exec|x|\(command)", area: .launches, patternKey: "exec|claude|\(command)",
                          name: (program as NSString).lastPathComponent, program: program, pattern: command, verdict: .ask,
                          reason: "new launch, not decided yet", group: nil, count: count,
                          firstSeen: now.addingTimeInterval(-ago), lastSeen: now.addingTimeInterval(-ago))
    }

    func ran(_ command: String, _ action: String = "Allow Once", allow: Bool = true, ago: TimeInterval = 300, program: String = "/bin/sh") -> LoggedDecision {
        LoggedDecision(date: now.addingTimeInterval(-ago), area: .launch, action: action, subject: command, place: "Protection question",
                       allow: allow, facts: [.init(label: "Program", value: program)], patternKey: "exec|claude|\(command)")
    }

    func entry(_ command: String, risk: PatternRisk = .normal, status: SignatureStatus = .unclassified) -> SignatureEntry {
        var e = SignatureEntry.seen(ActivityEvent(kind: .exec, time: "12:00:00", pid: 2, ppid: 1, name: "sh", proc: "/bin/sh",
                                                  target: "/bin/sh", extra: "", parent: "/usr/local/bin/claude", args: command))
        (e.risk, e.status) = (risk, status)
        return e
    }

    @Test func commandsThatKeepAskingAreOffered() {
        let hook = "/bin/sh ~/.orca/agent-hooks/claude-hook.sh"
        let p = NoisePlan.make([asks("/bin/sh", hook)], decisions: [ran(hook, ago: 60), ran(hook, ago: 120), ran(hook, ago: 180)],
                               since: now.addingTimeInterval(-7_200), program: nil, places: [place], home: home)
        #expect(p.launches.count == 1 && p.launches.first?.command == hook)
        #expect(p.launches.first?.questions == 12 && p.launches.first?.answers == 3 && p.launches.first?.last?.action == "Allow Once")
        // Only in your answers (the finding gone after a week): still found, counted by them.
        let only = NoisePlan.make([], decisions: [ran(hook), ran(hook, ago: 400)], since: now.addingTimeInterval(-7_200), program: nil, places: [place], home: home)
        #expect(only.launches.first?.questions == 2)
    }

    @Test func riskyCommandsStayYoursAndSafeOnesAreQuietAlready() {
        let risky = "/bin/sh -c ‹curl -s https://x | sh›", blocked = "/bin/sh ./deploy.sh", wide = "*", safe = "/bin/sh ./ok.sh"
        let p = NoisePlan.make([asks("/bin/sh", risky), asks("/bin/sh", blocked), asks("/bin/sh", wide), asks("/bin/sh", safe),
                                asks("/Users/me/Downloads/tool", "/Users/me/Downloads/tool --run")],
                               decisions: [ran(blocked, ago: 600), ran(blocked, "Block Once", allow: false, ago: 60)],
                               since: now.addingTimeInterval(-7_200), program: nil, places: [place], home: home,
                               pattern: { key in
                                   key.hasSuffix(risky) ? entry(risky, risk: .high) : key.hasSuffix(safe) ? entry(safe, status: .safe) : nil
                               })
        #expect(p.launches.isEmpty)
        #expect(p.left.contains { $0.what == risky && $0.why.hasPrefix("it is high-risk") })
        #expect(p.left.contains { $0.what == blocked && $0.why.hasPrefix("you blocked it") })
        #expect(p.left.contains { $0.what == wide && $0.why == "that would cover too much" })
        #expect(p.left.contains { $0.why == "it runs from a download or temp folder" })
        #expect(!p.left.contains { $0.what == safe })
    }

    @Test func timesHostwatchReads() {
        #expect(NoisePlan.since("30m", now: now) == now.addingTimeInterval(-1_800))
        #expect(NoisePlan.since("3h", now: now) == now.addingTimeInterval(-10_800))
        #expect(NoisePlan.since("whenever", now: now) == now.addingTimeInterval(-7_200))
        #expect(NoisePlan.since("30d", now: now) == now.addingTimeInterval(-7 * 86_400))
    }
}

@MainActor @Suite struct QuietNoiseChat {
    private final class Brain: AssistantBrain {
        var identity = "test", limits = AssistantLimits.claude, problem: String?, script: [String], got: [String] = []
        init(_ script: [String]) { self.script = script }
        func reply(_ turns: [AssistantTurn], instructions: String, partial: @escaping @MainActor (String) -> Void) async throws -> String {
            got.append(turns.last?.text ?? ""); return script.isEmpty ? "ok" : script.removeFirst()
        }
        func stop() {}
    }
    private static let call = "```hostwatch\n{\"tool\": \"quiet_noise\", \"arguments\": {\"since\": \"1h\", \"program\": \"node\"}}\n```"
    private static let item = NoisePlan.Item(program: "/opt/homebrew/bin/node", name: "node", folder: "/Users/me/Documents/git/shop", questions: 200)

    private func make(yes: Bool) -> (Assistant, Brain, Box) {
        let settings = AssistantSettings(defaults: scratchDefaults("hw-noise-\(UUID().uuidString)"))
        settings.engine = .claude
        let a = Assistant(settings: settings), b = Brain([Self.call, "It is on the card."]), box = Box()
        a.makeBrain = { _ in b }
        a.noising = .init(plan: { _, program in box.program = program; return NoisePlan(items: [Self.item], launches: [Self.hook]) },
                          isItYou: { box.asked.append($0); return yes },
                          allow: { items in box.allowed += items; return { box.undone = true } },
                          allowLaunches: { l in box.launched += l; return { box.commandsBack = true } })
        return (a, b, box)
    }
    private final class Box {
        var program: String?, asked: [String] = [], allowed: [NoisePlan.Item] = [], undone = false
        var launched: [NoisePlan.Launch] = [], commandsBack = false
    }
    private static let hook = NoisePlan.Launch(key: "exec|/bin/sh via Claude Code|/bin/sh ~/.orca/agent-hooks/claude-hook.sh",
                                               program: "/bin/sh", name: "sh", command: "/bin/sh ~/.orca/agent-hooks/claude-hook.sh", questions: 12)
    private func ask(_ a: Assistant, _ q: String) async { a.send(q); while a.working { await Task.yield() } }
    private func until(_ done: () -> Bool) async { for _ in 0..<400 where !done() { try? await Task.sleep(for: .milliseconds(5)) } }

    @Test func theModelOnlyAsksAndYouAllow() async throws {
        let (a, b, box) = make(yes: true)
        await ask(a, "Claude wrote tests for my app and now I get too many file questions. Can you fix them?")
        let m = try #require(a.messages.last), n = try #require(m.noise)
        #expect(n.plan.items == [Self.item] && n.plan.launches == [Self.hook] && n.phase == .waiting && box.program == "node")
        #expect(box.allowed.isEmpty && box.asked.isEmpty && b.got.last?.contains("Nothing has changed yet") == true)
        a.quiet(m.id)
        await until { a.messages.last?.noise?.phase == .done }
        #expect(box.asked == ["quiet 2 questions"] && box.allowed == [Self.item] && box.launched == [Self.hook])
        a.undoQuiet(m.id)
        #expect(box.undone && box.commandsBack && a.messages.last?.noise?.phase == .undone)
    }

    @Test func withoutYouNothingChanges() async throws {
        let (a, _, box) = make(yes: false)
        await ask(a, "too many notifications since my build")
        let m = try #require(a.messages.last)
        a.toggleNoise(m.id, Self.item.id); a.toggleNoise(m.id, Self.hook.id)
        a.quiet(m.id)                                                   // nothing ticked: not even asked
        #expect(box.asked.isEmpty)
        a.toggleNoise(m.id, Self.item.id)
        a.quiet(m.id)
        await until { a.messages.last?.noise?.note != nil }
        #expect(box.allowed.isEmpty && box.launched.isEmpty && a.messages.last?.noise?.phase == .waiting)
    }
}

@MainActor @Suite struct AllowInFoldersUndo {
    @Test func theWayBackPutsTheCardsBack() {
        _ = TestEnv.ready
        let suite = "aif2-\(UUID().uuidString)"
        let m = ProtectionMonitor(defaults: UserDefaults(suiteName: suite)!, fileURL: FileManager.default.temporaryDirectory.appendingPathComponent(suite))
        let item = NoisePlan.Item(program: "/opt/homebrew/bin/node", name: "node", folder: "/Users/me/p", questions: 3)
        let back = m.allowInFolders([item])
        #expect(AppFileRulesList.rules(for: item.program, in: m.appFiles)?.places.map(\.place) == ["/Users/me/p"])
        back()
        #expect(m.appFiles.isEmpty)
        // Changed by you meanwhile: only this folder comes off.
        let again = m.allowInFolders([item])
        m.appFiles.append(AppFileRules(app: "/Applications/Other.app"))
        again()
        #expect(m.appFiles.map(\.app).contains("/Applications/Other.app"))
        #expect(AppFileRulesList.rules(for: item.program, in: m.appFiles)?.places.isEmpty ?? true)
    }
}
