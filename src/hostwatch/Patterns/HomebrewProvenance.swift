import Foundation

/// Is a Homebrew tool the genuine one homebrew/core poured, and which of its file patterns may that vouch for.
/// Provenance proves the binary, never what calls it. source: docs/adr/0025-homebrew-provenance-and-own-builds.md
enum HomebrewProvenance {
    struct Facts {
        var receipt: (String) -> Data? = { FileManager.default.contents(atPath: $0) }
        var exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
        var modified: (String) -> Date? = {
            (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date
        }
    }

    static let cellars = ["/opt/homebrew/Cellar/", "/usr/local/Cellar/"]

    /// The formula a genuine homebrew/core bottle file belongs to, or nil with no trust at all. `identity` is the
    /// file's signing facts: a quarantined or invalid one never passes.
    static func verify(_ path: String, identity: CodeIdentity?, facts: Facts = Facts()) -> String? {
        guard let identity, !identity.missing, !identity.quarantined, identity.valid != false, identity.signed,
              let cellar = cellars.first(where: path.hasPrefix) else { return nil }
        let parts = path.dropFirst(cellar.count).split(separator: "/").map(String.init)
        guard parts.count >= 3 else { return nil }
        let formula = parts[0], version = parts[1]
        let keg = cellar + formula + "/" + version
        guard let data = facts.receipt(keg + "/INSTALL_RECEIPT.json"),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["poured_from_bottle"] as? Bool == true,
              (json["source"] as? [String: Any])?["tap"] as? String == "homebrew/core",
              facts.exists(keg + "/.brew/\(formula).rb") else { return nil }
        // A bottle's files keep the time they were built. One written after the pour was changed since.
        guard let installed = facts.modified(keg + "/INSTALL_RECEIPT.json"), let file = facts.modified(path),
              file <= installed.addingTimeInterval(120) else { return nil }
        return formula
    }

    /// May provenance vouch for this file pattern of a verified tool: its own data folders (read or write), or a
    /// read in your own projects. Never a sensitive place, never anything wide.
    static func coversFile(pattern: String, formula: String, program: String) -> Bool {
        guard !pattern.hasSuffix("]"), !SignatureBuilder.isTooWide(filePattern: pattern) else { return false }
        let parts = pattern.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return false }
        let mode = parts[0], path = parts[1]
        if ownPlaces(formula: formula, program: program).contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
            return true
        }
        return !mode.contains("w") && SignatureBuilder.isProjectPlace(path)
    }

    /// A tool's own data, by its formula's and its program's name (`go` keeps its modules in `~/go/pkg`).
    static func ownPlaces(formula: String, program: String) -> [String] {
        let names = Set([formula, program].map { $0.split(separator: "@").first.map(String.init) ?? $0 }).filter { $0.count >= 2 }
        var places: [String] = []
        for n in names {
            places += ["~/Library/Application Support/\(n)", "~/Library/Caches/\(n)", "~/.cache/\(n)", "~/.config/\(n)",
                       "~/.local/state/\(n)", "~/.local/share/\(n)"]
        }
        if names.contains("go") { places += ["~/go/pkg", "~/Library/Caches/go-build"] }
        return places
    }
}
