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

    init(defaults: UserDefaults = .standard) {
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

    func add(_ line: String) {
        let l = line.trimmingCharacters(in: .whitespaces)
        guard !l.isEmpty, !ExclusionRules(text: text).lines.contains(l) else { return }
        text += (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + l + "\n"
    }

    func remove(_ line: String) {
        text = text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { $0.trimmingCharacters(in: .whitespaces) != line }
            .joined(separator: "\n")
    }

    /// The built-in lines of a scope back, keeping yours.
    func restoreDefaults(_ scope: NotWatchedScope) {
        for line in ExclusionRules(text: defaultExclusions).lines where NotWatchedScope.of(line) == scope { add(line) }
    }

    private func rebuild() {
        rules = ExclusionRules(text: text + "\n" + cardLines.joined(separator: "\n"))
    }
}
