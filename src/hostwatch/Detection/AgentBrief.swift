import Foundation

// A session in one sentence: what it is doing, for how long, and whether something needs a look. The header, the menu
// bar and the notice when an agent finishes all say it with these words. Pure.

enum AgentBrief {
    enum Doing: Equatable, Sendable {
        /// `since`: your last prompt, when its transcript tells.
        case working(since: Date?)
        /// Its transcript says the turn is over. `worked`: how long that turn took.
        case waiting(since: Date, worked: TimeInterval?)
        /// Nothing happened for a while, and no transcript to say why.
        case idle(since: Date)
        case paused(since: Date)
        case ended(at: Date, after: TimeInterval)
        /// Time Travel: what the window holds of it.
        case recorded(from: Date, to: Date)
    }

    /// "Working for 12 min. 2 things need a look."
    static func sentence(_ doing: Doing, look: Int, now: Date) -> String { "\(state(doing, now: now)). \(self.look(look))." }

    static func state(_ doing: Doing, now: Date) -> String {
        func ago(_ d: Date) -> String { span(now.timeIntervalSince(d)) }
        func clock(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
        switch doing {
        case .working(let since): return since.map { "Working for \(ago($0))" } ?? "Working"
        case .waiting(let since, let worked):
            return worked.map { "Done in \(span($0)), waiting for you for \(ago(since))" } ?? "Waiting for you for \(ago(since))"
        case .idle(let since): return "Idle for \(ago(since))"
        case .paused(let since): return "Paused for \(ago(since))"
        case .ended(let at, let after): return "Ended at \(clock(at)), after \(span(after))"
        case .recorded(let from, let to): return "Recorded from \(clock(from)) to \(clock(to))"
        }
    }

    static func look(_ n: Int) -> String {
        n == 0 ? "Nothing unusual" : n == 1 ? "1 thing needs a look" : "\(n.formatted()) things need a look"
    }

    /// "40 s", "12 min", "1 h 5 min".
    static func span(_ s: TimeInterval) -> String {
        let m = Int(max(0, s) / 60)
        return m < 1 ? "\(Int(max(0, s))) s" : m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min"
    }

    static func isWorking(_ d: Doing) -> Bool { if case .working = d { true } else { false } }

    /// A session in the menu bar: its topic, cut to a menu's width, and under it the state, the place and the count.
    static func menu(_ s: AgentSession, _ doing: Doing, now: Date) -> (title: String, subtitle: String) {
        let topic = s.topic, parts = [state(doing, now: now), s.place == topic ? "" : s.place, s.warnings > 0 ? look(s.warnings) : ""]
        return (topic.count > 48 ? topic.prefix(47).trimmingCharacters(in: .whitespaces) + "…" : topic,
                parts.filter { !$0.isEmpty }.joined(separator: " · "))
    }

    /// What a session is doing. The transcript wins over its last command: it may think for a minute without one.
    static func doing(_ s: AgentSession, turn: Turn? = nil, pausedSince: Date? = nil, traveling: Bool = false, now: Date) -> Doing {
        if traveling { return .recorded(from: s.started, to: s.ended ?? s.lastSeen) }
        if let end = s.ended { return .ended(at: end, after: end.timeIntervalSince(s.started)) }
        if let pausedSince { return .paused(since: pausedSince) }
        if let turn {
            return turn.end.map { .waiting(since: $0, worked: turn.stopped ? nil : turn.start.map($0.timeIntervalSince)) } ?? .working(since: turn.start)
        }
        if case .idle(let since) = s.activity(now: now) { return .idle(since: since) }
        return .working(since: nil)
    }

    /// The conversation's last turn: when you asked, and when it ended, nil while it runs.
    struct Turn: Equatable, Sendable {
        var start: Date?
        var end: Date?
        /// You stopped it (Esc): it waits, but nothing was finished.
        var stopped = false
    }

    /// Working or waiting, for the dots and the counts.
    static func activity(_ turn: Turn?) -> AgentSession.Activity? { turn.map { $0.end.map { .idle(since: $0) } ?? .working } }

    static func turn(_ entries: [TranscriptEntry]) -> Turn? {
        guard let live = AgentTrace.live(entries: entries) else { return nil }
        let asked = entries.last { $0.kind == .prompt && !$0.sidechain }.map { Date(timeIntervalSince1970: $0.ts) }
        if case .waiting(let since) = live {
            return Turn(start: asked, end: Date(timeIntervalSince1970: since), stopped: entries.last { !$0.sidechain }?.interrupted == true)
        }
        return Turn(start: asked)
    }
}
