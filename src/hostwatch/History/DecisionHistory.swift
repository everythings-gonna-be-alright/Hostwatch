import Foundation

/// What the Decision Log says about each pattern beyond its status today: answers that marked nothing, and decisions
/// you went back on. Rules and Pattern Composer learn from it. Only your own lines count, never the AI's or a timeout's.
struct DecisionHistory: Sendable {
    struct Tally: Equatable, Sendable {
        var allowOnce = 0
        var blockOnce = 0
        /// You turned it from Safe to Suspicious or Dangerous, or back.
        var reversed = 0
        var takenBack = 0
    }

    private(set) var byKey: [String: Tally] = [:]

    /// Same-way once-answers that make a decision of their own: at least this many, none the other way.
    static let repeatedAnswers = 3

    init(_ log: [LoggedDecision] = []) {
        for d in log where d.by == nil {
            guard let key = d.patternKey, !key.isEmpty else { continue }
            switch d.area {
            case .connection, .launch, .file:
                if d.action == "Allow Once" { byKey[key, default: Tally()].allowOnce += 1 }
                if d.action == "Block Once" { byKey[key, default: Tally()].blockOnce += 1 }
            case .pattern:
                if d.place.lowercased().hasPrefix("taken back") { byKey[key, default: Tally()].takenBack += 1; continue }
                let before = d.facts?.first { $0.label == "Before" }?.value
                let wasSafe = before == "Safe", wasStopped = before == "Suspicious" || before == "Dangerous"
                let isSafe = d.action == "Safe", isStopped = d.action == "Suspicious" || d.action == "Dangerous"
                if wasSafe && isStopped || wasStopped && isSafe { byKey[key, default: Tally()].reversed += 1 }
            default: break
            }
        }
    }

    func tally(_ key: String) -> Tally? { byKey[key] }

    /// You went back on it once: no list or rule decides it for you again.
    func doubted(_ key: String) -> Bool { byKey[key].map { $0.reversed > 0 || $0.takenBack > 0 } ?? false }

    /// What your once-answers decided without marking anything: true for allow, false for block. Nil when they are
    /// fewer than `repeatedAnswers` or went both ways.
    func answered(_ key: String) -> Bool? {
        guard let t = byKey[key] else { return nil }
        if t.allowOnce >= Self.repeatedAnswers, t.blockOnce == 0 { return true }
        if t.blockOnce >= Self.repeatedAnswers, t.allowOnce == 0 { return false }
        return nil
    }

    /// Every pattern your answers decided, with how many answers.
    var answeredKeys: [(key: String, allow: Bool, count: Int)] {
        byKey.keys.sorted().compactMap { key in
            answered(key).map { (key, $0, $0 ? byKey[key]!.allowOnce : byKey[key]!.blockOnce) }
        }
    }

    var doubtedKeys: [String] { byKey.keys.filter(doubted).sorted() }
}
