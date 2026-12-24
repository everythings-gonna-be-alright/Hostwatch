import Foundation

/// Where a pattern's program comes from, for the baseline policy: its installed version after an update, Homebrew
/// provenance, which program of a launch isn't trusted, and the row a program built here is listed under.
extension BaselinePolicy {
    /// Signing facts of a program, or of its installed version when the one a pattern remembers was replaced by an
    /// update (`brew upgrade` deletes `Cellar/go/1.25.1`, the pattern `Cellar/go/#.#.#` stays). Without this, every
    /// upgraded tool was asked about as "a developer you haven't trusted".
    static let identifyOnDisk: Identify = { path in
        guard var id = SigningCache.shared.identity(path) else { return (nil, false) }
        var used = path
        if id.missing, let now = VersionedPath.cached(path), let found = SigningCache.shared.identity(now) {
            id = found
            used = now
        }
        return (id, SigningCache.shared.trusts(used, id))
    }

    /// `identify` with each program's answer kept, for one pass only: hundreds of patterns name the same few programs.
    static func once(_ identify: @escaping Identify) -> Identify {
        let known = MemoCache<String, (identity: CodeIdentity?, trusted: Bool)>(limit: 10_000)
        return { path in
            if let hit = known.get(path) { return hit }
            let answer = identify(path)
            known.set(path, answer)
            return answer
        }
    }

    /// The Needs You row and reason a listed pattern goes under: a Homebrew tool by its own name (one row for them all
    /// hid which tool did what, and gave every one the same reason), the programs built in one place as one row, a
    /// developer you haven't trusted named. Nil for a decision that isn't listed this way.
    static func row(_ e: SignatureEntry, decision: BaselineDecision, identify: Identify) -> (app: String, reason: String)? {
        switch decision {
        case .onDevice(let app):
            return (app, untrustedReason(e, identify: identify))
        case .review(let app, let reason):
            let subject = SignatureStore.subjectPath(e)
            if isHomebrew(subject) { return (homebrewRow(subject), reason) }
            if let group = buildGroup(subject, identity: identify(subject).identity) {
                return (group, reason.hasPrefix(app) ? reason : "\(app): \(reason)")
            }
            return (app, reason)
        case .trust, .ignore:
            return nil
        }
    }

    /// A Homebrew tool's row, named like its baseline rule ("jq (Homebrew)").
    static func homebrewRow(_ path: String) -> String { "\(appName(path)) (Homebrew)" }

    /// Why a pattern of a developer you haven't trusted is listed, naming the program that isn't trusted: an Apple
    /// tool is listed for the program that started it, and saying "signed by Apple" there was untrue.
    static func untrustedReason(_ e: SignatureEntry, identify: Identify) -> String {
        let subject = SignatureStore.subjectPath(e)
        let actor = e.kind == .exec ? e.exampleParent : e.exampleProc
        for path in [subject, actor] where !path.isEmpty {
            let (id, trusted) = identify(path)
            guard !trusted else { continue }
            let signer = id?.label ?? "an unknown developer"
            return path == subject || subject.isEmpty
                ? "signed by \(signer), a developer you haven't trusted"
                : "started by \(appName(path)), signed by \(signer), a developer you haven't trusted"
        }
        return "signed by a developer you haven't trusted"
    }

    /// Provenance on disk: the installed version of a remembered path (`brew upgrade` moved it), then its receipt.
    static let homebrewOnDisk: Provenance = { path, identity in
        let real = FileManager.default.fileExists(atPath: path) ? path : VersionedPath.cached(path) ?? path
        return HomebrewProvenance.remembered(real, identity: identity)
    }

    /// The row a program built on this Mac is listed under: an AI agent's temporary folder, Go's build cache, or a
    /// project's build output. Grouping only: each pattern keeps its reason and its own decision, since a build is no
    /// safer than its source (ADR 0025). A quarantined or signed program was not built here.
    static func buildGroup(_ path: String, identity: CodeIdentity?, project: (String) -> String? = SignatureBuilder.projectRoot)
        -> String? {
        // A program still here must be unsigned or ad-hoc and not downloaded. A gone one is grouped by where it was:
        // only the row changes, its reason still says it is gone.
        guard let identity, identity.missing || identity.untrustedCode && !identity.quarantined, path.hasPrefix("/") else { return nil }
        if path.contains("/tmp/claude-") || path.contains("/T/claude-") { return "Built by Claude Code in a temporary folder" }
        if path.contains("/go-build") { return "Go builds (go run and go test)" }
        if path.contains("/Library/Developer/Xcode/DerivedData/") { return "Xcode builds" }
        if SignatureBuilder.isSimulatorApp(path) { return "iOS Simulator apps" }
        guard let root = project(path) else { return nil }
        // The project's own folder on disk: its pattern writes numbers as "#" ("game#").
        var dir = (path as NSString).deletingLastPathComponent
        while dir.count > 1, SignatureBuilder.normalize(dir) != root { dir = (dir as NSString).deletingLastPathComponent }
        guard dir.count > 1 else { return nil }
        let inside = path.dropFirst(dir.count).split(separator: "/").dropLast()
        let output = inside.contains { ["build", ".build", "target", "out", "dist", "bin"].contains($0) || $0.hasPrefix("cmake-build") }
        return output ? "Built in \((dir as NSString).lastPathComponent)" : nil
    }
}
