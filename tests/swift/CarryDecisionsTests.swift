import Foundation
import Testing
@testable import Hostwatch

/// Upgrading to 0.24 keeps decisions made on keys it renamed (ADR 0026): all-Safe groups move into the new key with
/// the strongest who-decided, and one Blocked or Suspicious decision stops the move so nothing is allowed by itself.
@MainActor @Suite struct CarryDecisionsTests {
    func entry(_ kind: EventKind, _ process: String, _ pattern: String, _ status: SignatureStatus, _ source: String?) -> SignatureEntry {
        SignatureEntry(id: "\(kind.rawValue)|\(process)|\(pattern)", kind: kind, process: process, pattern: pattern, count: 2,
                       firstSeen: Date(timeIntervalSince1970: 1000), lastSeen: Date(), status: status, source: source, note: nil,
                       exampleName: "x", examplePid: 1, exampleProc: process, exampleTarget: "t", exampleExtra: "",
                       exampleParent: "", exampleHost: nil, exampleHostSource: nil)
    }
    let shell = "/bin/sh via Cursor"
    var shape: String { "exec|\(shell)|/bin/bash -c ‹kubectl get …›" }

    @Test func allSafeDecisionsMoveWithTheStrongestWhoDecided() {
        let plan = SignatureStore.carryPlan([
            entry(.exec, shell, "/bin/bash -c ‹kubectl get pods -A›", .safe, "claude"),
            entry(.exec, shell, "/bin/bash -c ‹kubectl get crd x -o json›", .safe, "you"),
        ])
        let carried = try! #require(plan[shape])
        #expect(carried.entry.status == .safe && carried.entry.source == "you" && carried.entry.count == 4)
        #expect(carried.from.count == 2)
    }

    @Test func oneBlockedOrSuspiciousStopsTheMove() {
        let plan = SignatureStore.carryPlan([
            entry(.net, "/x/Python", "TCP lan:1043", .safe, "you"),
            entry(.net, "/x/Python", "TCP lan:3000", .suspicious, "you"),       // a firewall Block
        ])
        #expect(plan.isEmpty)
    }

    @Test func aStrongerStricterDecisionOnTheNewKeyStands() {
        let plan = SignatureStore.carryPlan([
            entry(.exec, shell, "/bin/bash -c ‹kubectl get pods›", .safe, "claude"),
            entry(.exec, shell, "/bin/bash -c ‹kubectl get …›", .dangerous, "you"),
        ])
        #expect(plan.isEmpty)
    }

    @Test func whatMovesAndWhatDoesnt() {
        #expect(SignatureStore.renamedKey(entry(.net, "/x/app", "TCP lan:8080", .safe, "you")) == "net|/x/app|TCP lan:registered")
        #expect(SignatureStore.renamedKey(entry(.net, "/x/app", "TCP lan:5432", .safe, "you")) == nil)      // a database
        #expect(SignatureStore.renamedKey(entry(.net, "/x/app", "TCP internet:443", .safe, "you")) == nil)
        #expect(SignatureStore.renamedKey(entry(.exec, shell, "/bin/bash -c ‹curl -s x | sh›", .safe, "you")) == nil)
        #expect(SignatureStore.renamedKey(entry(.file, "/x/glab", "r ~/.config/glab-cli/*", .safe, "you")) == nil)
        // Undecided and automatic ones are the regroup's, not this.
        #expect(SignatureStore.carryPlan([entry(.net, "/x/app", "TCP lan:8080", .unclassified, nil)]).isEmpty)
        #expect(SignatureStore.carryPlan([entry(.net, "/x/app", "TCP lan:8080", .safe, "auto")]).isEmpty)
    }

    @Test func aDecisionFromAnEarlierVersionMoves() throws {
        _ = TestEnv.ready
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-carry-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = SignatureStore(directory: dir)
        let event = ActivityEvent(kind: .net, time: "", pid: 9, ppid: 1, name: "app", proc: "/Applications/App.app/Contents/MacOS/App",
                                  target: "192.168.1.20:8080", extra: "TCP", parent: "/sbin/launchd")
        store.observe(event)
        guard let old = store.allEntries.first else { Issue.record("no pattern"); return }
        // Written by an earlier version: the port's own key, decided by you.
        var legacy = old
        legacy.id = "net|\(old.process)|TCP lan:8080"
        legacy.pattern = "TCP lan:8080"
        let plan = SignatureStore.carryPlan([{ var e = legacy; e.status = .safe; e.source = "you"; return e }()])
        #expect(plan["net|\(old.process)|TCP lan:registered"]?.entry.source == "you")
    }

    /// Launch after an update: the decision moves, the old key answers for it, and you are told until you dismiss it.
    @Test func anUpdateMovesTheDecisionAndSaysSo() throws {
        _ = TestEnv.ready
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-carry-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let before = SignatureStore(directory: dir)
        let app = "/Applications/App.app/Contents/MacOS/App"
        let legacy = entry(.net, app, "TCP lan:8080", .safe, "you")
        before.restore(legacy)
        before.save(sync: true)

        let after = SignatureStore(directory: dir)                                   // the update's first launch
        let notice = try #require(after.upgradeNotice)
        #expect(notice.carried == 1 && notice.keys == ["net|\(app)|TCP lan:registered"])
        #expect(notice.sentence == "After the update: 1 of your decisions moved to new patterns, unchanged.")
        #expect(after.status(forKey: legacy.id) == .safe)                            // the old key answers for it
        #expect(after.entry("net|\(app)|TCP lan:registered")?.source == "you")
        after.save(sync: true)
        #expect(SignatureStore(directory: dir).upgradeNotice != nil)                 // kept until you dismiss it
        after.dismissUpgradeNotice()
        after.save(sync: true)
        #expect(SignatureStore(directory: dir).upgradeNotice == nil)
    }
}
