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

    func settle() async { try? await Task.sleep(for: .milliseconds(300)) }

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
        await settle()
        #expect(fw.prompts.isEmpty && r.allowed == ["A known update check."])
        #expect(r.answers.count == 1 && r.answers[0].1 && r.answers[0].2 == 0)    // allowed once, nothing remembered
        #expect(r.marked.isEmpty && r.yours == 0)                                 // the pattern stays New, not in your log
    }

    /// Anything else is your question, with what the AI said on the card.
    @Test func aConnectionTheAIDoesntClearIsYourQuestion() async throws {
        let v = LocalVerdict(verdict: .suspicious, confidence: .medium, reason: "An unusual host for this app.")
        let (fw, r) = firewall(.ask("AI: suspicious.", verdict: v, limit: nil))
        fw.handleAsk(key: "k2", event: net("/Applications/App.app/Contents/MacOS/App", pid: 7, to: "203.0.113.9:8443", host: "x.example"))
        await settle()
        let p = try #require(fw.prompts.first)
        #expect(!p.checking && p.aiVerdict == v && r.answers.isEmpty)
        #expect(FirewallQuestions.waiting(fw.prompts, held: []).count == 1)
        defer { fw.prompts.forEach { fw.resolve($0.id, allow: false, once: true) } }
    }

    @Test func noModelReadyMeansYouDecide() async throws {
        let (fw, _) = firewall(nil)
        fw.handleAsk(key: "k3", event: net("/Applications/App.app/Contents/MacOS/App", pid: 7, to: "93.184.216.34:443", host: "a.example"))
        await settle()
        #expect(try #require(fw.prompts.first).aiNote?.contains("No fast AI model") == true)
        defer { fw.prompts.forEach { fw.resolve($0.id, allow: false, once: true) } }
    }

    /// The notice: checking, then for a moment the outcome (allowed, or yours to answer), then gone.
    @Test func theNoticeSaysHowItEnded() {
        let n = AICheckNotices()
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
}
