import Foundation

// MARK: - Exclusion rules (same semantics as the agent)

struct ExclusionRules {
    private struct Rule {
        let scope: String?   // nil = whole process, "proc", "net", "file", "files-of", "net-of"
        let pattern: String
        let isGlob: Bool
    }

    private let rules: [Rule]
    /// Places `files-of:` never hides (sensitive and protected places, ADR 0028), lowercased.
    private let keeps: [String]
    let lines: [String]

    /// Line forms an app card's switch compiles to (ADR 0028), never typed: an app's file activity but in `keep:`
    /// places, and an app's connections (applied in the app, after the threat lists).
    static let cardScopes = ["files-of:", "net-of:", "keep:"]

    init(text: String) {
        var rules: [Rule] = []
        var keeps: [String] = []
        var lines: [String] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            var s = raw.trimmingCharacters(in: .whitespaces)
            if s.isEmpty || s.hasPrefix("#") { continue }
            lines.append(s)
            var scope: String?
            for prefix in ["proc:", "net:", "file:"] + Self.cardScopes where s.lowercased().hasPrefix(prefix) {
                scope = String(prefix.dropLast())
                s = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                break
            }
            guard !s.isEmpty else { continue }
            if scope == "keep" { keeps.append(s.lowercased()); continue }
            rules.append(Rule(scope: scope, pattern: s.lowercased(),
                              isGlob: s.contains("*") || s.contains("?")))
        }
        self.rules = rules
        self.keeps = keeps
        self.lines = lines
    }

    /// A file activity line of an app whose card says not to watch it, outside the places that are always watched.
    private func hidesFile(_ rule: Rule, _ e: ActivityEvent) -> Bool {
        guard e.kind == .file, Self.matches(rule.pattern, glob: rule.isGlob, e.proc, identity: true) else { return false }
        return !Self.kept(e.target, keeps)
    }

    /// Inside a place that is always watched (a prefix, or a folder of it).
    static func kept(_ path: String, _ keeps: [String]) -> Bool {
        let p = path.lowercased()
        return keeps.contains { p == $0 || p.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }
    }

    /// What the filter hides from a list: what it excludes, and a muted app's connections that no threat list knows.
    func hides(_ e: ActivityEvent) -> Bool { excludes(e) || mutesConnection(e) && e.knownBad.isEmpty }

    /// A connection of an app whose card says not to watch its connections. Checked by the app after the threat
    /// lists, so a listed destination still shows: the collector never sees these lines as rules.
    func mutesConnection(_ e: ActivityEvent) -> Bool {
        e.kind == .net && rules.contains { $0.scope == "net-of" && Self.matches($0.pattern, glob: $0.isGlob, e.proc, identity: true) }
    }

    func excludes(_ e: ActivityEvent) -> Bool {
        let kindScope: String = e.kind == .exec ? "proc" : e.kind.rawValue
        for rule in rules {
            if rule.scope == "files-of" { if hidesFile(rule, e) { return true } else { continue } }
            let fields: [String]
            switch rule.scope {
            case nil: fields = [e.name, e.proc]
            case kindScope?: fields = rule.scope == "proc" ? [e.name, e.target] : [e.target]
            default: continue
            }
            let identity = rule.scope == nil || rule.scope == "proc"
            if fields.contains(where: { Self.matches(rule.pattern, glob: rule.isGlob, $0, identity: identity) }) { return true }
        }
        return false
    }

    /// One rule against one value, here and in the collector. A value that names a program (its name or path) is
    /// chosen by that program, so a plain word must be its whole name and a path the program's path or a folder of
    /// it: as a substring, `mdworker` hid anything that put mdworker in its name, ahead of all detection.
    static func matches(_ pattern: String, glob: Bool, _ value: String, identity: Bool) -> Bool {
        guard !value.isEmpty else { return false }
        let v = value.lowercased()
        if glob { return fnmatch(pattern, v, 0) == 0 }
        guard identity else { return v.contains(pattern) }
        if pattern.hasPrefix("/") { return v == pattern || v.hasPrefix(pattern.hasSuffix("/") ? pattern : pattern + "/") }
        return (v as NSString).lastPathComponent == pattern
    }

    /// Saved text from older versions named the Spotlight helpers by a word, which now means that exact name only: the
    /// default lines become the helpers' paths on the sealed system volume.
    static func upgradingDefaults(_ text: String) -> String {
        let old: Set<String> = ["mdworker", "mds_stores"]
        var replaced = false
        var lines: [String] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if old.contains(line.trimmingCharacters(in: .whitespaces).lowercased()) {
                if !replaced { lines += spotlightHelpers }
                replaced = true
            } else {
                lines.append(line)
            }
        }
        return replaced ? lines.joined(separator: "\n") : text
    }
}

private let spotlightSupport = "/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support/"
let spotlightHelpers = ["mdworker", "mdworker_shared", "mds_stores"].map { spotlightSupport + $0 }

let defaultExclusions = [
    "file:/dev/*",
    "file:/System/*",
    "file:/usr/lib/*",
    "file:/usr/share/*",
    "file:/Library/Preferences/*",
    "file:/private/var/db/*",
    "file:/private/var/folders/*",
    "file:*/Library/Caches/*",
    "file:*.dylib",
    "net:127.0.0.1:*",
    "net:[::1]:",
].joined(separator: "\n") + "\n" + spotlightHelpers.joined(separator: "\n") + "\n"

extension ActivityEvent {
    /// Ready-made lines of what not to watch for this row: (menu title, line). Titles name it by its short name (a
    /// command, a host, a folder's name), never a full path. The program by its path, not its name: a name is chosen by
    /// the program, so "curl" would also stop watching anything that calls itself curl.
    var exclusionSuggestions: [(String, String)] {
        var out: [(String, String)] = [("Don't Watch “\(name)”", proc.hasPrefix("/") ? NotWatched.program(proc) : name)]
        switch kind {
        case .exec:
            out.append(("Don't Watch What “\((target as NSString).lastPathComponent)” Starts", "proc:\(target)"))
        case .net:
            if !host.isEmpty, hostSource == "dns" {
                out.append(("Don't Watch \(host)", "net:\(host):*"))
                if let domain = registrableDomain, domain != host {
                    out.append(("Don't Watch *.\(domain)", "net:*.\(domain):*"))
                }
            }
            if let host = remoteHost {
                // IPv6 hosts contain [ ], which glob treats as a class, so use substring form.
                out.append(("Don't Watch \(host)", host.hasPrefix("[") ? "net:\(host):" : "net:\(host):*"))
            }
            out.append(("Don't Watch \(target)", "net:\(target)"))
        case .file:
            let folder = (target as NSString).deletingLastPathComponent
            out.append(("Don't Watch Folder “\((folder as NSString).lastPathComponent)”", "file:\(folder)/*"))
            out.append(("Don't Watch “\((target as NSString).lastPathComponent)”", "file:\(target)"))
        }
        return out
    }

    var fullDetail: String {
        switch kind {
        case .exec: return args.isEmpty ? target : "\(target)  ·  \(args)"
        case .net:
            let tail = inferred ? "  · inferred (\(note))" : ""
            if target.hasPrefix("?") { return "\(extra) destination unknown\(tail)" }
            guard let label = hostLabel else { return "\(extra) \(target)\(tail)" }
            return "\(extra) \(label):\(remotePort)  [\(target)]\(tail)"
        case .file: return "\(extra.padding(toLength: 3, withPad: " ", startingAt: 0)) \(target)"
        }
    }
}
