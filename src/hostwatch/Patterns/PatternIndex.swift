import Foundation

/// What views ask the pattern store for on every redraw, worked out once per revision: the Rules tab asked every row
/// to scan all patterns each time the store published (every few seconds while events arrive), and stuttered with
/// thousands of them.
@MainActor
final class PatternIndex {
    fileprivate var byNote: (revision: Int, entries: [String: [SignatureEntry]])?
    fileprivate var yours: (revision: Int, count: Int)?
    fileprivate var baseline: (revision: Int, count: Int)?
}

extension SignatureStore {
    /// Decided patterns by their note ("Baseline: Slack", a learned rule's name).
    func decided(noted note: String) -> [SignatureEntry] {
        if index.byNote?.revision != revision {
            var grouped: [String: [SignatureEntry]] = [:]
            for e in entriesByKey.values where e.status != .unclassified { if let n = e.note { grouped[n, default: []].append(e) } }
            index.byNote = (revision, grouped)
        }
        return index.byNote?.entries[note] ?? []
    }

    /// How many patterns you decided yourself.
    /// How many patterns baseline rules trusted (the Rules page's status line reads it at every redraw).
    var baselineTrustedCount: Int {
        if index.baseline?.revision != revision { index.baseline = (revision, entriesByKey.values.filter { $0.source == "baseline" }.count) }
        return index.baseline?.count ?? 0
    }

    var yourDecisionCount: Int {
        if index.yours?.revision != revision { index.yours = (revision, entriesByKey.values.filter(Decision.isYours).count) }
        return index.yours?.count ?? 0
    }
}
