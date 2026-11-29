import Foundation

/// A shell command line by what it runs ("kubectl get"), when all of it is calm: only known read-only programs and
/// verbs, nothing that could run hidden code, write a file or reach out. Anything else keeps its full text, so a
/// pattern never hides a pipe into a shell, a download or a substitution. source: docs/adr/0026-command-shapes-and-local-ports.md
enum CommandShape {
    /// Programs that only read or print, by name: an empty set means any arguments, otherwise the allowed verbs.
    static let calm: [String: Set<String>] = {
        var t: [String: Set<String>] = [:]
        for p in ["printf", "echo", "ls", "cat", "head", "tail", "wc", "grep", "egrep", "fgrep", "rg", "sort", "uniq",
                  "cut", "tr", "jq", "yq", "which", "pwd", "date", "uname", "basename", "dirname", "realpath", "stat",
                  "file", "du", "df", "true", "false", "test", "[", "sleep", "find", "column", "diff", "cmp", "md5",
                  "shasum", "nl", "paste", "comm", "seq", "id", "whoami", "hostname", "sw_vers",
                  "gcc", "cc", "clang", "c++", "g++"] { t[p] = [] }
        t["kubectl"] = ["get", "describe", "logs", "explain", "api-resources", "api-versions", "version", "top"]
        t["helm"] = ["list", "ls", "status", "get", "history", "show", "search", "template", "lint", "version"]
        t["git"] = ["status", "log", "diff", "show", "rev-parse", "branch", "ls-files", "blame", "describe", "shortlog"]
        t["docker"] = ["ps", "images", "inspect", "logs", "version", "info"]
        t["go"] = ["version", "env", "list"]
        t["terraform"] = ["fmt", "version"]
        t["brew"] = ["list", "info"]
        t["npm"] = ["ls"]
        return t
    }()

    /// Arguments that turn a calm program into one that runs or deletes something: find's actions, a compiler's
    /// plugins, other tool folders and spec files, sort's helper program, arguments read from a file.
    static let unsafeArguments: Set<String> = ["-exec", "-execdir", "-ok", "-okdir", "-delete", "-fprint", "-fls",
                                               "-fplugin", "-load", "-Xclang", "-Xlinker", "-wrapper", "--pre",
                                               "-specs", "--plugin", "--compress-program"]

    static func unsafe(_ word: String) -> Bool {
        if unsafeArguments.contains(word) || word.hasPrefix("@") || word.hasPrefix("-B") { return true }
        if word.hasPrefix("-Wl,") && word.contains("plugin") { return true }
        return unsafeArguments.contains { word.hasPrefix($0 + "=") }
    }

    /// Shells whose `-c` command lines are read this way (not python's or node's inline code).
    static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh"]

    /// "kubectl get" or "printf ; gcc" for a calm command line, nil for anything else.
    static func of(_ command: String) -> String? {
        guard command.count <= 4000 else { return nil }
        // Redirections to nowhere are calm, any other redirection writes or reads a file.
        var line = command
        for quiet in ["2>/dev/null", "&>/dev/null", ">/dev/null", "2>&1", "1>&2", ">&2"] {
            line = line.replacingOccurrences(of: quiet, with: " ")
        }
        for hidden in ["$(", "`", "<(", ">(", "<<", ">", "<", "\\\n"] where line.contains(hidden) { return nil }
        // A lone "&" runs something in the background, "&&" is only "and then".
        if line.replacingOccurrences(of: "&&", with: "").contains("&") { return nil }
        var shapes: [String] = []
        for segment in CommandGuard.segments(line) {
            let words = CommandGuard.tokens(segment)
            guard let first = words.first, !first.contains("="), !first.hasPrefix("$"), !first.hasPrefix("-") else { return nil }
            let program = (first as NSString).lastPathComponent
            guard let verbs = calm[program], !words.dropFirst().contains(where: unsafe) else { return nil }
            var shape = program
            if !verbs.isEmpty {
                guard let verb = words.dropFirst().first(where: { !$0.hasPrefix("-") }), verbs.contains(verb) else { return nil }
                shape += " " + verb
            }
            if !shapes.contains(shape) { shapes.append(shape) }
        }
        return shapes.isEmpty ? nil : shapes.joined(separator: " ; ")
    }

    /// The pattern of a shell's calm command line: "/bin/zsh -c ‹kubectl get …›".
    static func pattern(shell target: String, flag: String, command: String) -> String? {
        guard shells.contains((target as NSString).lastPathComponent.lowercased()), let shape = of(command) else { return nil }
        return "\(target) \(flag) ‹\(shape) …›"
    }

    /// A saved pattern's command line, when it was stored whole (under 80 characters, so nothing was cut off): an
    /// earlier pattern can then move into its shape. A cut one never does, since what was cut could be anything.
    static func savedCommand(_ pattern: String) -> (target: String, flag: String, command: String)? {
        guard let open = pattern.range(of: " ‹"), pattern.hasSuffix("›") else { return nil }
        let head = pattern[..<open.lowerBound].split(separator: " ")
        guard head.count == 2 else { return nil }
        let command = String(pattern[open.upperBound..<pattern.index(before: pattern.endIndex)])
        guard command.count < 80, !command.hasSuffix(" …") else { return nil }
        return (String(head[0]), String(head[1]), command)
    }
}
