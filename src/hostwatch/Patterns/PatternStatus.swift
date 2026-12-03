import Foundation

/// A pattern's status worked out away from the main actor, for scans of every pattern (Needs You): the store's
/// dictionaries are copied for free, and these give the same answers as `status(forKey:)` and `processRule`.
extension SignatureStore {
    var processRulesByKey: [String: SignatureEntry] { processRules }

    nonisolated static func processRule(_ kind: EventKind, _ process: String, in rules: [String: SignatureEntry]) -> SignatureEntry? {
        rules[SignatureBuilder.processRuleKey(kind: kind, process: process)]
            ?? rules[SignatureBuilder.processRuleKey(kind: kind, process: SignatureBuilder.programPath(process))]
    }

    /// A stored pattern's status, its own or a whole-process rule's: `status(forKey:)` for a key of the store.
    nonisolated static func status(of e: SignatureEntry, processRules: [String: SignatureEntry]) -> SignatureStatus {
        e.status != .unclassified ? e.status : processRule(e.kind, e.process, in: processRules)?.status ?? .unclassified
    }
}
