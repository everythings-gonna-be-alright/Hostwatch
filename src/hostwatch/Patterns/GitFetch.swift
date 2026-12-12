import Foundation

/// git fetching over ssh: one pattern per host, not per repository (ADR 0042). A push keeps its repository, since
/// pushing to a stranger's repository on an allowed host is how code leaves.
enum GitFetch {
    static let anyRepository = "‹any repository›"

    // ssh, its options and host, then a fetch command with one plain repository path: anything more (a second
    // command, a pipe) runs something else on the far side and keeps its words.
    private static let shape = try! NSRegularExpression(
        pattern: #"^(\S*/ssh (?:\S+ )*?)'?(git-upload-pack|git-upload-archive) '?[A-Za-z0-9._/~#@+-]+'?'?$"#)

    /// "/usr/bin/ssh git@github.com git-upload-pack ‹any repository›" for a fetch, nil for anything else.
    static func pattern(_ launch: String) -> String? {
        let range = NSRange(launch.startIndex..., in: launch)
        guard let m = shape.firstMatch(in: launch, range: range),
              let head = Range(m.range(at: 1), in: launch), let verb = Range(m.range(at: 2), in: launch) else { return nil }
        return "\(launch[head])\(launch[verb]) \(anyRepository)"
    }
}
