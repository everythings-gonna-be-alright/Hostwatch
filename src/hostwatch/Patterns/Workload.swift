import Foundation

/// Patterns of one kind of work ("iOS development, I need simulators"), to be marked Safe together.
/// source: docs/adr/0037-workload-approval.md
struct WorkloadProposal: Equatable, Sendable {
    struct Item: Equatable, Identifiable, Sendable {
        var id: String               // the pattern's key
        var kind: EventKind
        var program: String
        var pattern: String
        var does: String
        /// Who signed the program, in one word.
        var signer = ""
        var count: Int
        /// The pattern with Hostwatch's own facts about it, for the second check.
        var facts: String
        /// The program's path: what a "Leave out:" line names.
        var path = ""
        /// What you decided before about this program's patterns of this kind: "You marked 9 like it Safe".
        var precedent: String?
    }
    struct Left: Equatable, Identifiable, Sendable {
        var id: String
        var program: String
        var pattern: String
        var why: String
    }

    var purpose: String
    var items: [Item] = []
    /// Matched, but only you may decide it, one by one.
    var left: [Left] = []
    /// Matching patterns beyond what one list takes.
    var more = 0

    struct Program: Identifiable { let id: String; let name: String; let signer: String; let items: [Item] }

    /// By program, in the list's order. One name by two makers is two programs.
    static func programs(_ items: [Item]) -> [Program] {
        var order: [String] = []
        let groups = Dictionary(grouping: items) { i in
            let key = i.program + "\n" + i.signer
            if !order.contains(key) { order.append(key) }
            return key
        }
        return order.map { Program(id: $0, name: groups[$0]![0].program, signer: groups[$0]![0].signer, items: groups[$0]!) }
    }
}

/// What may be on such a list, decided by facts and never by a model. Pure.
enum WorkloadRules {
    static let most = 60, mostTerms = 12

    // MARK: Leave out

    static let leaveOut = "Leave out:"

    /// Your words without their "Leave out:" lines, and what those lines name. The lines keep a program off the list
    /// however it was found, so a second check that stopped on it doesn't stop again.
    static func leftOut(_ text: String) -> (words: String, out: [String]) {
        var words: [Substring] = [], out: [String] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.lowercased().hasPrefix(leaveOut.lowercased()) {
                let name = t.dropFirst(leaveOut.count).trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { out.append(name) }
            } else { words.append(line) }
        }
        return (words.joined(separator: "\n"), out)
    }

    /// Named by a "Leave out:" line: its path or its name holds the words, in any case.
    static func isLeftOut(_ item: WorkloadProposal.Item, _ out: [String]) -> Bool {
        out.contains { o in [item.path, item.program].contains { !$0.isEmpty && $0.localizedCaseInsensitiveContains(o) } }
    }

    /// The lines that leave these programs out, by path when it is known: a bare name could be another program's too.
    static func leaveOutLines(_ items: [WorkloadProposal.Item]) -> [String] {
        var seen = Set<String>()
        return items.map { $0.path.isEmpty ? $0.program : $0.path }.filter { seen.insert($0).inserted }.map { "\(leaveOut) \($0)" }
    }

    /// Words that are in every path or host and would pull in all there is.
    private static let everywhere: Set<String> = ["app", "apps", "apple", "com", "org", "net", "www", "usr", "bin", "sbin", "lib", "library", "system", "users",
                                                  "user", "home", "macos", "contents", "applications", "application", "support", "frameworks", "private", "var",
                                                  "tmp", "tcp", "udp", "http", "https", "internet", "services", "service", "versions", "resources", "documents",
                                                  "file", "files", "data", "caches", "opt", "local", "etc", "the", "and"]

    static func terms(_ raw: [String]) -> [String] {
        var seen: [String] = []
        for t in raw.prefix(40) {
            let word = AssistantTools.plain(t, 60).lowercased()
            guard Glob.literalCount(word) >= 3, !word.contains("*"), !everywhere.contains(word.trimmingCharacters(in: .punctuationCharacters)),
                  !seen.contains(word) else { continue }
            seen.append(word)
        }
        return Array(seen.prefix(mostTerms))
    }

    /// The term as a word of its own: "ios" is in "com.apple.ios" and "iOSSupport", not in "helios".
    static func matches(_ text: String, _ term: String) -> Bool {
        var from = text.startIndex
        while let r = text.range(of: term, options: .caseInsensitive, range: from..<text.endIndex) {
            if r.lowerBound == text.startIndex { return true }
            let before = text[text.index(before: r.lowerBound)], first = text[r.lowerBound]
            if !before.isLetter || before.isLowercase && first.isUppercase { return true }
            from = text.index(after: r.lowerBound)
        }
        return false
    }

    static func matches(_ e: SignatureEntry, _ terms: [String]) -> Bool { Words(e).have(terms) }

    /// What a pattern's words are, made once for any number of searches.
    struct Words {
        private let texts: [String], all: NSString
        init(_ e: SignatureEntry) {
            texts = [e.process, e.pattern, e.exampleTarget, e.exampleProc, e.exampleHost ?? ""]
            all = NSString(string: texts.joined(separator: "\n"))
        }
        /// One plain search over everything first: nearly every pattern has none of the words, and Pattern Composer asks
        /// for every kind of work at once.
        func have(_ terms: [String]) -> Bool {
            terms.contains { t in all.range(of: t, options: [.caseInsensitive, .literal]).length > 0 && texts.contains { WorkloadRules.matches($0, t) } }
        }
    }

    struct Facts: Sendable {
        var code: CodeOrigin
        /// What launches it, for a launch pattern.
        var starter: CodeOrigin?
        var replaced: String?
        var inStory = false
        var warnings: [String] = []
        var now = Date()
    }

    /// Your decisions on one program's patterns of one kind ("exec|/usr/bin/git"), counted.
    struct Precedent: Equatable, Sendable {
        var safe = 0
        var stopped = 0
    }

    static func precedents(_ yours: [SignatureEntry]) -> [String: Precedent] {
        var out: [String: Precedent] = [:]
        for e in yours {
            if e.status == .safe { out["\(e.kind.rawValue)|\(e.process)", default: Precedent()].safe += 1 }
            if e.status == .suspicious || e.status == .dangerous { out["\(e.kind.rawValue)|\(e.process)", default: Precedent()].stopped += 1 }
        }
        return out
    }

    /// What your history says about one pattern in a list: why it is left for you (you stopped one like it, went back
    /// on it, answered Block to it), or a note for its row (you marked ones like it Safe, answered Allow each time).
    static func history(_ e: SignatureEntry, _ p: [String: Precedent], _ h: DecisionHistory) -> (left: String?, note: String?) {
        if let t = h.tally(e.id), t.takenBack > 0 { return ("you took it back before", nil) }
        if h.doubted(e.id) { return ("you changed your mind about it before", nil) }
        if h.answered(e.id) == false { return ("you answered Block each time it asked", nil) }
        let mine = p["\(e.kind.rawValue)|\(e.process)"] ?? Precedent()
        if mine.stopped > 0 { return ("you marked \(mine.stopped) like it Suspicious or Dangerous", nil) }
        var notes: [String] = []
        if mine.safe > 0 { notes.append("You marked \(mine.safe) like it Safe") }
        if h.answered(e.id) == true, let n = h.tally(e.id)?.allowOnce { notes.append("you answered Allow \(n) times") }
        guard !notes.isEmpty else { return (nil, nil) }
        return (nil, notes.joined(separator: ", "))
    }

    /// Why this pattern can't be approved in a list, or nil. Stricter than what an AI may do alone (`aiSafeRefusal`):
    /// here one press decides many, and nobody reads each as closely.
    static func refusal(_ e: SignatureEntry, _ f: Facts) -> String? {
        if let why = e.reopened { return "it came back to you: \(why)" }
        if f.inStory { return "an open story is about it" }
        if let why = f.replaced { return "its program was replaced: \(why)" }
        let subject = SignatureStore.subjectPath(e), name = (subject as NSString).lastPathComponent
        if !SignatureBuilder.isSealedSystem(subject) {
            guard !subject.isEmpty, let id = f.code.identity, !id.missing else { return "its program isn't there to check" }
            if let why = doubt(f.code, name) { return why }
        }
        // A planted program that starts the real tool: the tool's own signature would hide it.
        if e.kind == .exec, let starter = f.starter, !SignatureBuilder.isSealedSystem(e.exampleParent),
           let why = doubt(starter, (e.exampleParent as NSString).lastPathComponent) { return "what starts it: \(why)" }
        if let place = ProtectionPolicy.label(of: e.pattern) { return "it touches a sensitive place: \(place)" }
        if e.kind == .file, SignatureBuilder.isTooWide(filePattern: e.pattern) { return "it covers a whole area" }
        if e.kind == .net, (e.pattern.contains("internet:") || e.pattern.contains(".*.*:")) { return "it covers any address on the internet" }
        if e.pattern == "*" || Glob.literalCount(e.pattern) < 4 || e.process.contains("*") && Glob.literalCount(e.process) < 4 { return "it covers too much" }
        return SignatureBuilder.aiSafeRefusal(e, code: { _ in f.code }, now: f.now) ?? f.warnings.first
    }

    private static func doubt(_ code: CodeOrigin, _ name: String) -> String? {
        guard let id = code.identity, !id.missing else { return nil }
        if id.valid == false { return "\(name)'s signature is broken" }
        if id.quarantined { return "\(name) was downloaded and never cleared" }
        return id.untrustedCode && !code.homebrew && !code.builtHere ? "nothing says who made \(name)" : nil
    }
}
