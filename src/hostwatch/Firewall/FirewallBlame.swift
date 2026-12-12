import Foundation

/// Who stopped a connection the firewall blocked without asking, in words: a pattern's status names who set it, the
/// rest say the firewall's reason. The map, the Decision Log, the assistant and MCP all read this one sentence.
enum FirewallBlame {
    /// The sentence and who to log it as (nil: you or your rule decided it).
    static func words(_ decision: FirewallDecision, entry: SignatureEntry?, status: SignatureStatus) -> (why: String, by: LoggedDecision.By?) {
        if status == .suspicious || status == .dangerous, decision.reason.hasPrefix("its pattern is marked"), let entry {
            let who = SignatureStore.decidedBy(entry, status: status)
            let why = "\(who) marked its pattern \(entry.pattern) \(status.title)" + (entry.note.map { ": \($0)" } ?? "")
            return (why, by(source: entry.source))
        }
        let reason = decision.reason.prefix(1).uppercased() + decision.reason.dropFirst()
        return (reason, decision.byYou ? nil : .automatic)
    }

    static func by(source: String?) -> LoggedDecision.By? {
        switch source {
        case "claude", "on-device": .ai
        case "auto": .automatic
        default: nil                                       // you, your rule, your baseline
        }
    }
}

/// Logs each blocked connection once a day: a busy program blocked every second would bury the log.
struct BlockLogMemo {
    private var logged: [String: Date] = [:]
    static let cap = 5_000

    mutating func first(_ id: String, now: Date = Date()) -> Bool {
        if let last = logged[id], Calendar.current.isDate(last, inSameDayAs: now) { return false }
        if logged.count >= Self.cap { logged = logged.filter { Calendar.current.isDate($0.value, inSameDayAs: now) } }
        logged[id] = now
        return true
    }
}
