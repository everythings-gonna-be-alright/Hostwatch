import Foundation

/// A macOS shim passing the command it was given to the real program: `/bin/sh` to bash, `/usr/bin/python3` to the
/// developer tools' python3, that to its framework, that to `Python.app`. The shim never runs anything else, so the
/// launch after it adds nothing: the command was judged when the shim started. Routine, so one command asks once, not
/// three times. From a shim to a developer folder only when the target is sealed or Apple's own (a fake Xcode named by
/// DEVELOPER_DIR stays a launch of its own). Within one Python framework (Homebrew's too) the app copy has the
/// parent's own trust, and a replaced binary is still raised by signing. source:
/// docs/adr/0041-one-decision-per-command.md
enum Handoff {
    /// Where Xcode and the Command Line Tools keep their programs, normalised as patterns write them.
    private static let developer = #"(/Applications/Xcode[^/]*\.app/Contents/Developer|/Library/Developer/CommandLineTools)"#
    private static let framework = #"/Library/Frameworks/Python#?\.framework/Versions/[#.]+"#

    /// Why this launch is the command its parent was given, or nil. `parent` is the raw path, `pattern` the pattern.
    static func reason(parent: String, pattern: String) -> String? {
        if let framework = ownFramework(parent),
           starts(pattern, SignatureBuilder.normalize(framework) + "/Resources/Python.app/Contents/MacOS/Python") {
            return "Python hands the command to its app copy"
        }
        let name = (parent as NSString).lastPathComponent
        if parent == "/bin/sh", ["/bin/bash", "/bin/zsh", "/bin/dash"].contains(where: { starts(pattern, $0) }) {
            return "macOS: /bin/sh hands the command to the shell it stands for"
        }
        if parent == "/usr/bin/" + name, match(pattern, "^" + developer + "/usr/bin/" + NSRegularExpression.escapedPattern(for: name) + "( |$)") {
            return "macOS: \(parent) hands the command to the developer tools' \(name)"
        }
        // Inside one developer folder: its python3, then the framework's python3.x, then Python.app.
        guard let dev = firstMatch(parent, "^" + developer), parent.hasPrefix(dev) else { return nil }
        let here = NSRegularExpression.escapedPattern(for: SignatureBuilder.normalize(dev))
        let rest = String(parent.dropFirst(dev.count))
        if rest == "/usr/bin/python3", match(pattern, "^" + here + framework + #"/bin/python3[.0-9]*( |$)"#) {
            return "macOS: the developer tools' python3 hands the command to its Python"
        }
        return nil
    }

    /// The Python framework version a `bin/python3.x` belongs to: ".../Python.framework/Versions/3.13".
    private static func ownFramework(_ program: String) -> String? {
        firstMatch(program, #"^.+/Python3?\.framework/Versions/[0-9.]+(?=/bin/python[0-9.]*$)"#)
    }

    /// What a handoff may land on: sealed, Apple's own and intact, or the app copy inside the parent's own framework.
    static func trusted(_ target: String, parent: String, signing: SigningCache) -> Bool {
        if let framework = ownFramework(parent), target == framework + "/Resources/Python.app/Contents/MacOS/Python" { return true }
        return SignatureBuilder.isSealedSystem(target)
            || signing.enabled && signing.identity(target).map { $0.apple && $0.valid != false } == true
    }

    private static func starts(_ pattern: String, _ program: String) -> Bool {
        pattern == program || pattern.hasPrefix(program + " ")
    }

    private static func match(_ text: String, _ regex: String) -> Bool { firstMatch(text, regex) != nil }

    private static func firstMatch(_ text: String, _ regex: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: regex),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range, in: text) else { return nil }
        return String(text[r])
    }
}
