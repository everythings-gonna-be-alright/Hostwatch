import Foundation
import os

/// What a project makes and doesn't keep: the folders its own `.gitignore` leaves out (`build/`, `.build/`, `dist/`,
/// `DerivedData/`, `node_modules/`, `target/`…). Reads inside one are one pattern for the whole folder, as the project
/// itself names it, whatever tool or layout made it. source: docs/adr/0030-apple-code-and-generated-folders.md
enum GeneratedFolders {
    /// One line of a `.gitignore` that names a folder.
    struct Rule: Equatable {
        /// The line's parts, each a glob for one folder name ("build", "*.xcarchive", "Tools", "shots").
        let parts: [String]
        /// "/build" or "Tools/shots": from the project's top. "build": at any depth.
        let anchored: Bool
        /// "!Vendor/Readability/": taken back in.
        let negated: Bool
    }

    /// The rules of a `.gitignore`'s text that can name a folder. Lines with `**`, and names without two letters or
    /// digits (`*`, `.*`), are left out: they would cover the whole project.
    static func rules(parsing text: String) -> [Rule] {
        text.split(whereSeparator: \.isNewline).compactMap { raw in
            var line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#"), !line.contains("**") else { return nil }
            let negated = line.hasPrefix("!")
            if negated { line.removeFirst() }
            while line.hasSuffix("/") { line.removeLast() }
            let anchored = line.hasPrefix("/") || line.dropFirst().contains("/")
            let parts = line.split(separator: "/").map(String.init)
            guard !parts.isEmpty, parts.allSatisfy({ $0.filter { $0.isLetter || $0.isNumber }.count >= 2 }) else { return nil }
            return Rule(parts: parts, anchored: anchored, negated: negated)
        }
    }

    /// The folders of `relative` (inside the project, the file's own name left out), from the top: the first that a
    /// rule leaves out, as a path inside the project ("build", "App/build"). Nil when none is, or when a rule takes
    /// something inside it back in (then only part of it is generated).
    static func generated(_ relative: [String], rules: [Rule]) -> String? {
        for k in relative.indices {
            let path = Array(relative[...k])
            let hit = rules.contains { r in
                !r.negated && (r.anchored ? r.parts.count == path.count && zip(r.parts, path).allSatisfy(glob)
                                          : r.parts.count == 1 && glob(r.parts[0], path[k]))
            }
            guard hit else { continue }
            let takenBack = rules.contains { r in
                r.negated && (r.anchored ? r.parts.count > path.count && zip(r.parts, path).allSatisfy(glob) : false)
            }
            return takenBack ? nil : path.joined(separator: "/")
        }
        return nil
    }

    private static func glob(_ pattern: String, _ name: String) -> Bool {
        fnmatch(pattern, name, 0) == 0
    }

    /// "/Users/me/src/app/build" for a file the project at `project` generates, or nil.
    static func root(of raw: String, project: String) -> String? {
        guard raw.hasPrefix(project + "/") else { return nil }
        let relative = raw.dropFirst(project.count + 1).split(separator: "/").dropLast().map(String.init)
        guard !relative.isEmpty, let inside = generated(relative, rules: rules(at: project)) else { return nil }
        return project + "/" + inside
    }

    /// A project's rules, read again when its `.gitignore` changes.
    static func rules(at project: String) -> [Rule] {
        let file = project + "/.gitignore"
        let stamp = FileStamp(file)
        if let hit = cache.withLock({ $0[project] }), hit.stamp == stamp { return hit.rules }
        let found = (try? String(contentsOfFile: file, encoding: .utf8)).map { rules(parsing: $0) } ?? []
        cache.withLock { c in
            if c.count > 2048 { c.removeAll() }
            c[project] = (stamp, found)
        }
        return found
    }

    private static let cache = OSAllocatedUnfairLock(initialState: [String: (stamp: FileStamp, rules: [Rule])]())
}
