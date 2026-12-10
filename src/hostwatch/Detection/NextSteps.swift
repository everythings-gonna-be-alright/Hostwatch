import Foundation

/// What most often came next in published attacks. Information only: it changes no score, severity or rule.
/// Counting what followed the last step beats always naming the most common steps, and matching whole attacks
/// did no better than counting (ADR 0034).
struct NextStep: Equatable, Sendable {
    let technique: AttackTechnique
    /// Attacks where it came right after the story's last step, out of those that have that step and went on.
    let attacks: Int
    let of: Int
}

enum NextSteps {
    /// Fewer attacks than this is a guess, not a pattern.
    static let support = 3

    /// Up to three, the most frequent first. Nothing for a story with fewer than two techniques, or when too few
    /// attacks agree.
    static func likely(after seen: [AttackTechnique], limit: Int = 3, in attacks: [KnownAttack] = KnownAttack.all) -> [NextStep] {
        guard seen.count >= 2, let last = seen.last else { return [] }
        let followed = attacks.compactMap { a -> AttackTechnique? in
            guard let i = a.steps.firstIndex(of: last), i + 1 < a.steps.count else { return nil }
            return a.steps[i + 1]
        }
        return Dictionary(grouping: followed.filter { !seen.contains($0) }, by: { $0 })
            .filter { $0.value.count >= support }
            .map { NextStep(technique: $0.key, attacks: $0.value.count, of: followed.count) }
            .sorted { ($0.attacks, $1.technique.id) > ($1.attacks, $0.technique.id) }
            .prefix(limit).map { $0 }
    }
}
