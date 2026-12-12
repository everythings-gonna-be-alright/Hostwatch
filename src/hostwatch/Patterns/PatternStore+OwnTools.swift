import Foundation

/// Your decision on a tool's pattern counts for all your own tools: a terminal, an editor or a verified coding agent
/// (ADR 0019 keeps the origin in the pattern). "Python via iTerm reads ~/.aws/cli/cache/*.json" decided by you
/// answers "Python via Terminal" and "Python via Claude Code" too, the same pattern from another of your tools.
/// Never from or onto an unnamed origin or another app, and never over a decision of yours. source:
/// docs/adr/0041-one-decision-per-command.md
extension SignatureStore {
    /// Who a pattern may name when it is one of your own tools: the terminals and editors a shell runs in, and Claude
    /// Code, whose signature the collector proved.
    nonisolated static let ownTools: Set<String> = Set(SignatureBuilder.shellHosts.compactMap { host in
        host.hasPrefix("/") && host.hasSuffix(".app/") ? String(host.dropFirst().dropLast(5)) : nil
    }).union([CodingAgent.claude.title])

    /// The same pattern from your other tools: keys, whether seen or not.
    nonisolated static func ownToolKeys(_ key: String) -> [String] {
        let parts = key.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, let who = SignatureBuilder.who(inProcess: parts[1]), ownTools.contains(who) else { return [] }
        let program = SignatureBuilder.programPath(parts[1])
        return ownTools.subtracting([who]).sorted().map { "\(parts[0])|\(program)\(SignatureBuilder.via)\($0)|\(parts[2])" }
    }

    /// The decision a new pattern starts with: its plain pattern's (ADR 0019), else yours on the same pattern from
    /// another of your tools.
    func carriedDecision(to key: String) -> SignatureEntry? {
        if let general = SignatureBuilder.keyWithoutWho(key), let plain = entries[resolve(general)], plain.status != .unclassified {
            return plain
        }
        return yoursFromOwnTools(key)
    }

    /// What you decided about this pattern from one of your other tools, the riskiest first, with a note that says so.
    func yoursFromOwnTools(_ key: String) -> SignatureEntry? {
        let mates = Self.ownToolKeys(key).compactMap { entries[$0] }.filter { $0.source == "you" && $0.status != .unclassified }
        guard var mate = mates.max(by: { SignatureStore.rank($0.status) > SignatureStore.rank($1.status) }) else { return nil }
        mate.note = "Your decision from \(SignatureBuilder.who(inProcess: mate.process) ?? "another tool")"
            + (mate.note.map { ": " + $0 } ?? "")
        return mate
    }

    /// The keys you decide, with the same pattern from your other tools that nobody but automatic checks, AI or a rule
    /// decided. Clearing a decision stays where you cleared it.
    func withOwnTools(_ keys: [String], status: SignatureStatus, source: String) -> [String] {
        guard source == "you", status != .unclassified else { return keys }
        let mates = keys.flatMap { key in
            Self.ownToolKeys(key).filter { mate in
                guard let e = entries[mate], let mine = entries[key] else { return false }
                return Self.ruleOverridable.contains(e.source) && (status != .safe || e.risk <= mine.risk)
            }
        }
        return Array(Set(keys + mates))
    }

    /// Patterns still New that another of your tools has your decision for: decided before this rule existed.
    func shareOwnToolDecisions() {
        for (key, e) in entries where e.status == .unclassified && e.source == nil && e.reopened == nil {
            guard let mate = yoursFromOwnTools(key), mate.status != .safe || e.risk <= mate.risk else { continue }
            var shared = e
            (shared.status, shared.source, shared.note) = (mate.status, "you", mate.note)
            replace(shared)
        }
    }

    /// A stored launch pattern that is a shim's handoff (`Handoff`), for patterns that asked before the rule existed.
    nonisolated static func handoff(_ e: SignatureEntry) -> String? {
        guard e.kind == .exec, let why = Handoff.reason(parent: e.exampleParent, pattern: e.pattern),
              Handoff.trusted(e.exampleTarget, parent: e.exampleParent, signing: .shared) else { return nil }
        return why
    }
}
