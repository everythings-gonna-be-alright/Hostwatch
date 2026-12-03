import Foundation
import os

/// The installed version of a program whose remembered path an update replaced: the folders that differ only in
/// their numbers (`go/1.25.1` and `go/1.25.4`) are the same place to a pattern, which writes them `go/#.#.#`.
enum VersionedPath {
    /// The newest existing path that matches `path` with its numbers folded, or nil when `path` exists or nothing
    /// matches. Only a missing folder whose name has a number is replaced, so a renamed program never matches.
    static func current(_ path: String, exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
                        children: (String) -> [String] = { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] })
        -> String? {
        guard path.hasPrefix("/"), !exists(path) else { return nil }
        var built = ""
        var replaced = false
        for part in path.split(separator: "/").map(String.init) {
            let next = built + "/" + part
            if exists(next) { built = next; continue }
            guard part.contains(where: \.isNumber) else { return nil }
            let shape = fold(part)
            let match = children(built.isEmpty ? "/" : built)
                .filter { $0 != part && fold($0) == shape }
                .max { $0.compare($1, options: .numeric) == .orderedAscending }
            guard let match else { return nil }
            built += "/" + match
            replaced = true
        }
        return replaced && exists(built) ? built : nil
    }

    /// `current` remembered for a while: Needs You asks for every recent pattern of a gone program at each rebuild,
    /// and each answer lists a folder and folds every name in it (3% of a core in a recorded trace). An update
    /// installed meanwhile is found when the answer runs out.
    static func cached(_ path: String, now: Date = Date()) -> String? {
        if let hit = memory.withLock({ $0[path] }), now.timeIntervalSince(hit.at) < keep { return hit.path }
        let found = current(path)
        memory.withLock { cache in
            if cache.count > 4096 { cache.removeAll() }
            cache[path] = (found, now)
        }
        return found
    }

    static let keep: TimeInterval = 300
    private static let memory = OSAllocatedUnfairLock(initialState: [String: (path: String?, at: Date)]())

    /// Digit runs as "#", as patterns write them (a plain loop: a regular expression per folder name was the cost).
    static func fold(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.utf8.count)
        var inDigits = false
        for c in s {
            if c.isASCII && c.isNumber {
                if !inDigits { out.append("#") }
                inDigits = true
            } else {
                out.append(c)
                inDigits = false
            }
        }
        return out
    }
}
