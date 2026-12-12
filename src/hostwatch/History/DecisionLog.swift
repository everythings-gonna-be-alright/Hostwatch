import Foundation

/// One decision you made, with its time: an answer to a question, a pattern you marked, a rule or a mode you changed.
struct LoggedDecision: Codable, Identifiable, Equatable, Sendable {
    enum Area: String, Codable, CaseIterable, Sendable {
        case connection, launch, file, claudeCode, pattern, rule, mode, agent, process

        var title: String {
            switch self {
            case .connection: "Connection"
            case .launch: "Launch"
            case .file: "File"
            case .claudeCode: "Claude Code"
            case .pattern: "Pattern"
            case .rule: "Rule"
            case .mode: "Mode"
            case .agent: "Agent"
            case .process: "Process"
            }
        }
    }

    var id = UUID()
    var date: Date
    var area: Area
    /// What you chose: "Always Allow", "Block Once", "Safe", "Added", "Ask".
    var action: String
    /// What it was about: "curl → example.com:443", "SSH keys", "Launches".
    var subject: String
    /// Where you decided it: "firewall question", "Patterns", "Protected Files and Folders".
    var place: String = ""
    /// Let through (true) or stopped (false), for the colour. Nil when neither (a rule changed, a mode).
    var allow: Bool? = nil
    /// Its details, as the moment saw them (DecisionFacts). Optional: lines written before details have none.
    var facts: [Fact]? = nil
    /// The pattern it decided or answered about, to open it in Patterns.
    var patternKey: String? = nil
    /// Decided without you: the AI let it through this time, or the question ran out of time. Nil: you decided.
    var by: By? = nil

    enum By: String, Codable, Sendable {
        case ai, noAnswer, away
        /// The firewall applied its own reason (a threat list, a high-risk connection), no one's decision.
        case automatic

        var title: String {
            switch self {
            case .ai: "By AI"
            case .automatic: "Automatic"
            case .noAnswer: "No answer in time"
            case .away: "Hostwatch wasn't there"
            }
        }
    }

    struct Fact: Codable, Equatable, Sendable {
        var label: String
        var value: String
        /// A path, a command line, an address: shown in monospace (DESIGN.md: monospaced only for data).
        var data = false
    }
}

/// Every decision you made, newest first, kept as an append-only sealed file (one line each, like the history):
/// nothing is rewritten, a crash loses at most the line being written.
@MainActor
final class DecisionLog: ObservableObject {
    @Published private(set) var decisions: [LoggedDecision] = []
    let fileURL: URL
    /// In memory: the newest this many (the file keeps them all).
    static let shown = 20_000

    /// An answer's own effects (the pattern it marks, the rule it adds) are part of that answer: logged once, as the
    /// answer. They happen in the same turn of the main thread, so the log is quiet until the next one.
    private var quietTurn = false
    /// Off until the app has set itself up: loading and moving old settings are not your decisions.
    var recording = false

    init(fileURL: URL) {
        self.fileURL = fileURL
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let loaded = Vault.shared.lines(of: fileURL).compactMap { try? decoder.decode(LoggedDecision.self, from: $0) }
        decisions = Array(loaded.reversed().prefix(Self.shown))
    }

    /// An answer to a question: always recorded, and what it sets off in this turn isn't recorded again.
    func answered(_ d: LoggedDecision) {
        add(d)
        guard !quietTurn else { return }
        quietTurn = true
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.quietTurn = false } }
    }

    /// A change you made outside a question (a pattern, a rule, a mode).
    func changed(_ d: LoggedDecision) {
        guard !quietTurn else { return }
        add(d)
    }

    /// What happened without you (the AI let it through, a question ran out): recorded as it is, marked by `by`.
    func withoutYou(_ d: LoggedDecision) { add(d) }

    private func add(_ d: LoggedDecision) {
        guard recording else { return }
        decisions.insert(d, at: 0)
        if decisions.count > Self.shown { decisions.removeLast(decisions.count - Self.shown) }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let line = try? encoder.encode(d) { Vault.shared.appendLine(line, to: fileURL) }
    }
}

// MARK: What changed

enum DecisionDiff {
    /// Items added, removed or changed between two versions of a list of rules, by id: "added", "removed", "changed".
    static func changes<T: Equatable, ID: Hashable>(_ old: [T], _ new: [T], id: (T) -> ID) -> [(T, String)] {
        let before = Dictionary(old.map { (id($0), $0) }, uniquingKeysWith: { a, _ in a })
        let after = Dictionary(new.map { (id($0), $0) }, uniquingKeysWith: { a, _ in a })
        var out: [(T, String)] = []
        for item in new {
            if let was = before[id(item)] { if was != item { out.append((item, "Changed")) } } else { out.append((item, "Added")) }
        }
        for item in old where after[id(item)] == nil { out.append((item, "Removed")) }
        return out
    }

    /// The same for settings kept by key (the protected-file cards).
    static func changes<V: Equatable>(_ old: [String: V], _ new: [String: V]) -> [(String, String)] {
        var out: [(String, String)] = []
        for key in Set(old.keys).union(new.keys).sorted() {
            switch (old[key], new[key]) {
            case (nil, _?): out.append((key, "Added"))
            case (_?, nil): out.append((key, "Removed"))
            case let (a?, b?) where a != b: out.append((key, "Changed"))
            default: break
            }
        }
        return out
    }

    /// A pattern's status as the log says it.
    static func action(_ status: SignatureStatus) -> String {
        switch status {
        case .safe: "Safe"
        case .suspicious: "Suspicious"
        case .dangerous: "Dangerous"
        case .unclassified: "Cleared"
        }
    }

    static func allows(_ status: SignatureStatus) -> Bool? {
        switch status {
        case .safe: true
        case .suspicious, .dangerous: false
        case .unclassified: nil
        }
    }
}
