import Foundation

/// Which processes the assistant may ask you to quit. Pure. source: docs/adr/0039-quit-from-chat.md
enum QuitRules {
    /// On one card: more than you can read isn't a decision.
    static let most = 20

    /// Why one is never offered, nil when it may be.
    static func refusal(_ p: KernelProcess, uid: uid_t = getuid(), own: Int32 = getpid(), app: String = AppPaths.outerApp.path) -> String? {
        if p.path.isEmpty { return "macOS doesn't say which program it is" }
        if p.pid == own || p.path.hasPrefix(app + "/") || StoryEngine.isOwn(p.path) { return "it is Hostwatch" }
        if p.pid <= 1 || ["/System/Library/CoreServices/", "/usr/libexec/", "/usr/sbin/", "/sbin/"].contains(where: p.path.hasPrefix) { return "it is part of macOS" }
        if p.uid != uid { return "it runs as another user or as the system" }
        return nil
    }

    /// Without those that another one on the list started: an app's helpers go with the app.
    static func roots(_ asked: [KernelProcess], parent: (Int32) -> KernelProcess?) -> [KernelProcess] {
        let pids = Set(asked.map(\.pid))
        return asked.filter { p in
            var up = parent(p.ppid), steps = 0
            while let a = up, a.pid > 1, steps < 32 {
                if pids.contains(a.pid) { return false }
                (up, steps) = (parent(a.ppid), steps + 1)
            }
            return true
        }
    }

    /// The same process as before: a pid that came back as another one, or turned into another program, isn't.
    static func isSame(_ a: KernelProcess, _ b: KernelProcess) -> Bool { a.pid == b.pid && abs(a.start - b.start) < 0.01 && a.path == b.path }
}
