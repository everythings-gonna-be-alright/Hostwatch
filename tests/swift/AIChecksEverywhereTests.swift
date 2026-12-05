import Foundation
import Testing
@testable import Hostwatch

/// The fast AI looks first at every new question: launches, file accesses, and now connections too.
@MainActor @Suite(.serialized) struct AIChecksEverywhere {
    func firewall(_ outcome: LiveAICheck.Outcome?) -> (FirewallMonitor, Recorder) {
        _ = TestEnv.ready
        let fw = FirewallMonitor(defaults: scratchDefaults("hw-aiall"),
                                 fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("aiall-\(UUID()).json"))
        let r = Recorder()
        fw.answer = { key, pass, ttl in r.answers.append((key, pass, ttl)) }
        fw.markPattern = { key, _ in r.marked.append(key) }
        fw.onAnswered = { _, _, _ in r.yours += 1 }
        fw.onAIAllowed = { _, note in r.allowed.append(note) }
        fw.aiChecks = { true }
        fw.aiCheck = { _ in outcome }
        fw.mode = .ask
        return (fw, r)
    }

    final class Recorder {
        var answers: [(String, Bool, TimeInterval)] = []
        var marked: [String] = []
        var yours = 0
        var allowed: [String] = []
    }

    /// Until `done`, up to 5 s: a fixed pause failed when the whole suite ran beside a release build.
    func settle(until done: () -> Bool) async {
        let end = Date().addingTimeInterval(5)
        while !done(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func aNewPatternIsStillLookedAt() {
        let e = ActivityEvent(kind: .file, time: "12:00:00", pid: 9, ppid: 1, name: "tool", proc: "/tmp/tool",
                              target: NSHomeDirectory() + "/.ssh/id_ed25519", extra: "r", parent: "/bin/zsh")
        let entry = SignatureEntry.seen(e)
        #expect(entry.id == e.signatureKey && entry.kind == .file && entry.status == .unclassified)
        #expect(entry.exampleTarget == e.target && entry.pattern.contains("SSH keys"))
    }

    /// A clear Safe lets the connection through this time: nothing decided, not your answer.
    @Test func aConnectionTheAIClearsGoesThroughOnce() async {
        let (fw, r) = firewall(.allow("A known update check."))
        fw.handleAsk(key: "k1", event: net("/Applications/App.app/Contents/MacOS/App", pid: 7, to: "93.184.216.34:443", host: "updates.example.com"))
        #expect(fw.prompts.first?.checking == true)
        #expect(FirewallQuestions.waiting(fw.prompts, held: []).isEmpty)          // a notice while it looks, no question
        await settle { fw.prompts.isEmpty && !r.allowed.isEmpty }
        #expect(fw.prompts.isEmpty && r.allowed == ["A known update check."])
        #expect(r.answers.count == 1 && r.answers[0].1 && r.answers[0].2 == 0)    // allowed once, nothing remembered
        #expect(r.marked.isEmpty && r.yours == 0)                                 // the pattern stays New, not in your log
    }

    /// Anything else is your question, with what the AI said on the card.
    @Test func aConnectionTheAIDoesntClearIsYourQuestion() async throws {
        let v = LocalVerdict(verdict: .suspicious, confidence: .medium, reason: "An unusual host for this app.")
        let (fw, r) = firewall(.ask("AI: suspicious.", verdict: v, limit: nil))
        fw.handleAsk(key: "k2", event: net("/Applications/App.app/Contents/MacOS/App", pid: 7, to: "203.0.113.9:8443", host: "x.example"))
        await settle { fw.prompts.first?.checking == false }
        let p = try #require(fw.prompts.first)
        #expect(!p.checking && p.aiVerdict == v && r.answers.isEmpty)
        #expect(FirewallQuestions.waiting(fw.prompts, held: []).count == 1)
        defer { fw.prompts.forEach { fw.resolve($0.id, allow: false, once: true) } }
    }

    @Test func noModelReadyMeansYouDecide() async throws {
        let (fw, _) = firewall(nil)
        fw.handleAsk(key: "k3", event: net("/Applications/App.app/Contents/MacOS/App", pid: 7, to: "93.184.216.34:443", host: "a.example"))
        await settle { fw.prompts.first?.aiNote != nil }
        #expect(try #require(fw.prompts.first).aiNote?.contains("No fast AI model") == true)
        defer { fw.prompts.forEach { fw.resolve($0.id, allow: false, once: true) } }
    }

    /// The notice: checking, then for a moment the outcome (allowed, or yours to answer), then gone.
    @Test func theNoticeSaysHowItEnded() {
        let n = AICheckNotices(defaults: scratchDefaults("hw-notices"))
        let a = AICheckNotices.Item(id: "n1", kind: .connection, name: "curl", path: "/usr/bin/curl",
                                    subject: "example.com:443", state: .checking)
        let b = AICheckNotices.Item(id: "p2", kind: .file, name: "tool", path: "/tmp/tool", subject: "~/.ssh/id_rsa", state: .checking)
        n.update([.connection], checking: [a], waiting: [:])
        n.update([.file], checking: [b], waiting: [:])
        #expect(n.items.map(\.id) == ["n1", "p2"])
        n.update([.connection], checking: [], waiting: ["n1": "The AI thinks it's suspicious."])
        #expect(n.items.first { $0.id == "n1" }?.state == .needsYou("The AI thinks it's suspicious."))
        #expect(n.items.first { $0.id == "p2" }?.state == .checking)              // another kind's check is untouched
        n.allowed(b, note: "Ordinary.")
        #expect(n.items.first { $0.id == "p2" }?.state == .allowed("Ordinary."))
        let v = LocalVerdict(verdict: .dangerous, confidence: .high, reason: "Reads keys.")
        #expect(AICheckNotices.summary(v, nil) == "The AI thinks it's dangerous, high confidence. Reads keys.")
        #expect(!AICheckNotices.summary(v, nil).contains(";"))
    }

    static let why = LiveAICheck.AIWhy(signs: ["python runs whatever it is told, so its Apple signature says nothing: judge the command"],
                                       trail: "iTerm › fish › Python", origin: "Started from iTerm, a terminal",
                                       risk: "Developer credentials: not a program expected there")

    /// The facts behind a verdict travel with it, and only to a question: an allowed one needs none.
    @Test func theWhyTravelsWithTheVerdict() {
        let v = LocalVerdict(verdict: .suspicious, confidence: .high, reason: "Python accesses cloud credentials.")
        guard case .ask(_, _, _, let why) = LiveAICheck.outcome(verdict: v, risk: .high, warned: true, refusal: nil, why: Self.why) else {
            Issue.record("expected a question"); return
        }
        #expect(why == Self.why)
        let safe = LocalVerdict(verdict: .safe, confidence: .high, reason: "Ordinary.")
        #expect(LiveAICheck.outcome(verdict: safe, risk: .normal, warned: false, refusal: nil, why: Self.why) == .allow("Ordinary."))
    }

    @Test func aConnectionQuestionShowsWhy() async throws {
        let v = LocalVerdict(verdict: .suspicious, confidence: .high, reason: "Odd host.")
        let (fw, _) = firewall(.ask("AI: suspicious.", verdict: v, limit: nil, why: Self.why))
        fw.handleAsk(key: "k4", event: net("/usr/bin/python3", pid: 8, to: "203.0.113.9:443", host: "y.example"))
        await settle { fw.prompts.first?.aiWhy != nil }
        #expect(try #require(fw.prompts.first).aiWhy == Self.why)
        defer { fw.prompts.forEach { fw.resolve($0.id, allow: false, once: true) } }
    }

    /// Your answer keeps what the AI said and why, in the Decision Log.
    @Test func yourAnswerKeepsTheAIsWhy() {
        let e = ActivityEvent(kind: .file, time: "12:00:00", pid: 9, ppid: 1, name: "Python", proc: "/usr/bin/python3",
                              target: NSHomeDirectory() + "/.config/gcloud/active_config", extra: "r", parent: "/bin/fish")
        var ask = ProtectionAsk(id: 1, event: e, area: .files, reason: "Developer credentials: not a program expected there",
                                group: "credentials", deadline: Date().addingTimeInterval(5))
        ask.aiVerdict = LocalVerdict(verdict: .suspicious, confidence: .high, reason: "Python accesses cloud credentials.")
        ask.aiWhy = Self.why
        let facts = DecisionFacts.protection(ask, place: "Developer credentials")
        #expect(facts.contains { $0.label == "AI said" && $0.value.hasPrefix("Suspicious, high confidence.") })
        #expect(facts.contains { $0.label == "Warning sign" && $0.value.hasPrefix("Python runs whatever") })
        #expect(facts.contains { $0.label == "Started" && $0.value == "Started from iTerm, a terminal" })
    }
}
