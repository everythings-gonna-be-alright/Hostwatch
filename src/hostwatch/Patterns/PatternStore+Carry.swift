import Foundation

/// Your decision counts where the same thing comes back under another name (ADR 0048). A launch is the same command
/// whoever started it: "/bin/sh rm-guard" you allowed from zsh was asked again from bash, php and zsh under Claude
/// Code. A file or connection pattern is the same for an identical copy of the program, by its code hash: esbuild
/// sits in every project's node_modules. A Block carries everywhere. An Allow never carries onto a starter from a
/// download or temp folder, a swapped one, or a pattern riskier than the one you decided.
enum DecisionCarry {
    /// Your decisions by "kind|pattern", rebuilt when one changes.
    struct Index { var generation = -1; var byPattern: [String: [SignatureEntry]] = [:] }

    static func parts(_ key: String) -> (kind: String, process: String, pattern: String)? {
        let p = key.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        return p.count == 3 ? (p[0], p[1], p[2]) : nil
    }

    /// A launch: yours on the same command from another starter.
    static func launch(_ mates: [SignatureEntry], risk: PatternRisk, riskyStarter: Bool) -> SignatureEntry? {
        pick(mates, risk: risk, allowSafe: !riskyStarter)
    }

    /// A file or connection: yours on the same pattern from an identical copy of the program, for the same who.
    /// `hash`: the code hash of a binary, nil when unknown (then nothing carries).
    static func sameBuild(_ mates: [SignatureEntry], actor: String, process: String, risk: PatternRisk,
                          hash: (String) -> String?) -> SignatureEntry? {
        let who = SignatureBuilder.who(inProcess: process)
        let name = (actor as NSString).lastPathComponent
        let copies = mates.filter { SignatureBuilder.who(inProcess: $0.process) == who && $0.exampleProc != actor
            && ($0.exampleProc as NSString).lastPathComponent == name }
        guard !copies.isEmpty, let mine = hash(actor) else { return nil }
        return pick(copies.filter { hash($0.exampleProc) == mine }, risk: risk, allowSafe: true)
    }

    /// The riskiest of your decisions first: a block wins. Safe only onto a pattern no riskier than the one decided.
    static func pick(_ mates: [SignatureEntry], risk: PatternRisk, allowSafe: Bool) -> SignatureEntry? {
        let blocks = mates.filter { $0.status == .dangerous || $0.status == .suspicious }
        let chosen = blocks.min { SignatureStore.rank($0.status) < SignatureStore.rank($1.status) }
            ?? (allowSafe ? mates.first { $0.status == .safe && risk <= $0.risk } : nil)
        guard var carried = chosen else { return nil }
        carried.note = "Your decision from \(SignatureBuilder.who(inProcess: carried.process) ?? (SignatureBuilder.programPath(carried.process) as NSString).lastPathComponent)"
        return carried
    }

    /// A starter an Allow never carries onto: run from a download or temp folder, swapped, or quarantined unsigned code.
    static func riskyStarter(_ path: String, signing: SigningCache = .shared) -> Bool {
        if SignatureBuilder.isDropZone(SignatureBuilder.normalize(path)) || signing.swapReason(path) != nil { return true }
        return signing.cached(path).map { $0.untrustedCode && $0.quarantined } ?? false
    }
}

extension SignatureStore {
    /// Your decision on the same thing under another name, for a pattern nobody decided (ADR 0048).
    /// `actor`: the program behind it as a file (exec: what started it).
    func yoursElsewhere(_ key: String, actor: String, risk: PatternRisk) -> SignatureEntry? {
        // Nobody decided it: a decision you cleared stays cleared.
        guard entry(key)?.source == nil, let p = DecisionCarry.parts(key) else { return nil }
        let mates = yourDecisions(kind: p.kind, pattern: p.pattern).filter { $0.id != key && $0.process != p.process }
        guard !mates.isEmpty else { return nil }
        if p.kind == EventKind.exec.rawValue {
            return DecisionCarry.launch(mates, risk: risk, riskyStarter: DecisionCarry.riskyStarter(actor))
        }
        return DecisionCarry.sameBuild(mates, actor: actor, process: p.process, risk: risk) { SigningCache.shared.cached($0)?.cdhash }
    }

    /// The same for a stored pattern: what started it, or the program behind it, as the entry last saw it.
    func yoursElsewhere(_ entry: SignatureEntry) -> SignatureEntry? {
        yoursElsewhere(entry.id, actor: entry.kind == .exec ? entry.exampleParent : entry.exampleProc, risk: entry.risk)
    }

    private func yourDecisions(kind: String, pattern: String) -> [SignatureEntry] {
        if carryIndex.generation != carryGeneration {
            var map: [String: [SignatureEntry]] = [:]
            for e in entriesByKey.values where e.source == "you" && e.status != .unclassified {
                map["\(e.kind.rawValue)|\(e.pattern)", default: []].append(e)
            }
            carryIndex = .init(generation: carryGeneration, byPattern: map)
        }
        return carryIndex.byPattern["\(kind)|\(pattern)"] ?? []
    }
}
