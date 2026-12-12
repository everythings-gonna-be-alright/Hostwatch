import Foundation
import Testing
@testable import Hostwatch

/// The Decision Log teaches rules and Pattern Composer: answers that marked nothing, and decisions you went back on.
@Suite struct DecisionHistoryTests {
    let git = "/opt/homebrew/bin/git"

    func entry(_ pattern: String, _ status: SignatureStatus = .unclassified, source: String? = nil, kind: EventKind = .net) -> SignatureEntry {
        SignatureEntry(id: "\(kind.rawValue)|\(git)|\(pattern)", kind: kind, process: git, pattern: pattern, count: 9,
                       firstSeen: Date().addingTimeInterval(-7200), lastSeen: Date(), status: status, source: source, note: nil,
                       exampleName: "git", examplePid: 1, exampleProc: git, exampleTarget: "", exampleExtra: "", exampleParent: "")
    }

    func answer(_ key: String, _ action: String, by: LoggedDecision.By? = nil) -> LoggedDecision {
        LoggedDecision(date: Date(), area: .connection, action: action, subject: key, place: "Firewall question", patternKey: key, by: by)
    }

    func marked(_ key: String, _ action: String, before: String, place: String = "Patterns") -> LoggedDecision {
        LoggedDecision(date: Date(), area: .pattern, action: action, subject: key, place: place,
                       facts: [.init(label: "Before", value: before)], patternKey: key)
    }

    @Test func repeatedOnceAnswersDecideOnlyOneWayAndOnlyYours() {
        let h = DecisionHistory([answer("a", "Allow Once"), answer("a", "Allow Once"), answer("a", "Allow Once"),
                                 answer("b", "Allow Once"), answer("b", "Allow Once"), answer("b", "Allow Once"), answer("b", "Block Once"),
                                 answer("c", "Allow Once", by: .ai), answer("c", "Allow Once", by: .ai), answer("c", "Allow Once", by: .ai),
                                 answer("d", "Block Once"), answer("d", "Block Once"), answer("d", "Block Once")])
        #expect(h.answered("a") == true)
        #expect(h.answered("b") == nil)            // both ways
        #expect(h.answered("c") == nil)            // the AI's, not yours
        #expect(h.answered("d") == false)
        #expect(h.answeredKeys.map(\.key) == ["a", "d"])
    }

    @Test func reversalsAndTakeBacksAreDoubts() {
        let h = DecisionHistory([marked("a", "Suspicious", before: "Safe"), marked("b", "Safe", before: "Undecided"),
                                 marked("c", "Safe", before: "Dangerous"), marked("d", "Cleared", before: "Safe", place: "Taken back in Pattern Composer")])
        #expect(h.doubted("a") && !h.doubted("b") && h.doubted("c") && h.doubted("d"))
        #expect(h.tally("d")?.takenBack == 1)
    }

    @Test func aSafeRuleOverADoubtIsRefusedAndAnswersCount() {
        let a = entry("TCP github.com:443"), b = entry("TCP gitlab.com:443")
        let rule = LearnedRule(name: "git hosts", rationale: "", kind: .net, process: git, pattern: "TCP git*.com:443", action: .safe)
        let answers = DecisionHistory((0..<3).map { _ in answer(a.id, "Allow Once") })
        let quiet = RuleEvaluation.evaluate(rule, entries: [a, b], history: answers)
        #expect(quiet.answeredAgreeing == 1 && !quiet.warnings.contains("not based on any of your decisions"))
        let doubt = DecisionHistory([marked(b.id, "Suspicious", before: "Safe")])
        #expect(RuleEvaluation.evaluate(rule, entries: [a, b], history: doubt).problems.contains { $0.contains("changed your mind") })
    }

    @Test func composerLeavesYourDoubtsAndNotesYourPrecedent() {
        let safe = entry("TCP github.com:443", .safe, source: "you"), new = entry("TCP gitlab.com:443")
        let p = WorkloadRules.precedents([safe])
        #expect(WorkloadRules.history(new, p, DecisionHistory()).note == "You marked 1 like it Safe")
        #expect(WorkloadRules.history(new, p, DecisionHistory([marked(new.id, "Cleared", before: "Safe", place: "Taken back in Pattern Composer")])).left
                == "you took it back before")
        let stopped = WorkloadRules.precedents([entry("TCP evil.com:443", .dangerous, source: "you")])
        #expect(WorkloadRules.history(new, stopped, DecisionHistory()).left == "you marked 1 like it Suspicious or Dangerous")
        let otherKind = WorkloadRules.history(entry("r ~/x", kind: .file), p, DecisionHistory())   // a Safe connection says nothing of files
        #expect(otherKind.left == nil && otherKind.note == nil)
    }

    @Test func thePromptCarriesAnswersAndDoubts() {
        let a = entry("TCP github.com:443"), b = entry("TCP gitlab.com:443", .suspicious, source: "you")
        let text = RuleBook.prompt(decisions: [], rules: [], ignoredChains: [], answered: [(a, true, 4)], doubted: [b])
        #expect(text.contains("[safe, 4 answers]") && text.contains("No Safe rule may cover them") && text.contains("gitlab.com"))
    }
}
