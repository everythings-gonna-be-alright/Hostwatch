import Foundation
import Testing
@testable import Hostwatch

/// Confirm with Touch ID (ADR 0047): what lets something through waits for your finger, and only that. Every test gives
/// its engine a gate of its own, never the real dialog.
@MainActor @Suite struct ConfirmWithTouchID {
    /// A switch and an answer, counting the times it asked.
    @MainActor final class Finger {
        var on: Bool
        var yes: Bool
        var asked: [String] = []
        init(on: Bool, yes: Bool) { self.on = on; self.yes = yes }
        var gate: PresenceGate {
            PresenceGate(isOn: { self.on }, ask: { self.asked.append($0); return self.yes })
        }
    }

    func settle() async { for _ in 0..<5 { await Task.yield() } }

    @Test func offChangesNothing() {
        let finger = Finger(on: false, yes: false)
        var ran = false
        finger.gate.then("x") { ran = true }
        #expect(ran && finger.asked.isEmpty)                   // at once, as before the switch existed
        #expect(!finger.gate.waits("x", confirmed: false) {})
    }

    @Test func onRunsOnlyAfterYourFinger() async {
        let yes = Finger(on: true, yes: true), no = Finger(on: true, yes: false)
        var ran: [String] = []
        yes.gate.then("allow") { ran.append("yes") }
        no.gate.then("allow") { ran.append("no") }
        #expect(ran.isEmpty)
        await settle()
        #expect(ran == ["yes"] && yes.asked == ["allow"] && no.asked == ["allow"])
        #expect(!yes.gate.waits("x", confirmed: true) {})      // the confirmed call goes through
    }

    func monitor(_ finger: Finger) -> (ProtectionMonitor, ProtectionQuestions) {
        _ = TestEnv.ready
        let suite = "presence-\(UUID().uuidString)"
        let m = ProtectionMonitor(defaults: scratchDefaults(suite),
                                  fileURL: FileManager.default.temporaryDirectory.appendingPathComponent(suite))
        m.answer = { _, _, _ in }
        m.launchMode = .ask
        m.presence = finger.gate
        let questions = ProtectionQuestions(protection: m) { e in
            LaunchChainReport(process: LaunchStep(pid: e.pid, ppid: e.ppid, path: e.target, args: e.args, source: .launch),
                              steps: [], broken: false, session: nil)
        }
        return (m, questions)
    }

    func ask(_ m: ProtectionMonitor, _ n: Int) {
        let path = "/usr/local/bin/tool\(n)"                         // a program each: not repeats of one question
        let e = ActivityEvent(kind: .exec, time: "12:00:00", pid: 5000 + n, ppid: 9, name: "curl", proc: path, target: path,
                              extra: "", parent: "/bin/zsh", args: "curl https://host\(n).example.com")
        m.handleAsk(ProtectionAsk(id: n, event: e, area: .launches, reason: "", group: nil,
                                  deadline: Date().addingTimeInterval(30)), status: .unclassified)
    }

    /// Return on a question is Allow Once: a program pressing it gets nowhere without your finger.
    @Test func allowWaitsBlockDoesNot() async {
        let finger = Finger(on: true, yes: false)
        let (m, _) = monitor(finger)
        ask(m, 1); ask(m, 2)
        m.respond(1, .allowOnce)
        await settle()
        #expect(m.prompts.map(\.id) == [1, 2] && finger.asked.count == 1)   // refused: still waiting
        m.respond(2, .blockOnce)
        #expect(m.prompts.map(\.id) == [1] && finger.asked.count == 1)      // Block never asks
        finger.yes = true
        m.respond(1, .allowOnce)
        await settle()
        #expect(m.prompts.isEmpty)
    }

    @Test func severalAllowedTogetherAskOnce() async {
        let finger = Finger(on: true, yes: true)
        let (m, questions) = monitor(finger)
        for n in 1...3 { ask(m, n) }
        questions.answer([1, 2, 3], .allowOnce)
        await settle()
        #expect(m.prompts.isEmpty && finger.asked == ["let 3 programs go on"])
    }

    @Test func aQuestionThatRanOutIsNotAnsweredLater() async {
        let finger = Finger(on: true, yes: true)
        let (m, _) = monitor(finger)
        ask(m, 1)
        m.respond(1, .alwaysAllow)
        m.expire(1)                                            // its deadline came while the dialog was up
        await settle()
        #expect(m.prompts.isEmpty && finger.asked.count == 1)
    }

    @Test func aConnectionWaitsForYourFinger() async throws {
        _ = TestEnv.ready
        let finger = Finger(on: true, yes: false)
        let fw = FirewallMonitor(prefs: scratchPrefs(), fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("presence-\(UUID()).json"))
        fw.presence = finger.gate
        var answers: [Bool] = []
        fw.answer = { _, allow, _ in answers.append(allow) }
        fw.markPattern = { _, _ in }
        fw.status = { _ in .unclassified }
        fw.mode = .ask
        fw.handleAsk(key: "k1", event: net("/Applications/Tool.app/Contents/MacOS/Tool", pid: 7, to: "93.184.216.34:443", host: "api.example.com"))
        let prompt = try #require(fw.prompts.first)
        fw.resolve(prompt.id, allow: true)
        await settle()
        #expect(fw.prompts.count == 1 && answers.isEmpty)
        fw.resolve(prompt.id, allow: false)
        #expect(fw.prompts.isEmpty && answers == [false])
    }

    /// Safe, or a block taken back, lowers risk and waits. Blocking from the window never does.
    @Test func onlyMarksThatLowerRiskWait() async {
        let finger = Finger(on: true, yes: false)
        let store = SignatureStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("presence-sig-\(UUID())"))
        store.presence = finger.gate
        let e = net("/Applications/Tool.app/Contents/MacOS/Tool", pid: 7, to: "93.184.216.34:443", host: "api.example.com")
        _ = store.observe(e)
        store.mark(.dangerous, keys: [e.signatureKey])
        #expect(store.status(forKey: e.signatureKey) == .dangerous && finger.asked.isEmpty)
        store.mark(.unclassified, keys: [e.signatureKey])
        store.mark(.safe, keys: [e.signatureKey])
        await settle()
        #expect(store.status(forKey: e.signatureKey) == .dangerous && finger.asked.count == 2)
    }

    @Test func aStepDownIsWeaker() {
        #expect(ProtectionConfirm.weakens(from: "strict", to: "ask"))
        #expect(ProtectionConfirm.weakens(from: "ask", to: "watch"))
        #expect(!ProtectionConfirm.weakens(from: "watch", to: "ask"))
        #expect(!ProtectionConfirm.weakens(from: "ask", to: "ask"))
    }
}
