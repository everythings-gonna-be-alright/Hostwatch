import Foundation
import Testing
@testable import Hostwatch

/// Protection ▸ Decision Log: what you decided, when, kept across launches, each decision once.
@MainActor @Suite struct DecisionLogRecording {
    func scratch() -> URL {
        _ = TestEnv.ready
        return FileManager.default.temporaryDirectory.appendingPathComponent("decisions-\(UUID().uuidString).jsonl")
    }

    func decision(_ action: String, _ area: LoggedDecision.Area = .connection) -> LoggedDecision {
        LoggedDecision(date: Date(), area: area, action: action, subject: "curl → example.com:443", place: "Firewall question")
    }

    @Test func keptAcrossLaunchesNewestFirst() {
        let url = scratch()
        let log = DecisionLog(fileURL: url)
        log.recording = true
        log.changed(decision("Safe", .pattern))
        log.changed(decision("Added", .rule))
        let reopened = DecisionLog(fileURL: url)
        #expect(reopened.decisions.map(\.action) == ["Added", "Safe"])
        #expect(!Vault.isPlainFile(url))                       // sealed, like every Hostwatch file
    }

    /// Always Allow marks the pattern and may add a rule in the same turn: one line, the answer.
    @Test func anAnswersOwnEffectsAreNotListedAgain() async {
        let log = DecisionLog(fileURL: scratch())
        log.recording = true
        log.answered(decision("Always Allow"))
        log.changed(decision("Safe", .pattern))                 // what the answer set off
        log.answered(decision("Block Once"))                     // another answer in the same batch still counts
        #expect(log.decisions.map(\.action) == ["Block Once", "Always Allow"])
        try? await Task.sleep(for: .milliseconds(50))            // the next turn: your own changes count again
        log.changed(decision("Suspicious", .pattern))
        #expect(log.decisions.first?.action == "Suspicious")
    }

    @Test func nothingIsRecordedWhileTheAppSetsItselfUp() {
        let log = DecisionLog(fileURL: scratch())
        log.changed(decision("Changed", .rule))
        #expect(log.decisions.isEmpty)
    }

    @Test func rulesCompareByID() {
        struct R: Equatable { let id: Int; var on: Bool }
        let changes = DecisionDiff.changes([R(id: 1, on: true), R(id: 2, on: true)], [R(id: 2, on: false), R(id: 3, on: true)], id: \.id)
        #expect(changes.map { "\($0.0.id) \($0.1)" } == ["2 Changed", "3 Added", "1 Removed"])
        #expect(DecisionDiff.changes(["ssh": 1], ["ssh": 2, "keys": 1]).map { "\($0.0) \($0.1)" } == ["keys Added", "ssh Changed"])
    }

    @Test func theFilterFindsByWordAndKind() {
        let f = DecisionLogFilter()
        let all = [decision("Always Block"), decision("Safe", .pattern), decision("Ask", .mode)]
        f.show = .answers
        #expect(f.apply(all).map(\.action) == ["Always Block"])
        f.show = .all
        f.search = "ask"
        #expect(f.apply(all).map(\.action) == ["Ask"])
    }
}
