import Foundation

// Regrouping: patterns an earlier version wrote apart that today's rules write as one, and the decisions made on
// keys a release renamed. Pure planning over saved entries; `SignatureStore` applies the plans at launch.
/// What launch did to the saved patterns after an update (regrouped, decisions moved with their keys), kept in the
/// sealed pattern file until you dismiss it, so a change to what you decided never happens unseen.
struct UpgradeNotice: Codable, Equatable {
    var date: Date
    var grouped: Int
    var carried: Int
    var keys: [String]

    var sentence: String {
        let patterns = "\(grouped.formatted()) pattern\(grouped == 1 ? "" : "s") grouped into fewer"
        let decisions = "\(carried.formatted()) of your decisions"
        switch (grouped > 0, carried > 0) {
        case (true, true): return "After the update: \(patterns), and \(decisions) moved with them, unchanged."
        case (true, false): return "After the update: \(patterns)."
        default: return "After the update: \(decisions) moved to new patterns, unchanged."
        }
    }

    /// Two updates before you looked add up.
    func adding(_ other: UpgradeNotice) -> UpgradeNotice {
        UpgradeNotice(date: other.date, grouped: grouped + other.grouped, carried: carried + other.carried,
                      keys: Array(Set(keys + other.keys)).sorted())
    }
}

extension SignatureStore {
    /// Decided automatically (routine Safe) or not at all (New, untouched): what regrouping may move.
    nonisolated static func mayRegroup(_ e: SignatureEntry) -> Bool {
        (e.kind != .net || isLocalPort(e.pattern)) && e.reopened == nil && e.risk != .high
            && (e.source == "auto" || e.source == nil && e.status == .unclassified)
    }

    /// "TCP lan:1043": a connection on this Mac or your network to a numbered port, the one kind of connection that
    /// may move into a bucket ("lan:registered"). Where data goes is never regrouped (ADR 0007, 0026).
    nonisolated static func isLocalPort(_ pattern: String) -> Bool {
        pattern.range(of: #" (lan|loopback|link-local|cgnat):\d+$"#, options: .regularExpression) != nil
    }

    /// Patterns from earlier versions that today's rules write as one (system programs' ordinary reads, random temp
    /// names), by the key they now belong to. Rebuilt from each pattern's stored example, so it matches what new
    /// events make. Nothing you, a rule or an AI decided moves, nor anything combined, reopened or high-risk.
    nonisolated static func regroupPlan(_ entries: [SignatureEntry], combined: Set<String> = []) -> [String: [SignatureEntry]] {
        var groups: [String: [SignatureEntry]] = [:]
        for e in entries where mayRegroup(e) && !combined.contains(e.id) && !e.exampleTarget.isEmpty {
            let actor = e.kind == .exec ? e.exampleParent : e.exampleProc
            let pattern = Self.rebuilt(e).pattern
            guard pattern != e.pattern, SignatureBuilder.isRegrouped(pattern), !actor.isEmpty,
                  SignatureBuilder.normalizeExecutable(actor) == SignatureBuilder.programPath(e.process) else { continue }
            groups["\(e.kind.rawValue)|\(e.process)|\(pattern)", default: []].append(e)
        }
        return groups
    }

    /// The pattern today's rules make from a saved pattern's example (a launch's example has no command line, which
    /// plain tools don't need).
    nonisolated static func rebuilt(_ e: SignatureEntry) -> (pattern: String, risk: PatternRisk, reason: String) {
        // A launch's example keeps no command line, but a shell's whole one is in its pattern (ADR 0026).
        if e.kind == .exec, let saved = CommandShape.savedCommand(e.pattern), saved.flag == "-c",
           let shape = CommandShape.pattern(shell: saved.target, flag: saved.flag, command: saved.command)
            ?? PythonShape.pattern(python: saved.target, flag: saved.flag, code: saved.command) {
            return (shape, e.risk, e.note ?? "")
        }
        if e.kind == .file { return SignatureBuilder.fileTarget(e.exampleTarget, mode: e.exampleExtra, actor: e.exampleProc) }
        let s = SignatureBuilder.baseSignature(for: e.exampleEvent)
        return (s.pattern, s.risk, s.reason)
    }

    /// A part that's random from one run to the next: a cache hash, a temp name ("tmp.aB#dE#", "<hex>").
    static func looksRandom(_ token: String) -> Bool {
        if token.contains("<hex>") || token.contains("<uuid>") { return true }
        let letters = token.filter(\.isLetter).count
        if token.contains("#"), letters > 0 { return true }
        guard token.count >= 10, !token.contains(where: { !$0.isLetter && !$0.isNumber }) else { return false }
        let upper = token.filter(\.isUppercase).count, lower = token.filter(\.isLowercase).count
        let vowels = token.lowercased().filter { "aeiou".contains($0) }.count
        return upper >= 2 && lower >= 2 && Double(vowels) / Double(token.count) < 0.25
    }

    /// The pattern with its random parts as `*` (token by token, split at / . : and spaces).
    static func shape(_ pattern: String) -> String {
        var out = "", cur = ""
        func flush() { out += looksRandom(cur) ? "*" : cur; cur = "" }
        for c in pattern {
            if "/.: ".contains(c) { flush(); out.append(c) } else { cur.append(c) }
        }
        flush()
        return out
    }

    /// Where a decided pattern's key went in 0.24 (ADR 0026): a shell's calm command line to its shape, a local
    /// numbered port to "registered", and since 0.29 a git fetch over ssh to its host. Nil when its key is unchanged. A place newly marked sensitive is left out on
    /// purpose: asking about it once more is why it was marked.
    nonisolated static func renamedKey(_ e: SignatureEntry, agents: Set<String> = []) -> String? {
        var pattern: String?
        if e.kind == .exec, agents.contains(e.process), let shell = AgentCommand.wrappedShell(e.pattern) {
            pattern = "\(shell) -c \(AgentCommand.group)"
        } else if e.kind == .exec, let c = CommandShape.savedCommand(e.pattern), c.flag == "-c" {
            pattern = CommandShape.pattern(shell: c.target, flag: c.flag, command: c.command)
        }
        if e.kind == .exec, let fetch = GitFetch.pattern(e.pattern) { pattern = fetch }   // 0.29: per host (ADR 0042)
        if e.kind == .net, isLocalPort(e.pattern), let colon = e.pattern.lastIndex(of: ":"),
           SignatureBuilder.localPortBucket(String(e.pattern[e.pattern.index(after: colon)...])) == "registered" {
            pattern = String(e.pattern[...colon]) + "registered"
        }
        guard let pattern, pattern != e.pattern else { return nil }
        return "\(e.kind.rawValue)|\(e.process)|\(pattern)"
    }

    /// Who decided, strongest first: you, your rules, Claude, the on-device model, the learning day.
    nonisolated static func sourceRank(_ source: String?) -> Int {
        ["you", "rule", "claude", "on-device", "baseline"].firstIndex(of: source ?? "") ?? 9
    }

    /// Decisions on keys 0.24 renamed, by their new key. A new key takes them over only when every one is Safe, with
    /// the strongest who-decided among them. One Blocked, Suspicious or Dangerous among them and nothing moves: the
    /// new key starts New, so the firewall asks again (or Strict blocks) and nothing is allowed by itself. A new key
    /// already decided by someone stronger keeps its own decision.
    nonisolated static func carryPlan(_ all: [SignatureEntry], agents: Set<String> = []) -> [String: (entry: SignatureEntry, from: [String])] {
        var groups: [String: [SignatureEntry]] = [:]
        for e in all where e.status != .unclassified && e.source != "auto" && e.reopened == nil {
            if let key = renamedKey(e, agents: agents) { groups[key, default: []].append(e) }
        }
        let byKey = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var plan: [String: (entry: SignatureEntry, from: [String])] = [:]
        for (key, decided) in groups where decided.allSatisfy({ $0.status == .safe }) {
            guard let best = decided.min(by: { sourceRank($0.source) < sourceRank($1.source) }),
                  let latest = decided.max(by: { $0.lastSeen < $1.lastSeen }) else { continue }
            var target = byKey[key] ?? latest
            if let existing = byKey[key], existing.status != .unclassified,
               existing.source != "auto", sourceRank(existing.source) <= sourceRank(best.source) {
                if existing.status != .safe { continue }                  // a stronger, stricter decision stands
            } else {
                target.status = .safe
                target.source = best.source
                target.note = best.note ?? "carried over from \(decided.count) earlier pattern\(decided.count == 1 ? "" : "s")"
                target.suggestion = nil
            }
            if byKey[key] == nil {
                target.id = key
                target.pattern = String(key.split(separator: "|", maxSplits: 2)[2])
                target.count = decided.reduce(0) { $0 + $1.count }
                target.firstSeen = decided.map(\.firstSeen).min() ?? latest.firstSeen
            } else {
                target.count += decided.reduce(0) { $0 + $1.count }
                target.firstSeen = min(target.firstSeen, decided.map(\.firstSeen).min() ?? target.firstSeen)
                target.lastSeen = max(target.lastSeen, latest.lastSeen)
            }
            if decided.contains(where: isOldWarning) {                      // an agent's: the warning was the old rule's
                target.risk = .normal
                if isOldWarning(target) { target.note = nil }
            }
            plan[key] = (target, decided.map(\.id))
        }
        return plan
    }
}
