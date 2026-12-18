import Combine
import Foundation

// What Hostwatch doesn't watch, in Protection (ADR 0028): your lines (Programs not watched on the Overview, Not
// watched in Files' and Network's Global rules) and what the apps' cards compile to. One filter, here and in the
// collector (ExclusionRules, Agent.compileRules).

/// Where a line of yours is shown and edited.
enum NotWatchedScope: CaseIterable, Sendable {
    case programs, files, network

    static func of(_ line: String) -> NotWatchedScope? {
        let l = line.lowercased()
        if ExclusionRules.cardScopes.contains(where: l.hasPrefix) { return nil }
        if l.hasPrefix("file:") { return .files }
        if l.hasPrefix("net:") { return .network }
        return .programs                                   // a program by name or path, or proc: its launches
    }
}

enum NotWatched {
    /// The lines the apps' cards compile to: an app's file activity (outside the places always watched) and an app's
    /// connections. A card by name only has no connection line: a name is chosen by the program itself.
    static func cardLines(files: [AppFileRules], network: [AppRules], places: [CustomPlace], home: String) -> [String] {
        var lines: [String] = []
        for card in files where card.notWatched == true { lines.append("files-of:" + program(card.app)) }
        for card in network where card.notWatched == true && card.byPath { lines.append("net-of:" + program(card.app)) }
        guard lines.contains(where: { $0.hasPrefix("files-of:") }) else { return lines }
        return lines + keeps(places: places, home: home).map { "keep:" + $0 }
    }

    /// The places an app's file activity is always watched in, whatever its card says: every sensitive place a pattern
    /// is labelled for, the built-in protected places, and your own protected folders and files.
    static func keeps(places: [CustomPlace], home: String) -> [String] {
        func expand(_ p: String) -> String { p.hasPrefix("~") ? home + p.dropFirst() : p }
        var out = SignatureBuilder.sensitive.map { expand($0.prefix) }
        out += ProtectedGroup.all.flatMap { $0.prefixes(home: home) }
        out += places.filter(\.on).map(\.path)
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }

    /// A line as a person reads it: a short title, what it covers and an SF Symbol. The line itself stays the help text.
    struct Shown: Equatable {
        let title: String
        let detail: String
        let symbol: String
    }

    static func shown(_ line: String) -> Shown {
        let l = line.lowercased()
        if l.hasPrefix("file:") { return file(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)) }
        if l.hasPrefix("net:") { return host(String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces)) }
        if l.hasPrefix("proc:") {
            let p = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            return Shown(title: last(p), detail: "Only what it starts, " + (p.hasPrefix("/") ? p : "any program called \(p)"),
                         symbol: "arrow.triangle.branch")
        }
        if line.hasPrefix("/") { return Shown(title: last(line), detail: line, symbol: "terminal") }
        return Shown(title: line, detail: "Any program called \(line)", symbol: "terminal")
    }

    private static func file(_ p: String) -> Shown {
        let wild = p.filter { $0 == "*" || $0 == "?" }.count
        if p.hasSuffix("/*"), wild == 1 {
            let folder = String(p.dropLast(2))
            return Shown(title: last(folder), detail: "\(folder) and everything inside", symbol: "folder")
        }
        if p.hasPrefix("*/"), p.hasSuffix("/*"), wild == 2 {
            let folder = String(p.dropFirst(2).dropLast(2))
            return Shown(title: last(folder), detail: "Any \(folder) folder and everything inside", symbol: "folder")
        }
        if p.hasPrefix("*."), wild == 1 {
            return Shown(title: "Files ending \(p.dropFirst())", detail: "In any folder", symbol: "doc")
        }
        if wild == 0 { return Shown(title: last(p), detail: p, symbol: "doc") }
        return Shown(title: p, detail: "Files matching this pattern", symbol: "asterisk")
    }

    private static func host(_ t: String) -> Shown {
        var host = t, port = ""
        if t.hasPrefix("["), let end = t.firstIndex(of: "]") {
            host = String(t[t.index(after: t.startIndex)..<end])
            port = String(t[t.index(after: end)...]).trimmingCharacters(in: CharacterSet(charactersIn: ":"))
        } else if t.filter({ $0 == ":" }).count == 1, let colon = t.firstIndex(of: ":") {
            host = String(t[..<colon])
            port = String(t[t.index(after: colon)...])
        }
        let ports = port.isEmpty || port == "*" ? "any port" : "port \(port)"
        if ["127.0.0.1", "::1", "localhost"].contains(host) {
            return Shown(title: "This Mac (\(host))", detail: "Its own connections, \(ports)", symbol: "laptopcomputer")
        }
        if host.hasPrefix("*.") { return Shown(title: String(host.dropFirst(2)), detail: "And every address under it, \(ports)", symbol: "globe") }
        return Shown(title: host, detail: ports.prefix(1).uppercased() + ports.dropFirst(), symbol: "globe")
    }

    private static func last(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        return name.isEmpty ? path : name
    }

    /// The path an app's events carry: links resolved (`/opt/homebrew/bin/ncdu`), and a Homebrew formula's version
    /// folder left out, so `brew upgrade` doesn't make the line miss.
    static func program(_ app: String) -> String {
        var path = URL(fileURLWithPath: app).resolvingSymlinksInPath().path
        for cellar in ["/opt/homebrew/Cellar/", "/usr/local/Cellar/"] where path.hasPrefix(cellar) {
            let formula = path.dropFirst(cellar.count).split(separator: "/").first.map(String.init) ?? ""
            if !formula.isEmpty { path = cellar + formula }
        }
        return path
    }
}

/// Your lines, saved as the exclusions always were (`exclusions` in the preferences), and the cards' lines: the filter
/// the event list, patterns, stories and the collector apply.
@MainActor
final class NotWatchedList: ObservableObject {
    static let key = "exclusions"

    @Published var text: String {
        didSet { defaults.set(text, forKey: Self.key); rebuild() }
    }
    /// Set by the app from the cards.
    @Published var cardLines: [String] = [] {
        didSet { if cardLines != oldValue { rebuild() } }
    }
    private(set) var rules: ExclusionRules
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .sealed) {
        self.defaults = defaults
        let saved = defaults.string(forKey: Self.key)
        let text = ExclusionRules.upgradingDefaults(saved ?? defaultExclusions)
        if let saved, saved != text { defaults.set(text, forKey: Self.key) }
        self.text = text
        rules = ExclusionRules(text: text)
    }

    /// Every line the filter applies, yours and the cards'.
    var allLines: [String] { rules.lines }

    func lines(_ scope: NotWatchedScope) -> [String] {
        ExclusionRules(text: text).lines.filter { NotWatchedScope.of($0) == scope }
    }

    /// Not watched stops recording and judging: a line waits for Touch ID when you turned it on (ADR 0047).
    func add(_ line: String, confirmed: Bool = false) {
        let l = line.trimmingCharacters(in: .whitespaces)
        guard !l.isEmpty, !ExclusionRules(text: text).lines.contains(l) else { return }
        if PresenceGate.live.waits("stop watching \(l)", confirmed: confirmed,
                                   then: { [weak self] in self?.add(l, confirmed: true) }) { return }
        text += (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + l + "\n"
    }

    func remove(_ line: String) {
        text = text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { $0.trimmingCharacters(in: .whitespaces) != line }
            .joined(separator: "\n")
    }

    /// The built-in lines of a scope back, keeping yours.
    func restoreDefaults(_ scope: NotWatchedScope) {
        for line in Self.defaults(scope) { add(line, confirmed: true) }   // Hostwatch's own lines
    }

    /// The lines Hostwatch comes with, shown folded so yours stand out.
    nonisolated static func defaults(_ scope: NotWatchedScope) -> [String] {
        ExclusionRules(text: defaultExclusions).lines.filter { NotWatchedScope.of($0) == scope }
    }

    private func rebuild() {
        rules = ExclusionRules(text: text + "\n" + cardLines.joined(separator: "\n"))
    }
}
