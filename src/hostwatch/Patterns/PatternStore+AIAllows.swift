import Foundation

/// The AI's repeated allows stick (ADR 0051). Each time the live check lets a New pattern through by itself (a sure Safe,
/// no warning sign, not high risk, nothing `aiSafeRefusal` keeps from an AI), it counts. The third in a row makes it
/// the AI's decision: Safe, recorded as the AI's, below you and your rules. A doubt in between starts the count again.
extension SignatureStore {
    static let aiAllowsToDecide = 3

    /// The AI let it through once more. True when that made it the AI's decision.
    @discardableResult
    func aiAllowed(_ key: String, note: String, source: String = "on-device") -> Bool {
        let key = resolve(key)
        guard var e = entry(key), status(forKey: key) == .unclassified else { return false }
        let n = (e.aiAllows ?? 0) + 1
        e.aiAllows = n
        replace(e)
        guard n >= Self.aiAllowsToDecide, e.risk != .high, e.reopened == nil,
              SignatureBuilder.aiSafeRefusal(e, code: aiRefusalCode) == nil else { return false }
        set(.safe, keys: [key], source: source, note: "allowed \(n) times in a row by AI: \(note)")
        return true
    }

    /// The AI wasn't sure, or wasn't allowed to say Safe alone: the count starts again.
    func aiDoubted(_ key: String) {
        let key = resolve(key)
        guard var e = entry(key), e.aiAllows != nil else { return }
        e.aiAllows = nil
        replace(e)
    }
}
