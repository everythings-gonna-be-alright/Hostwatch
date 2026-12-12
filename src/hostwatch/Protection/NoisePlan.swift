import Foundation

/// "Claude wrote my tests and now I get a question for every file": which program keeps asking in which of your
/// folders, from protection's own findings, never from a model's words. Each item is an Always Allow in Folder you
/// approve with Touch ID. source: docs/adr/0040-quiet-the-noise.md
struct NoisePlan: Equatable, Sendable {
    struct Item: Equatable, Identifiable, Sendable {
        var program: String                         // a path
        var name: String
        var folder: String
        /// Times it was asked about there, in the window.
        var questions: Int
        var id: String { program + "\u{1}" + folder }
    }
    struct Left: Equatable, Identifiable, Sendable {
        var name: String
        var what: String
        var why: String
        var id: String { name + "\u{1}" + what }
    }

    var items: [Item] = []
    var left: [Left] = []
    static let most = 8

    /// Folders of your own protected places only: a built-in sensitive place (SSH keys, keychains) asking often is a
    /// reason to look, not to quiet. A program run from a download or temp folder, and a folder that would be a whole
    /// area, are left to you too.
    static func make(_ findings: [ProtectionFinding], since: Date, program filter: String?, places: [CustomPlace],
                     home: String = NSHomeDirectory(), name: (String) -> String = { ($0 as NSString).lastPathComponent }) -> NoisePlan {
        let wanted = filter?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        let asked = findings.filter { f in
            f.area == .files && f.verdict == .ask && f.lastSeen >= since && f.byYou != true
                && (wanted.isEmpty || f.name.lowercased().contains(wanted) || (f.program as NSString).lastPathComponent.lowercased().contains(wanted))
        }
        var plan = NoisePlan()
        var byProgram: [String: [(folder: String, count: Int)]] = [:]
        for f in asked {
            let shown = name(f.program)
            guard let path = path(of: f.pattern, home: home) else { continue }
            guard f.group?.hasPrefix("custom:") == true else {
                let place = f.group.flatMap { ProtectedGroup.group(id: $0)?.title } ?? "a protected place"
                plan.left.append(.init(name: shown, what: AccessRules.display(path, home: home), why: "\(place) is sensitive: decide each yourself"))
                continue
            }
            let program = f.program.hasPrefix(home + "/") ? "~" + f.program.dropFirst(home.count) : SignatureBuilder.normalize(f.program)
            guard !SignatureBuilder.isDropZone(program) else {
                plan.left.append(.init(name: shown, what: AccessRules.display(path, home: home), why: "it runs from a download or temp folder"))
                continue
            }
            byProgram[f.program, default: []].append((folder(of: f.pattern, path: path), f.count))
        }
        let roots = places.filter(\.on)
        func fits(_ folder: String) -> Bool {
            roots.contains { $0.isFolder && $0.covers(folder) }
                && !SignatureBuilder.isTooWide(filePattern: "w " + AccessRules.display(folder, home: home) + "/*")
        }
        for (program, seen) in byProgram {
            let total = seen.reduce(0) { $0 + $1.count }
            if let common = commonFolder(seen.map(\.folder)), fits(common) {
                plan.items.append(.init(program: program, name: name(program), folder: common, questions: total))
                continue
            }
            // Spread over places too far apart for one folder: each folder on its own.
            let folders = Dictionary(seen.map { ($0.folder, $0.count) }, uniquingKeysWith: +)
            for (folder, count) in folders {
                if fits(folder) { plan.items.append(.init(program: program, name: name(program), folder: folder, questions: count)) }
                else { plan.left.append(.init(name: name(program), what: AccessRules.display(folder, home: home), why: "that would cover too much")) }
            }
        }
        plan.items.sort { ($0.questions, $1.id) > ($1.questions, $0.id) }
        plan.items = Array(plan.items.prefix(most))
        plan.left = Array(Dictionary(plan.left.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }).values.sorted { $0.id < $1.id }.prefix(most))
        return plan
    }

    /// The file or folder a pattern names, absolute: "w ~/p/src/*  [label]" → "/Users/me/p/src/*".
    static func path(of pattern: String, home: String) -> String? {
        guard let space = pattern.firstIndex(of: " ") else { return nil }
        var p = String(pattern[pattern.index(after: space)...]).trimmingCharacters(in: .whitespaces)
        if let label = p.range(of: "  [") { p = String(p[..<label.lowerBound]) }
        if p.hasPrefix("~") { p = home + p.dropFirst() }
        return p.hasPrefix("/") ? p : nil
    }

    /// The folder it is in: the pattern's own folder when it ends in a wildcard, else the file's.
    static func folder(of pattern: String, path: String) -> String {
        for tail in ["/**", "/*"] where path.hasSuffix(tail) { return String(path.dropLast(tail.count)) }
        return (path as NSString).deletingLastPathComponent
    }

    static func commonFolder(_ folders: [String]) -> String? {
        guard var parts = folders.first?.split(separator: "/").map(String.init) else { return nil }
        for f in folders.dropFirst() {
            let other = f.split(separator: "/").map(String.init)
            parts = Array(zip(parts, other).prefix { $0 == $1 }.map(\.0))
        }
        return parts.isEmpty ? nil : "/" + parts.joined(separator: "/")
    }

    /// "30m", "2h", "1d", "today": the start of the window. Two hours when it says nothing Hostwatch reads.
    static func since(_ text: String?, now: Date = Date()) -> Date {
        let raw = (text ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        if raw == "today" { return Calendar.current.startOfDay(for: now) }
        if let unit = raw.last, let n = Double(raw.dropLast()), n > 0 {
            let seconds: Double? = unit == "m" ? 60 : unit == "h" ? 3_600 : unit == "d" ? 86_400 : nil
            if let seconds { return now.addingTimeInterval(-min(n * seconds, 7 * 86_400)) }
        }
        return now.addingTimeInterval(-2 * 3_600)
    }
}
