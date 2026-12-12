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

    /// A line written before details were kept still loads, without them.
    @Test func linesWithoutDetailsStillLoad() throws {
        let url = scratch()
        let old = #"{"id":"6F1C1E52-6D2B-4E0A-9B6F-1B2C3D4E5F60","date":"2026-11-30T05:00:00Z","area":"connection","action":"Block Once","subject":"curl → x.com:443","place":"Firewall question","allow":false}"#
        Vault.shared.appendLine(Data(old.utf8), to: url)
        let log = DecisionLog(fileURL: url)
        #expect(log.decisions.count == 1 && log.decisions[0].facts == nil && log.decisions[0].action == "Block Once")
    }

    @Test func detailsAreKeptAcrossLaunches() {
        let url = scratch()
        let log = DecisionLog(fileURL: url)
        log.recording = true
        var d = decision("Always Block")
        d.facts = [LoggedDecision.Fact(label: "Destination", value: "evil.example", data: true)]
        d.patternKey = "net|curl|evil"
        log.answered(d)
        let back = DecisionLog(fileURL: url).decisions.first
        #expect(back?.facts == d.facts && back?.patternKey == "net|curl|evil")
    }

    /// Marking a pattern says what it was before.
    @Test func aPatternDecisionKnowsItsStatusBefore() {
        let store = SignatureStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("dl-\(UUID())"))
        let e = ActivityEvent(kind: .exec, time: "12:00:00", pid: 7, ppid: 1, name: "curl", proc: "/usr/bin/curl",
                              target: "/usr/bin/curl", extra: "", parent: "/bin/zsh", args: "curl https://example.com")
        _ = store.observe(e)
        var seen: (SignatureStatus, [String: SignatureStatus])?
        store.onYouSet = { status, _, _, before in seen = (status, before) }
        store.set(.dangerous, keys: [e.signatureKey])
        #expect(seen?.0 == .dangerous && seen?.1[e.signatureKey] == .unclassified)
        let facts = DecisionFacts.pattern(store.entry(e.signatureKey), key: e.signatureKey, before: .unclassified, note: nil)
        #expect(facts.first?.value == "Undecided" && facts.contains { $0.label == "Pattern key" })
    }

    @Test func ruleLinesReadPlainly() {
        var r = AccessRule(kind: .network, target: "evil.example", program: "/usr/bin/curl", action: .block)
        #expect(DecisionFacts.line(r) == "curl → evil.example: block")
        r.on = false
        #expect(DecisionFacts.line(r).hasSuffix("(off)"))
        let g = ProtectedGroupSetting()
        #expect(!DecisionFacts.line(g).contains(";"))
    }

    @Test func aProtectionAnswerKeepsWhatItWantedAndWhy() {
        let e = ActivityEvent(kind: .file, time: "12:00:00", pid: 9, ppid: 1, name: "stealer", proc: "/tmp/stealer",
                              target: "\(NSHomeDirectory())/.ssh/id_ed25519", extra: "r", parent: "/bin/zsh")
        let ask = ProtectionAsk(id: 1, event: e, area: .files, reason: "reads your SSH keys", group: "ssh",
                                deadline: Date().addingTimeInterval(5))
        let facts = DecisionFacts.protection(ask, place: "SSH keys")
        #expect(facts.contains { $0.label == "Wanted to read" && $0.data })
        #expect(facts.contains { $0.label == "Why you were asked" && $0.value == "reads your SSH keys" })
        #expect(facts.contains { $0.label == "Protected place" && $0.value == "SSH keys" })
        #expect(facts.contains { $0.label == "Answered" && $0.value.hasPrefix("with ") })
    }

    /// What the AI let through, or what ran out of time, is in the log too, marked as not yours.
    @Test func decidedWithoutYouIsMarked() {
        let url = scratch()
        let log = DecisionLog(fileURL: url)
        log.recording = true
        var ai = decision("Allowed This Time", .file)
        ai.by = .ai
        log.withoutYou(ai)
        log.answered(decision("Block Once"))
        #expect(DecisionLog(fileURL: url).decisions.map(\.by) == [nil, .ai])
        let f = DecisionLogFilter()
        f.show = .withoutYou
        #expect(f.apply(log.decisions).map(\.action) == ["Allowed This Time"])
        f.show = .answers
        #expect(f.apply(log.decisions).map(\.action) == ["Block Once"])       // yours only
    }

    /// A question nobody answered in time reaches the log as decided without you.
    @Test func anUnansweredQuestionIsReported() {
        let suite = "dl-expire-\(UUID().uuidString)"
        let m = ProtectionMonitor(defaults: UserDefaults(suiteName: suite)!,
                                  fileURL: FileManager.default.temporaryDirectory.appendingPathComponent(suite))
        m.answer = { _, _, _ in }
        m.launchMode = .ask
        var expired: [ProtectionAsk] = []
        m.onExpired = { expired.append($0) }
        let e = ActivityEvent(kind: .exec, time: "12:00:00", pid: 4001, ppid: 9, name: "curl", proc: "/usr/bin/curl",
                              target: "/usr/bin/curl", extra: "", parent: "/bin/zsh", args: "curl https://x.example")
        m.handleAsk(ProtectionAsk(id: 5, event: e, area: .launches, reason: "", group: nil, deadline: Date()), status: .unclassified)
        m.expire(5)
        #expect(expired.map(\.id) == [5] && m.prompts.isEmpty)
    }
}

/// The page's rows are made once per change of the log, the search or the kind, and only as many as are shown.
@MainActor @Suite struct DecisionLogPageRows {
    private func decision(_ i: Int) -> LoggedDecision {
        LoggedDecision(date: Date(timeIntervalSince1970: 1_800_000_000 - Double(i) * 3600), area: .connection, action: "Always Allow", subject: "curl → host\(i).example.com")
    }

    @Test func onlyTheShownRowsWithDayHeadings() {
        let all = (0..<250).map(decision), view = DecisionLogFilter()
        let (rows, count) = view.lines(all)
        #expect(count == 250 && rows.count == DecisionLogFilter.page)
        #expect(rows[0].day != nil && rows.filter { $0.day != nil }.count >= DecisionLogFilter.page / 24)
        view.search = "HOST7.example"
        let found = view.lines(all)
        #expect(found.count == all.filter { $0.subject.contains("host7.") }.count && found.rows.allSatisfy { $0.decision.subject.contains("host7.") })
        view.search = ""
        view.limit += DecisionLogFilter.page
        #expect(view.lines(all).rows.count == 2 * DecisionLogFilter.page)
        let newer = [LoggedDecision(date: Date(timeIntervalSince1970: 1_800_000_100), area: .rule, action: "Added", subject: "a rule")] + all
        #expect(view.lines(newer).rows.first?.decision.subject == "a rule")          // a new decision isn't missed
    }
}
