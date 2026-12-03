import Foundation

/// What vouches for a program's code before an AI may let it go on, or mark its pattern Safe, by itself: a signature,
/// a genuine Homebrew bottle, or a build made on this Mac. source: docs/adr/0014-ai-checks-paused-programs.md
struct CodeOrigin: Equatable, Sendable {
    var identity: CodeIdentity?
    /// A genuine homebrew/core bottle file (`HomebrewProvenance.verify`, ADR 0025).
    var homebrew = false
    /// Built here: a project's build output, Go's build cache, an AI agent's temporary folder (ADR 0025).
    var builtHere = false

    typealias Lookup = @Sendable (String) -> CodeOrigin

    /// Signing facts already known, never a new look at the disk: tables draw with this.
    static let cached: Lookup = { path in origin(path, identity: SigningCache.shared.cached(path)) }

    /// For a paused program: inspected now when not known yet. A pattern built before the signing look would
    /// otherwise pass as "no claim" exactly when it matters.
    static let onDisk: Lookup = { path in
        origin(path, identity: SigningCache.shared.cached(path) ?? SigningCache.shared.identity(path))
    }

    /// Provenance is looked up only for unsigned or ad-hoc code: a signature already says who made it.
    static func origin(_ path: String, identity: CodeIdentity?,
                       project: (String) -> String? = { SignatureBuilder.projectRoot(of: $0) }) -> CodeOrigin {
        guard let identity, identity.untrustedCode else { return CodeOrigin(identity: identity) }
        let brew = HomebrewProvenance.cellars.contains(where: path.hasPrefix)
            && HomebrewProvenance.verify(path, identity: identity) != nil
        let built = BaselinePolicy.buildGroup(path, identity: identity, project: project) != nil
        return CodeOrigin(identity: identity, homebrew: brew, builtHere: built)
    }
}

extension SignatureBuilder {
    /// How long a pattern of unvouched code counts as new. A dropped payload runs within minutes of arriving, while a
    /// tool you installed yourself has had a week of being seen by then.
    static let newCodeWindow: TimeInterval = 7 * 86_400

    /// Why no AI may vouch for this program's code by itself, or nil. Unsigned or ad-hoc code that isn't quarantined
    /// and sits outside the download folders is normal risk (builds, Homebrew), so nothing else stopped a sure Safe
    /// from letting `curl -o ~/.local/share/x/agent` run. A crafted name or command line could talk a model into it.
    static func unvouchedCodeRefusal(_ e: SignatureEntry, origin: CodeOrigin, now: Date) -> String? {
        let subject = SignatureStore.subjectPath(e)
        guard !subject.isEmpty, !isSealedSystem(subject), let id = origin.identity, id.untrustedCode,
              !origin.homebrew, !origin.builtHere, now.timeIntervalSince(e.firstSeen) < newCodeWindow else { return nil }
        let name = (subject as NSString).lastPathComponent
        return "\(name) is \(id.signed ? "ad-hoc signed" : "unsigned") code new on this Mac, and no AI may vouch for it"
    }
}
