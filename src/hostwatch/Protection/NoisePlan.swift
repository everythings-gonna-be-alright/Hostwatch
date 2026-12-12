import Foundation

/// "Claude wrote my tests and now I get a question for every file": which program keeps asking in which of your
/// folders, from protection's findings and your latest answers in the decision log, never from a model's words. Each
/// file item is an Always Allow in Folder, each launch item an Always Allow of that exact command, approved with Touch
/// ID. source: docs/adr/0040-quiet-the-noise.md
struct NoisePlan: Equatable, Sendable {
    struct Item: Equatable, Identifiable, Sendable {
        var program: String                         // a path
        var name: String
        var folder: String
        /// Times it was asked about there, in the window.
        var questions: Int
        /// Your answers in the window that let it through there: the clearest sign this is the noise.
        var answers = 0
        /// The newest of them: what kept asking, exactly, and what you said.
        var last: Answer?
        var id: String { program + "\u{1}" + folder }
    }
    /// One protection question about a file, as the decision log kept it.
    struct Answer: Equatable, Sendable {
        var program: String
        var file: String
        var action: String
        var date: Date
        /// Blocked by you (not by a question running out): that folder stays asked about.
        var blocked: Bool
        var place: String?
    }
    struct Left: Equatable, Identifiable, Sendable {
        var name: String
        var what: String
        var why: String
        var id: String { name + "\u{1}" + what }
    }

    /// A command that kept asking to run: Always Allow marks its exact pattern Safe, as yours.
    struct Launch: Equatable, Identifiable, Sendable {
        var key: String                             // the pattern's key
        var program: String                         // a path
        var name: String
        var command: String                         // the pattern: the exact command, never the program alone
        var questions: Int
        var answers = 0
        var last: Answer?
        var id: String { key }
    }

    var items: [Item] = []
    var launches: [Launch] = []
    var left: [Left] = []
    static let most = 8
    var isEmpty: Bool { items.isEmpty && launches.isEmpty }

    /// Folders of your own protected places only: a built-in sensitive place (SSH keys, keychains) asking often is a
    /// reason to look, not to quiet. A program run from a download or temp folder, and a folder that would be a whole
    /// area, are left to you too.
    static func make(_ findings: [ProtectionFinding], decisions: [LoggedDecision] = [], since: Date, program filter: String?,
                     places: [CustomPlace], home: String = NSHomeDirectory(), pattern: (String) -> SignatureEntry? = { _ in nil },
                     name: (String) -> String = { ($0 as NSString).lastPathComponent }) -> NoisePlan {
        let wanted = filter?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        func matches(_ shown: String, _ program: String) -> Bool {
            wanted.isEmpty || shown.lowercased().contains(wanted) || (program as NSString).lastPathComponent.lowercased().contains(wanted)
        }
        let asked = findings.filter { f in
            f.area == .files && f.verdict == .ask && f.lastSeen >= since && f.byYou != true && matches(f.name, f.program)
        }
        let told = answers(decisions, since: since).filter { matches(name($0.program), $0.program) }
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
        // Your answers: the exact files it asked about. They widen the folder to hold them all, and count as questions
        // only when the findings have none (a finding is gone after a week, an answer stays).
        let found = Set(byProgram.keys)
        for a in told where !a.blocked {
            let shown = name(a.program), what = AccessRules.display(a.file, home: home)
            guard places.contains(where: { $0.on && $0.covers(a.file) }) else {
                plan.left.append(.init(name: shown, what: what, why: "\(a.place ?? "a protected place") is sensitive: decide each yourself"))
                continue
            }
            let program = a.program.hasPrefix(home + "/") ? "~" + a.program.dropFirst(home.count) : SignatureBuilder.normalize(a.program)
            guard !SignatureBuilder.isDropZone(program) else {
                plan.left.append(.init(name: shown, what: what, why: "it runs from a download or temp folder"))
                continue
            }
            byProgram[a.program, default: []].append(((a.file as NSString).deletingLastPathComponent, found.contains(a.program) ? 0 : 1))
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
        // What you answered there, and a Block of yours since your last Allow: that folder stays yours to decide.
        plan.items = plan.items.compactMap { item in
            var item = item
            let there = told.filter { $0.program == item.program && AccessRules.covers(item.folder, $0.file) }
            if let newest = there.max(by: { $0.date < $1.date }), newest.blocked {
                plan.left.append(.init(name: item.name, what: AccessRules.display(newest.file, home: home),
                                       why: "you blocked it \(newest.date.formatted(date: .omitted, time: .shortened)): decide it yourself"))
                return nil
            }
            let allowed = there.filter { !$0.blocked }
            item.answers = allowed.count
            item.last = allowed.max { $0.date < $1.date }
            return item
        }
        plan.items.sort { ($0.answers, $0.questions, $1.id) > ($1.answers, $1.questions, $0.id) }
        launches(findings, decisions, since: since, matches: matches, pattern: pattern, home: home, name: name, into: &plan)
        plan.items = Array(plan.items.prefix(most))
        plan.left = Array(Dictionary(plan.left.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }).values.sorted { $0.id < $1.id }.prefix(most))
        return plan
    }

    /// Launch questions: each exact command that kept asking, from the findings and your answers. Left to you: a
    /// high-risk one (run from a download, an app starting a shell), one that came back to you, one run from a download
    /// or temp folder, one that covers too much, and one whose newest answer was your Block.
    private static func launches(_ findings: [ProtectionFinding], _ log: [LoggedDecision], since: Date, matches: (String, String) -> Bool,
                                 pattern: (String) -> SignatureEntry?, home: String, name: (String) -> String, into plan: inout NoisePlan) {
        var byKey: [String: Launch] = [:]
        for f in findings where f.area == .launches && f.verdict == .ask && f.lastSeen >= since && f.byYou != true && matches(f.name, f.program) {
            byKey[f.patternKey] = Launch(key: f.patternKey, program: f.program, name: name(f.program), command: f.pattern, questions: f.count)
        }
        var told: [String: [(answer: Answer, allowed: Bool)]] = [:]
        for d in log where d.area == .launch && d.place == "Protection question" && d.date >= since {
            guard let key = d.patternKey, !key.isEmpty, let program = d.facts?.first(where: { $0.label == "Program" })?.value,
                  matches(name(program), program) else { continue }
            told[key, default: []].append((Answer(program: program, file: d.subject, action: d.action, date: d.date,
                                                  blocked: d.allow == false && d.by == nil, place: nil), d.allow == true))
            if byKey[key] == nil {
                let text = key.split(separator: "|", maxSplits: 2).dropFirst(2).first.map(String.init) ?? d.subject
                byKey[key] = Launch(key: key, program: program, name: name(program), command: text, questions: 0)
            }
        }
        for var l in byKey.values {
            let said = (told[l.key] ?? []).sorted { $0.answer.date > $1.answer.date }
            let entry = pattern(l.key)
            func leave(_ why: String) { plan.left.append(.init(name: l.name, what: l.command, why: why)) }
            if entry?.status == .safe { continue }                              // already let through: nothing to quiet
            if let newest = said.first, newest.answer.blocked {
                leave("you blocked it \(newest.answer.date.formatted(date: .omitted, time: .shortened)): decide it yourself")
            } else if entry?.risk == .high { leave("it is high-risk\(entry?.note.map { ": " + $0.replacingOccurrences(of: "⚠︎ ", with: "") } ?? "")") }
            else if let why = entry?.reopened { leave("it came back to you: \(why)") }
            else if SignatureBuilder.isDropZone(l.program.hasPrefix(home + "/") ? "~" + l.program.dropFirst(home.count)
                                                                                    : SignatureBuilder.normalize(l.program)) { leave("it runs from a download or temp folder") }
            else if l.command == "*" || Glob.literalCount(l.command) < 4 { leave("that would cover too much") }
            else {
                l.answers = said.filter(\.allowed).count
                l.last = said.first?.answer
                if l.questions == 0 { l.questions = said.count }
                plan.launches.append(l)
            }
        }
        plan.launches.sort { ($0.answers, $0.questions, $1.key) > ($1.answers, $1.questions, $0.key) }
        plan.launches = Array(plan.launches.prefix(most))
        plan.left = Array(Dictionary(plan.left.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }).values.sorted { $0.id < $1.id }.prefix(most))
    }

    /// Protection's file questions in the decision log since then, newest first: yours, the AI's and the unanswered.
    static func answers(_ log: [LoggedDecision], since: Date) -> [Answer] {
        log.compactMap { d in
            guard d.area == .file, d.place == "Protection question", d.date >= since, let facts = d.facts,
                  let program = facts.first(where: { $0.label == "Program" })?.value,
                  let file = facts.first(where: { $0.label.hasPrefix("Wanted to") })?.value, file.hasPrefix("/") else { return nil }
            return Answer(program: program, file: file, action: d.action, date: d.date, blocked: d.allow == false && d.by == nil,
                          place: facts.first { $0.label == "Protected place" }?.value)
        }
        .sorted { $0.date > $1.date }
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
