import Foundation

/// Light syntax colouring for a difference: keywords, strings, comments and numbers, a line at a time. Offsets are in
/// UTF-8: every edge is a plain ASCII character, so they never cut a letter in half. Pure.
enum CodeInk {
    enum Kind: Sendable { case keyword, string, comment, number }

    struct Span: Equatable, Sendable {
        var range: Range<Int>
        var kind: Kind
    }

    /// Past this a line is data, not code to read.
    static let lineLimit = 2_000

    struct Language: Sendable {
        var keywords: Set<String>
        var lineComments: [String]
        var block: (open: String, close: String)?
        /// Strings that run over lines: """ and `.
        var long: [String] = []
        var quotes: Set<UInt8> = [UInt8(ascii: "\""), UInt8(ascii: "'")]
    }

    /// What a line starts inside of, carried from the one before: the text that ends it, and its colour.
    struct State: Equatable, Sendable {
        fileprivate var close: [UInt8] = []
        fileprivate var kind = Kind.comment
        init() {}
    }

    static func spans(_ line: String, _ lang: Language, state: inout State) -> [Span] {
        let s = Array(line.utf8)
        guard s.count <= lineLimit else { return [] }
        var out: [Span] = []
        var i = 0
        func at(_ mark: String, _ i: Int) -> Bool { s[i...].starts(with: mark.utf8) }
        /// To the end of what is open, or the end of the line.
        func finish(_ close: [UInt8], from: Int) -> (end: Int, closed: Bool) {
            var j = from
            while j < s.count {
                if s[j] == UInt8(ascii: "\\"), close.first != UInt8(ascii: "*") { j += 2; continue }
                if s[j...].starts(with: close) { return (j + close.count, true) }
                j += 1
            }
            return (s.count, false)
        }
        if !state.close.isEmpty {
            let (end, closed) = finish(state.close, from: 0)
            if end > 0 { out.append(Span(range: 0..<end, kind: state.kind)) }
            if closed { state = State() }
            i = end
        }
        while i < s.count {
            let c = s[i]
            if lang.lineComments.contains(where: { at($0, i) && ($0 != "#" || i == 0 || s[i - 1] == 32 || s[i - 1] == 9) }) {
                out.append(Span(range: i..<s.count, kind: .comment))
                return out
            }
            let opens: (mark: String, close: String, kind: Kind)? = lang.block.flatMap { at($0.open, i) ? ($0.open, $0.close, .comment) : nil }
                ?? lang.long.first { at($0, i) }.map { ($0, $0, .string) }
            if let opens {
                let close = Array(opens.close.utf8)
                let (end, closed) = finish(close, from: i + opens.mark.utf8.count)
                out.append(Span(range: i..<end, kind: opens.kind))
                if !closed { state.close = close; state.kind = opens.kind }
                i = end
            } else if lang.quotes.contains(c) {
                let (end, closed) = finish([c], from: i + 1)
                // An apostrophe in plain words opens nothing.
                if closed { out.append(Span(range: i..<min(end, s.count), kind: .string)) }
                i = closed ? end : i + 1
            } else if isWord(c) {
                var j = i + 1
                while j < s.count, isWord(s[j]) { j += 1 }
                if isDigit(c) {
                    while j < s.count, s[j] == UInt8(ascii: "."), j + 1 < s.count, isDigit(s[j + 1]) {
                        j += 1
                        while j < s.count, isWord(s[j]) { j += 1 }
                    }
                    out.append(Span(range: i..<j, kind: .number))
                } else if lang.keywords.contains(String(decoding: s[i..<j], as: UTF8.self)) {
                    out.append(Span(range: i..<j, kind: .keyword))
                }
                i = j
            } else {
                i += 1
            }
        }
        return out
    }

    static func isWord(_ c: UInt8) -> Bool { c >= 0x80 || isDigit(c) || c == UInt8(ascii: "_") || (c | 0x20) >= 97 && (c | 0x20) <= 122 }
    static func isDigit(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }

    // MARK: Languages

    /// By the file's name. Nil for prose and anything unknown: no colour beats a wrong one.
    static func language(of path: String) -> Language? {
        let name = (path as NSString).lastPathComponent.lowercased()
        switch (name as NSString).pathExtension {
        case "swift": return swift
        case "js", "jsx", "mjs", "cjs", "ts", "tsx", "vue", "svelte": return script
        case "c", "h", "m", "mm", "cc", "cpp", "hpp", "java", "kt", "cs", "go", "rs", "scala", "dart", "php", "proto": return cLike
        case "css", "scss", "less": return Language(keywords: [], lineComments: [], block: ("/*", "*/"))
        case "py", "pyi": return python
        case "rb", "sh", "bash", "zsh", "fish", "pl", "r", "nix": return shell
        case "yml", "yaml", "toml", "ini", "conf", "cfg", "env", "tf", "hcl", "properties": return settings
        case "json", "jsonc", "json5": return Language(keywords: ["true", "false", "null"], lineComments: ["//"], quotes: [UInt8(ascii: "\"")])
        case "sql": return sql
        case "lua", "hs": return Language(keywords: common, lineComments: ["--"])
        default: return ["makefile", "dockerfile", "gemfile", "rakefile", "brewfile", ".zshrc", ".bashrc", ".gitignore", ".env"].contains(name) ? shell : nil
        }
    }

    private static func words(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

    private static let common = words("if else for while do return break continue switch case default true false try catch throw in is as")
    private static let swift = Language(keywords: common.union(words("""
        actor any as associatedtype async await class defer deinit enum extension fallthrough fileprivate final func get guard import indirect \
        init inout internal isolated lazy let mutating nil nonisolated open operator override private protocol public repeat required rethrows \
        self Self set some static struct subscript super throws typealias unowned var weak where willSet didSet
        """)), lineComments: ["//"], block: ("/*", "*/"), long: ["\"\"\""], quotes: [UInt8(ascii: "\"")])
    private static let script = Language(keywords: common.union(words("""
        abstract async await class const debugger declare delete enum export extends finally from function get implements import instanceof \
        interface let namespace new null of private protected public readonly set static super this type typeof undefined var void yield
        """)), lineComments: ["//"], block: ("/*", "*/"), long: ["`"])
    private static let cLike = Language(keywords: common.union(words("""
        abstract auto bool boolean byte chan char class const crate defer double enum extends extern final finally float fn fun func go goto \
        impl implements import include int interface internal let long loop map match mod mut namespace new nil null nullptr object override \
        package private protected pub public range ref register self short signed sizeof static string struct super synchronized template this \
        trait type typedef typename union unsafe unsigned use using val var virtual void volatile when where
        """)), lineComments: ["//"], block: ("/*", "*/"))
    private static let python = Language(keywords: common.union(words("""
        and assert async await class def del elif except finally from global import lambda None nonlocal not or pass raise self True False \
        with yield match
        """)), lineComments: ["#"], long: ["\"\"\"", "'''"])
    private static let shell = Language(keywords: common.union(words("""
        alias begin class def done elif elsif end ensure esac exec export fi function local module nil module require rescue self set shift \
        source then unless until unset yield FROM RUN COPY ADD ENV ARG CMD ENTRYPOINT WORKDIR EXPOSE USER
        """)), lineComments: ["#"])
    private static let settings = Language(keywords: words("true false null yes no on off resource variable module output provider data"), lineComments: ["#"])
    private static let sql = Language(keywords: {
        let w = words("""
            select from where and or not null insert into values update set delete create table index view drop alter add column primary key \
            foreign references join left right inner outer on group by order having limit offset union all distinct as case when then else end \
            begin commit rollback with returning default unique constraint exists in is like between asc desc
            """)
        return w.union(w.map { $0.uppercased() })
    }(), lineComments: ["--"], block: ("/*", "*/"))
}
