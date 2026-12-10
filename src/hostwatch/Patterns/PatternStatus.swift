import Foundation

/// Patterns by status: counts, and a pattern's status worked out away from the main actor for scans of every pattern
/// (Needs You), where the store's dictionaries are copied for free and give the same answers as `status(forKey:)`.
extension SignatureStore {
    /// "Everything this program does is Safe" is the widest pattern there is: never for any program
    /// (Suspicious or Dangerous for a whole program is fine: that only flags more).
    static func canTrustWholeProcess(_ process: String) -> Bool { false }

    var processRulesByKey: [String: SignatureEntry] { processRules }

    nonisolated static func processRule(_ kind: EventKind, _ process: String, in rules: [String: SignatureEntry]) -> SignatureEntry? {
        rules[SignatureBuilder.processRuleKey(kind: kind, process: process)]
            ?? rules[SignatureBuilder.processRuleKey(kind: kind, process: SignatureBuilder.programPath(process))]
    }

    /// A stored pattern's status, its own or a whole-process rule's: `status(forKey:)` for a key of the store.
    nonisolated static func status(of e: SignatureEntry, processRules: [String: SignatureEntry]) -> SignatureStatus {
        e.status != .unclassified ? e.status : processRule(e.kind, e.process, in: processRules)?.status ?? .unclassified
    }

    // MARK: Counts

    func count(_ status: SignatureStatus) -> Int {
        entriesByKey.values.filter { self.status(forKey: $0.id) == status }.count
    }

    var total: Int { entriesByKey.count }

    func newHighRiskCount() -> Int {
        entriesByKey.values.filter { $0.risk == .high && status(forKey: $0.id) == .unclassified }.count
    }

    /// High-risk first, then most recent.
    func unclassifiedForReview(limit: Int) -> [SignatureEntry] {
        entriesByKey.values
            .filter { status(forKey: $0.id) == .unclassified }
            .sorted { $0.risk != $1.risk ? $0.risk > $1.risk : $0.lastSeen > $1.lastSeen }
            .prefix(limit)
            .map { $0 }
    }
}
