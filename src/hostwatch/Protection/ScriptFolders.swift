import Foundation
import Synchronization

/// Folders you set by hand on Protection ▸ Launches: yours whatever their age, or never yours.
struct LaunchFolders: Codable, Equatable, Sendable {
    var added: [String] = []
    var removed: [String] = []

    func decided(_ path: String) -> Bool? {
        func under(_ root: String) -> Bool { path == root || path.hasPrefix(root.hasSuffix("/") ? root : root + "/") }
        if removed.contains(where: under) { return false }             // "not mine" wins over a folder above it you added
        if added.contains(where: under) { return true }
        return nil
    }
}

/// Whether a script sits in a folder of yours (ADR 0043). A poisoned repository is new to the Mac, so a folder is yours
/// when you committed in it here, or when it has been here for a week. A clone carries no reflog, so its commits
/// can't pretend to be yours.
final class ScriptFolders: Sendable {
    static let shared = ScriptFolders()
    static let settleDays: Double = 7

    struct Look: Sendable, Equatable {
        var root: String                // the repository, or the script's folder outside one
        var yours: Bool
        var why: String                 // "you committed here", "here 3 weeks", "cloned 2 days ago"
        var at: Date
    }

    private let looks = Mutex<[String: Look]>([:])
    private let now: @Sendable () -> Date

    init(now: @escaping @Sendable () -> Date = Date.init) { self.now = now }

    func yours(_ script: String, folders: LaunchFolders) -> Bool {
        if let set = folders.decided(script) { return set }
        return look(script).yours
    }

    /// The folders looked at lately, newest first: what the Launches page lists.
    func recent(limit: Int = 30) -> [Look] {
        looks.withLock { Array($0.values) }.sorted { $0.at > $1.at }.prefix(limit).map { $0 }
    }

    /// Looked at again after ten minutes: a first commit or a week passing changes the answer.
    func look(_ script: String) -> Look {
        let root = Self.repository(of: script) ?? (script as NSString).deletingLastPathComponent
        let t = now()
        if let l = looks.withLock({ $0[root] }), t.timeIntervalSince(l.at) < 600 { return l }
        let l = Self.judge(root: root, now: t)
        looks.withLock { $0[root] = l; if $0.count > 200, let old = $0.min(by: { $0.value.at < $1.value.at }) { $0[old.key] = nil } }
        return l
    }

    static func judge(root: String, now: Date) -> Look {
        let git = gitDirs(root)
        if let git, git.contains(where: committedHere) { return Look(root: root, yours: true, why: "you committed here", at: now) }
        // The repository's own folder for a clone (when .git was made), the folder itself otherwise.
        let born = (try? FileManager.default.attributesOfItem(atPath: git?.last ?? root)[.creationDate] as? Date) ?? now
        let days = now.timeIntervalSince(born) / 86_400
        let age = days < 1 ? "today" : "\(Int(days)) day\(Int(days) == 1 ? "" : "s") ago"
        if days >= settleDays { return Look(root: root, yours: true, why: "here since \(age)", at: now) }
        return Look(root: root, yours: false, why: git == nil ? "made \(age)" : "cloned \(age), no commit of yours", at: now)
    }

    /// The nearest folder above the script holding `.git`, below the home folder.
    static func repository(of script: String, home: String = NSHomeDirectory()) -> String? {
        var dir = (script as NSString).deletingLastPathComponent
        while dir.hasPrefix(home + "/") {
            if FileManager.default.fileExists(atPath: dir + "/.git") { return dir }
            dir = (dir as NSString).deletingLastPathComponent
        }
        return nil
    }

    /// The repository's git folders: a worktree's own and the shared one last (where a clone's age shows).
    static func gitDirs(_ root: String) -> [String]? {
        let dot = root + "/.git"
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dot, isDirectory: &isDir) else { return nil }
        if isDir.boolValue { return [dot] }
        guard let text = try? String(contentsOfFile: dot, encoding: .utf8), text.hasPrefix("gitdir:") else { return nil }
        let own = resolve(text.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespacesAndNewlines), from: root)
        guard let common = try? String(contentsOfFile: own + "/commondir", encoding: .utf8) else { return [own] }
        return [own, resolve(common.trimmingCharacters(in: .whitespacesAndNewlines), from: own)]
    }

    private static func resolve(_ path: String, from base: String) -> String {
        ((path.hasPrefix("/") ? path : base + "/" + path) as NSString).standardizingPath
    }

    /// A commit made on this Mac: `commit:`, `commit (initial):`, `commit (merge):` in the reflog, which git keeps
    /// locally and never clones. Reads at most 4 MB.
    static func committedHere(_ gitDir: String) -> Bool {
        guard let h = FileHandle(forReadingAtPath: gitDir + "/logs/HEAD") else { return false }
        defer { try? h.close() }
        let data = (try? h.read(upToCount: 4 << 20)) ?? Data()
        return data.range(of: Data("\tcommit".utf8)) != nil
    }

    /// macOS's mark on what a browser or a download tool saved.
    @Sendable static func quarantined(_ path: String) -> Bool {
        getxattr(path, "com.apple.quarantine", nil, 0, 0, 0) >= 0
    }
}
