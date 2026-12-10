import Foundation

/// Python's inline code (`python3 -c …`) by what it imports, when all of it is calm: only modules that read, parse and
/// print, nothing that could run other code, write a file or reach out. Anything else keeps its full text, as a shell's
/// command line does (`CommandShape`). source: docs/adr/0026-command-shapes-and-local-ports.md
enum PythonShape {
    /// Modules that only compute, parse or read. Not `os`, `subprocess`, `pathlib`, `shutil`, `socket`, `urllib`,
    /// `base64`, `pickle`, `importlib`, `ctypes`: they run, write, reach out or decode a payload. Not `operator` or
    /// `string` (they look attributes up by a name built at run time), nor `typing` or `dataclasses` (they evaluate
    /// text as code).
    static let calmModules: Set<String> = [
        "json", "sys", "re", "csv", "collections", "itertools", "functools", "math", "statistics", "datetime", "time",
        "textwrap", "pprint", "difflib", "unicodedata", "decimal", "fractions", "heapq", "bisect", "random", "glob",
        "fnmatch", "shlex", "hashlib", "yaml", "tomllib",
    ]

    /// Names that run code or reach past the imports: `exec`, `getattr(x, name)`, a frame's builtins, and the modules
    /// a calm one carries as a plain attribute (`glob.os`, `fnmatch.posixpath`, `yaml.io`).
    static let unsafeNames: Set<String> = [
        "exec", "eval", "compile", "getattr", "setattr", "delattr", "globals", "locals", "vars", "help", "modules",
        "f_builtins", "f_globals", "f_locals", "f_back", "f_code", "gi_frame", "gi_code", "cr_frame", "tb_frame",
        "tb_next", "co_code", "os", "io", "posix", "posixpath", "nt", "ntpath", "subprocess", "builtins", "importlib",
        "ctypes", "codecs", "shutil", "pathlib", "tempfile", "socket", "urllib", "http", "pty", "signal",
    ]

    /// Text that is never calm: dunders (`__import__`, `__builtins__`), private attributes (`sys._getframe`), escapes
    /// that spell a name.
    static let unsafeText = ["__", "._", "\\x", "\\u", "\\N", "\\0"]

    /// YAML's loaders that build Python objects. `yaml.safe_load` and `json.load` stay calm.
    static func unsafeYAML(_ text: String, _ words: Set<String>) -> Bool {
        let rest = text.replacingOccurrences(of: "json.load", with: "")
        return [".load(", ".load_all(", ".full_load", ".unsafe_load", "Loader", "add_constructor", "from yaml"]
            .contains(where: rest.contains) || words.contains("load")
    }

    /// "import json,sys" (or "no imports") for calm code, nil for anything else.
    static func of(_ code: String) -> String? {
        guard code.count <= 4000, code.allSatisfy(\.isASCII) else { return nil }   // NFKC: "ｅｘｅｃ" is exec
        let text = code
        guard !unsafeText.contains(where: text.contains) else { return nil }
        let words = identifiers(text)
        guard !words.contains(where: { unsafeNames.contains($0) || $0.hasPrefix("breakpoint") }), opensOnlyToRead(text)
        else { return nil }
        guard let modules = imports(text), modules.isSubset(of: calmModules),
              !modules.contains("yaml") || !unsafeYAML(text, words) else { return nil }
        return modules.isEmpty ? "no imports" : "import " + modules.sorted().joined(separator: ",")
    }

    /// The pattern of a Python's calm inline code: "/usr/bin/python3 -c ‹import json,sys …›".
    static func pattern(python target: String, flag: String, code: String) -> String? {
        guard flag == "-c", (target as NSString).lastPathComponent.lowercased().hasPrefix("python"), let shape = of(code)
        else { return nil }
        return "\(target) \(flag) ‹\(shape) …›"
    }

    static func identifiers(_ text: String) -> Set<String> {
        var out: Set<String> = [], cur = ""
        for c in text {
            if c.isLetter || c.isNumber || c == "_" { cur.append(c) } else { if !cur.isEmpty { out.insert(cur) }; cur = "" }
        }
        if !cur.isEmpty { out.insert(cur) }
        return out
    }

    /// Every module imported, by its top name; nil when an import can't be read (`import(`, a relative one).
    static func imports(_ text: String) -> Set<String>? {
        var modules: Set<String> = []
        for statement in text.split(whereSeparator: { $0 == "\n" || $0 == ";" }) {
            let words = statement.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let i = words.firstIndex(where: { $0 == "import" || $0 == "from" }) else { continue }
            if words[i] == "from" {
                guard i + 1 < words.count, let top = words[i + 1].split(separator: ".").first, !top.isEmpty else { return nil }
                modules.insert(String(top))
            } else {
                let list = words[(i + 1)...].joined(separator: " ").split(separator: ",")
                guard !list.isEmpty else { return nil }
                for item in list {
                    guard let name = item.split(separator: " ").first?.split(separator: ".").first, !name.isEmpty else { return nil }
                    modules.insert(String(name))
                }
            }
        }
        return modules
    }

    /// `open(path)` reads. `open(path, "w")`, `open(p, mode=m)` or `open` passed around (`f = open`) may write.
    static func opensOnlyToRead(_ text: String) -> Bool {
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let isStart = i == 0 || !(chars[i - 1].isLetter || chars[i - 1].isNumber || chars[i - 1] == "_" || chars[i - 1] == ".")
            if isStart, i + 4 <= chars.count, String(chars[i..<i + 4]) == "open" {
                var j = i + 4
                if j < chars.count, chars[j].isLetter || chars[j].isNumber || chars[j] == "_" { i = j; continue }   // "opened"
                while j < chars.count, chars[j] == " " { j += 1 }
                guard j < chars.count, chars[j] == "(" else { return false }
                var depth = 0
                while j < chars.count {
                    switch chars[j] {
                    case "(", "[", "{": depth += 1
                    case ")", "]", "}": depth -= 1
                    case "," where depth == 1: return false
                    default: break
                    }
                    if depth == 0 { break }
                    j += 1
                }
                i = j
            }
            i += 1
        }
        return true
    }
}
