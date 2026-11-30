import Foundation

// MARK: - Exclusion rules (same semantics as the agent)

struct ExclusionRules {
    private struct Rule {
        let scope: String?   // nil = whole process, "proc", "net", "file"
        let pattern: String
        let isGlob: Bool
    }

    private let rules: [Rule]
    let lines: [String]

    init(text: String) {
        var rules: [Rule] = []
        var lines: [String] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            var s = raw.trimmingCharacters(in: .whitespaces)
            if s.isEmpty || s.hasPrefix("#") { continue }
            lines.append(s)
            var scope: String?
            for prefix in ["proc:", "net:", "file:"] where s.lowercased().hasPrefix(prefix) {
                scope = String(prefix.dropLast())
                s = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                break
            }
            guard !s.isEmpty else { continue }
            rules.append(Rule(scope: scope, pattern: s.lowercased(),
                              isGlob: s.contains("*") || s.contains("?")))
        }
        self.rules = rules
        self.lines = lines
    }

    func excludes(_ e: ActivityEvent) -> Bool {
        let kindScope: String = e.kind == .exec ? "proc" : e.kind.rawValue
        for rule in rules {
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

let exclusionHelp = """
One pattern per line, case-insensitive. Lines starting with # are ignored.
With * or ? it is a glob (whole value must match). Otherwise a program is matched
by its exact name or its path (or a folder it is in), and a host or file by substring.
  name-or-path      hide everything from matching processes
  proc:<pattern>    hide spawns of matching executables
  net:<pattern>     hide connections to matching remote host:port
  file:<pattern>    hide opens of matching file paths
"""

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
    /// Ready-made exclusion patterns for this row: (menu title, pattern).
    /// Menu titles name what each hides by its short name (a command, a host, a folder's name), never a full path.
    var exclusionSuggestions: [(String, String)] {
        var out: [(String, String)] = [("Hide “\(name)”", name)]
        switch kind {
        case .exec:
            out.append(("Hide What “\((target as NSString).lastPathComponent)” Starts", "proc:\(target)"))
        case .net:
            if !host.isEmpty, hostSource == "dns" {
                out.append(("Hide \(host)", "net:\(host):*"))
                if let domain = registrableDomain, domain != host {
                    out.append(("Hide *.\(domain)", "net:*.\(domain):*"))
                }
            }
            if let host = remoteHost {
                // IPv6 hosts contain [ ], which glob treats as a class, so use substring form.
                out.append(("Hide \(host)", host.hasPrefix("[") ? "net:\(host):" : "net:\(host):*"))
            }
            out.append(("Hide \(target)", "net:\(target)"))
        case .file:
            let folder = (target as NSString).deletingLastPathComponent
            out.append(("Hide Folder “\((folder as NSString).lastPathComponent)”", "file:\(folder)/*"))
            out.append(("Hide “\((target as NSString).lastPathComponent)”", "file:\(target)"))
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
