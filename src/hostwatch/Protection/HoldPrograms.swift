import Foundation

/// Programs whose launches the collector settles by itself, without a round trip to the app: every launch pattern
/// you have for the program says the same thing. Pure. source: docs/adr/0029-holds-without-the-app.md
struct HoldPrograms: Equatable, Sendable {
    var allow: [String] = []
    var block: [String] = []

    /// A launch pattern, as the store knows it: an example program path, its status and its risk.
    struct Seen: Sendable {
        var target: String
        var status: SignatureStatus
        var risk: PatternRisk
    }

    /// Enough for a busy Mac's programs, small enough to send on every change.
    static let limit = 5_000

    /// A program is allowed when each of its launch patterns is Safe or routine (as `decideLaunch` reads them) and
    /// blocked when each one is marked Suspicious or Dangerous. Anything mixed or new stays the app's to decide.
    /// Shells, interpreters and tools that run anything are judged by what they run, so never by path here.
    static func compile(_ seen: [Seen]) -> HoldPrograms {
        var verdicts: [String: Set<ProtectionVerdict>] = [:]
        for s in seen where eligible(s.target) {
            let v: ProtectionVerdict
            switch s.status {
            case .safe: v = .allow
            case .suspicious, .dangerous: v = .block
            case .unclassified: v = s.risk == .routine ? .allow : .ask
            }
            verdicts[s.target, default: []].insert(v)
        }
        var out = HoldPrograms()
        for (path, v) in verdicts.sorted(by: { $0.key < $1.key }) where v.count == 1 {
            if v == [.allow], out.allow.count < limit { out.allow.append(path) }
            if v == [.block], out.block.count < limit { out.block.append(path) }
        }
        return out
    }

    static func eligible(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.contains("*") && !SignatureBuilder.isLolbin(path)
            && !SignatureBuilder.isSealedSystem(path) && !SignatureBuilder.isDropZone(SignatureBuilder.normalize(path))
    }

    var config: [String: Any] { ["allow": allow, "block": block] }
}
