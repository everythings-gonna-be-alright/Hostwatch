import Foundation

// Is a command line hiding or piping what it runs? Read the way a shell reads it: a pipe or an `eval` counts only
// where a shell would act on it, never inside quotes or in the arguments of jq, git or curl, which are data there.
// source: docs/adr/0031-command-lines-read-as-a-shell.md
enum ShellEvidence {
    /// `name`: the program, in lower case. `args`: its whole command line, as the collector joins it.
    static func isEncoded(name: String, args: String) -> Bool {
        guard !args.isEmpty, name != "security" else { return false }       // its arguments are keychain data
        if matches(blob, args) || StoryEvidence.riskyInline(args) { return true }
        if let script = script(in: args) { return isRisky(script: script) }
        switch name {
        case "base64": return matches(decodeFlag, args)
        case "osascript": return matches(osascript, args)
        case "pwsh", "powershell": return matches(encodedFlag, args)
        case "nc", "ncat", "netcat": return matches(netcatExec, args)
        default: return false
        }
    }

    /// The text a shell was told to run (`zsh -c '…'`, `sudo bash -lc '…'`), or nil. The collector wraps an argument
    /// with spaces in quotes and leaves the ones inside as they are, so the text runs to the last quote.
    static func script(in args: String) -> String? {
        guard let m = shellCommand.firstMatch(in: args, range: whole(args)), let r = Range(m.range, in: args) else { return nil }
        let rest = args[r.upperBound...]
        guard rest.first == "'" else { return String(rest.prefix { $0 != " " }) }
        let body = rest.dropFirst()
        if body.last == "…" { return String(body.dropLast()) }                 // cut by the collector: its last quote is gone
        return String(body.lastIndex(of: "'").map { body[..<$0] } ?? body)
    }

    static func isRisky(script: String, depth: Int = 0) -> Bool {
        guard depth < 4 else { return true }                                // nested this deep is hiding something
        var (text, inner) = withoutHeredocs(script)
        // Quotes that don't close (a cut or masked command) can't be read: judge every word rather than none.
        if let read = withoutQuoted(text) {
            text = read.bare
            inner += read.evaluated
        } else if let r = cutEval.firstMatch(in: text, range: whole(text)).flatMap({ Range($0.range(at: 1), in: text) }) {
            // Cut inside `eval '…`: still fixed text, so its words are judged, not the eval.
            text.replaceSubrange(r, with: ": ; ")
        }
        return risky.contains { matches($0, text) } || inner.contains { isRisky(script: $0, depth: depth + 1) }
    }

    // MARK: Reading the script

    /// The script without the text a shell takes literally. What runs stays: `$(…)` and backticks inside double
    /// quotes. An `eval` of a fixed text hides nothing, so that text is judged instead (`evaluated`): it is how
    /// Claude Code runs every command. Nil when a quote never closes.
    static func withoutQuoted(_ script: String) -> (bare: String, evaluated: [String])? {
        let c = Array(script)
        var bare = "", evaluated: [String] = []
        var i = 0
        while i < c.count {
            if startsEval(c, i, after: bare), let (text, end) = literalWord(c, from: i + 5) {
                evaluated.append(text)
                bare += " : "
                i = end
                continue
            }
            switch c[i] {
            case "#" where bare.last.map { " \t\n;".contains($0) } ?? true:      // a comment, apostrophes and all
                while i < c.count, c[i] != "\n" { i += 1 }
            case "\\":
                if i + 1 < c.count, c[i + 1].isLetter { bare.append(c[i + 1]) }       // \eval is still eval
                i += 2
            case "'":
                guard let end = c[(i + 1)...].firstIndex(of: "'") else { return nil }
                bare += "''"
                i = end + 1
            case "\"":
                guard let (kept, end) = doubleQuoted(c, from: i + 1) else { return nil }
                bare += "\"" + kept + "\""
                i = end
            default:
                bare.append(c[i])
                i += 1
            }
        }
        return (bare, evaluated)
    }

    private static func startsEval(_ c: [Character], _ i: Int, after bare: String) -> Bool {
        guard c[i] == "e", i + 5 < c.count, String(c[i..<i + 5]) == "eval " else { return false }
        return matches(commandStart, bare)
    }

    /// A shell word made only of literal text (`'it'"'"'s'`), and where it ends. Nil when the shell would fill
    /// something in (`"$(curl …)"`, `$x`), or when the word isn't quoted.
    private static func literalWord(_ c: [Character], from start: Int) -> (String, Int)? {
        var i = start, text = ""
        guard i < c.count, c[i] == "'" || c[i] == "\"" else { return nil }
        while i < c.count, !" \t\n;&|<>()".contains(c[i]) {
            switch c[i] {
            case "'":
                guard let end = c[(i + 1)...].firstIndex(of: "'") else { return nil }
                text += String(c[(i + 1)..<end])
                i = end + 1
            case "\"":
                i += 1
                while i < c.count, c[i] != "\"" {
                    if c[i] == "$" || c[i] == "`" { return nil }
                    if c[i] == "\\", i + 1 < c.count { i += 1 }
                    text.append(c[i])
                    i += 1
                }
                guard i < c.count else { return nil }
                i += 1
            case "\\":
                if i + 1 < c.count { text.append(c[i + 1]) }
                i += 2
            case "$", "`":
                return nil
            default:
                text.append(c[i])
                i += 1
            }
        }
        return (text, min(i, c.count))
    }

    /// What runs inside double quotes, and where they end.
    private static func doubleQuoted(_ c: [Character], from start: Int) -> (String, Int)? {
        var i = start, kept = ""
        while i < c.count, c[i] != "\"" {
            if c[i] == "\\" { i += 2; continue }
            if c[i] == "$", i + 1 < c.count, c[i + 1] == "(" {
                guard let end = closing(c, from: i + 2) else { return nil }
                let body = String(c[(i + 2)..<end])
                kept += "$(" + (withoutQuoted(body)?.bare ?? body) + ")"
                i = end + 1
            } else if c[i] == "`" {
                guard let end = c[(i + 1)...].firstIndex(of: "`") else { return nil }
                kept += "$(" + String(c[(i + 1)..<end]) + ")"
                i = end + 1
            } else {
                i += 1
            }
        }
        return i < c.count ? (kept, i + 1) : nil
    }

    /// The `)` that closes a `$(`.
    private static func closing(_ c: [Character], from start: Int) -> Int? {
        var depth = 1, i = start
        while i < c.count {
            switch c[i] {
            case "\\": i += 1
            case "'":
                guard let end = c[(i + 1)...].firstIndex(of: "'") else { return nil }
                i = end
            case "(": depth += 1
            case ")":
                depth -= 1
                if depth == 0 { return i }
            default: break
            }
            i += 1
        }
        return nil
    }

    /// A heredoc's lines are a file or a program's input, not commands, unless a shell reads them (`bash <<EOF`).
    static func withoutHeredocs(_ script: String) -> (text: String, shellInput: [String]) {
        var text = script, input: [String] = []
        for _ in 0..<20 {
            guard let m = heredoc.firstMatch(in: text, range: whole(text)), let all = Range(m.range, in: text),
                  let line = Range(m.range(at: 1), in: text), let body = Range(m.range(at: 4), in: text) else { break }
            if matches(shellReads, String(text[line])) { input.append(String(text[body])) }
            text.replaceSubrange(all, with: text[line].replacingOccurrences(of: "<<", with: "") + "\n")
        }
        return (text, input)
    }

    // MARK: What counts

    private static let sh = #"(?:\S*/)?(?:ba|z|da|k|tc|c|fi)?sh(?=$|[\s;&|()<>"'])"#
    private static let interpreter = #"(?:\S*/)?(?:python[\d.]*|perl|ruby|node|php|osascript)"#
    private static let launcher = #"(?:(?:sudo|env|command|exec|nohup|time)\s+(?:-\S+\s+)*)*"#

    private static let risky: [NSRegularExpression] = [
        #"\bbase64\s+(?:-d|-D|--decode)\b"#,
        #"(?<!\|)\|&?\s*"# + launcher + sh,                                           // … | sudo sh
        #"(?<!\|)\|&?\s*"# + launcher + interpreter + #"\s*(?:-\s*)?(?:$|[|;&)\n<>])"#,  // … | python3, a program from the pipe
        #"(?<!\|)\|[^|;&\n]*\bxargs\b[^|;&\n]*\s"# + sh,                              // … | xargs sh -c
        #"(?:\b(?:source|eval)|(?:^|[\s;&|(])\.|"# + sh + #")\s(?:-\S+\s+)*"?[<$]\(\s*(?:\S*/)?(?:curl|wget)\b"#,  // sh <(curl …)
        #"(?:^|[;&|({\n]|\b(?:then|do|else)\s)\s*eval\s"#,
        #"\bosascript\s+(?:-\S+\s+)*-e\b"#,
        #"\b(?:pwsh|powershell)\b[^|;&\n]*\s-enc(?:odedcommand)?\b"#,
        #"/dev/(?:tcp|udp)/"#,                                                        // a reverse shell
        #"\b(?:nc|ncat|netcat)\s(?:[^|;&\n]*\s)?-[a-z]*e\b"#,
    ].map(regex)

    /// Where a command may begin.
    private static let commandStart = regex(#"(?:^|[;&|({\n]|\b(?:then|do|else)\s)\s*$"#)
    private static let cutEval = regex(#"(?:^|[;&|({\n]|\b(?:then|do|else)\s)\s*(eval\s+')(?=[^']*(?:'[^']*'[^']*)*$)"#)
    private static let launchers = "sudo|env|timeout|gtimeout|nohup|nice|time|caffeinate|arch|stdbuf|xargs"
    private static let shellCommand = regex(#"^(?:(?:\S*/)?(?:"# + launchers + #")\s(?:[^']*?\s)?)?-?(?:\S*/)?(?:ba|z|da|k|tc|c|fi)?sh\s+"#
        + #"(?:[-+]\S+\s+(?:[a-z]+\s+)??)*?-[a-z]*c\s+(?:-[a-z]+\s+)*"#)
    private static let heredoc = regex(#"([^\n]*<<-?[ \t]*(['"]?)(\w+)\2[^\n]*)\n(.*?)\n[ \t]*\3[ \t]*(?=\n|$)"#, [.dotMatchesLineSeparators])
    private static let shellReads = regex(#"(?:^|[|;&(\s])"# + sh + #"[^|;&\n]*<<"#)
    private static let decodeFlag = regex(#"\s(?:-d|-D|--decode)\b"#)
    private static let osascript = regex(#"\s-e\b"#)
    private static let encodedFlag = regex(#"\s-enc(?:odedcommand)?\b"#)
    private static let netcatExec = regex(#"\s-[a-z]*e\b"#)
    private static let blob = regex(#"[A-Za-z0-9+/]{120,}={0,2}"#)

    private static func regex(_ p: String) -> NSRegularExpression { regex(p, []) }
    private static func regex(_ p: String, _ more: NSRegularExpression.Options) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: more.union(.caseInsensitive))
    }
    private static func whole(_ s: String) -> NSRange { NSRange(s.startIndex..., in: s) }
    private static func matches(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: whole(s)) != nil }
}
