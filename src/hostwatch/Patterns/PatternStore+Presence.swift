import Foundation

/// Marks made in the window. One that lowers risk (Safe, or a block taken back) waits for Touch ID when you turned it on
/// (ADR 0047): software clicking Mark Safe for you is what it stops. Engines, rules and the checks that already asked
/// call `set`.
extension SignatureStore {
    func mark(_ status: SignatureStatus, keys: [String], note: String? = nil) {
        guard lowersRisk(status, keys: keys) else { set(status, keys: keys, note: note); return }
        let what = keys.count == 1 ? "a pattern" : "\(keys.count) patterns"
        presence.then("mark \(what) \(status.title)") { [weak self] in self?.set(status, keys: keys, note: note) }
    }

    /// The same for a whole process.
    func markProcess(_ status: SignatureStatus, kind: EventKind, process: String) {
        let key = SignatureBuilder.processRuleKey(kind: kind, process: process)
        let was = processRule(kind, process)?.status ?? .unclassified
        guard Self.risk(status) < Self.risk(was) || status == .safe, !key.isEmpty else {
            setProcessRule(status, kind: kind, process: process); return
        }
        presence.then("mark all of \(process) \(status.title)") { [weak self] in
            self?.setProcessRule(status, kind: kind, process: process)
        }
    }

    func lowersRisk(_ status: SignatureStatus, keys: [String]) -> Bool {
        status == .safe || keys.contains { Self.risk(status) < Self.risk(self.status(forKey: $0)) }
    }

    static func risk(_ s: SignatureStatus) -> Int {
        switch s {
        case .safe: 0
        case .unclassified: 1
        case .suspicious: 2
        case .dangerous: 3
        }
    }
}
