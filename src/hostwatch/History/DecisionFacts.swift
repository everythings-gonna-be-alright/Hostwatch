import Foundation

/// What a decision was about, kept with it for its details (Protection ▸ Decision Log): the program, what it wanted,
/// why you were asked, and for a rule how it read before and after. Written when you decide, as the moment saw it.
enum DecisionFacts {
    typealias Fact = LoggedDecision.Fact

    // MARK: Answers

    static func connection(_ p: FirewallPrompt, answeredAt: Date = Date()) -> [Fact] {
        let e = p.event
        return program(e) + [
            Fact(label: "Destination", value: p.destination, data: true),
            Fact(label: "Address", value: "\(e.remoteHost ?? e.target):\(e.remotePort)", data: true),
            Fact(label: "Protocol", value: e.extra.uppercased()),
            Fact(label: "Why you were asked", value: p.reason),
            Fact(label: "AI said", value: aiSaid(p.aiVerdict, note: p.aiNote)),
            Fact(label: "Waited", value: waited(answeredAt.timeIntervalSince(p.since))),
        ].filter { !$0.value.isEmpty } + aiWhy(p.aiWhy) + pattern(e.signatureKey)
    }

    static func protection(_ ask: ProtectionAsk, place: String?, answeredAt: Date = Date()) -> [Fact] {
        let e = ask.event
        var facts = program(e)
        if ask.area == .files {
            facts.append(Fact(label: e.extra.contains("w") ? "Wanted to change" : "Wanted to read", value: e.target, data: true))
            if let place { facts.append(Fact(label: "Protected place", value: place)) }
        }
        facts.append(Fact(label: "Why you were asked", value: ask.reason))
        facts.append(Fact(label: "AI said", value: aiSaid(ask.aiVerdict, note: ask.aiNote)))
        facts += aiWhy(ask.aiWhy)
        let left = Int(ask.deadline.timeIntervalSince(answeredAt).rounded())
        facts.append(Fact(label: "Answered", value: left > 0 ? "with \(left) s left" : "as time ran out"))
        return facts.filter { !$0.value.isEmpty } + pattern(e.signatureKey)
    }

    static func claudeCode(_ p: GuardPrompt, subject: String) -> [Fact] {
        [Fact(label: "Tool", value: p.tool), Fact(label: "Command", value: subject, data: true),
         Fact(label: "Folder", value: (p.cwd as NSString).abbreviatingWithTildeInPath, data: true),
         Fact(label: "Why you were asked", value: p.reason)].filter { !$0.value.isEmpty }
    }

    // MARK: Patterns

    static func pattern(_ e: SignatureEntry?, key: String, before: SignatureStatus?, note: String?) -> [Fact] {
        var facts: [Fact] = []
        if let before { facts.append(Fact(label: "Before", value: DecisionDiff.action(before) == "Cleared" ? "Undecided" : DecisionDiff.action(before))) }
        if let e {
            facts.append(Fact(label: "Program", value: e.process, data: true))
            facts.append(Fact(label: "Pattern", value: e.pattern, data: true))
            facts.append(Fact(label: "Seen", value: "\(e.count) time\(e.count == 1 ? "" : "s"), first \(e.firstSeen.formatted(date: .abbreviated, time: .shortened)), last \(e.lastSeen.formatted(date: .abbreviated, time: .shortened))"))
        }
        if let note { facts.append(Fact(label: "Note", value: note)) }
        return facts + pattern(key)
    }

    // MARK: Rules

    static func change(before: String?, after: String?) -> [Fact] {
        [before.map { Fact(label: "Before", value: $0) }, after.map { Fact(label: "After", value: $0) }].compactMap { $0 }
    }

    static func line(_ r: AccessRule) -> String {
        "\(r.program.map { PlaceExceptions.name($0) } ?? "Any program") → \(r.target): \(r.action.rawValue)\(r.on ? "" : " (off)")"
    }

    static func line(_ d: Destination) -> String {
        "\(d.target): any other program \(d.others.rawValue)\(exceptions(d.exceptions))\(d.on ? "" : " (off)")"
    }

    static func line(_ p: CustomPlace) -> String {
        "\((p.path as NSString).abbreviatingWithTildeInPath)\(p.isFolder ? "/" : ""): any other program \(p.others.rawValue)"
            + exceptions(p.exceptions) + (p.on ? "" : " (off)")
    }

    static func line(_ g: ProtectedGroupSetting) -> String {
        g.on ? "On, any other program \(g.others.rawValue)\(exceptions(g.exceptions))" : "Off"
    }

    static func line(_ a: AppFileRules) -> String {
        let places = a.places.map { "\($0.place.hasPrefix("group:") ? String($0.place.dropFirst(6)) : ($0.place as NSString).abbreviatingWithTildeInPath) \($0.verdict.rawValue)\($0.on ? "" : " (off)")" }
        return "\(a.name): everywhere \(a.everywhere.rawValue)" + (places.isEmpty ? "" : ". " + places.joined(separator: ", "))
    }

    static func line(_ a: AppRules) -> String {
        let places = a.destinations.map { "\($0.target) \($0.others.rawValue)\($0.on ? "" : " (off)")" }
        return "\(a.name): everywhere \(a.everywhere.rawValue)" + (places.isEmpty ? "" : ". " + places.joined(separator: ", "))
    }

    // MARK: Parts

    private static func program(_ e: ActivityEvent) -> [Fact] {
        [Fact(label: "Program", value: e.proc, data: true),
         Fact(label: "Command line", value: e.args, data: true),
         Fact(label: "Process", value: e.pid > 0 ? "PID \(e.pid)" : ""),
         Fact(label: "Started by", value: e.parent, data: true)].filter { !$0.value.isEmpty }
    }

    private static func pattern(_ key: String) -> [Fact] {
        key.isEmpty ? [] : [Fact(label: "Pattern key", value: key, data: true)]
    }

    private static func aiSaid(_ verdict: LocalVerdict?, note: String?) -> String {
        guard let v = verdict else { return note ?? "" }
        return "\(String(describing: v.verdict).capitalized), \(v.confidence.rawValue) confidence. \(v.reason)"
    }

    /// The facts behind the AI's verdict, kept with your answer.
    private static func aiWhy(_ why: LiveAICheck.AIWhy?) -> [Fact] {
        guard let why else { return [] }
        return why.signs.map { Fact(label: "Warning sign", value: $0.prefix(1).uppercased() + $0.dropFirst()) }
            + [Fact(label: "Risk", value: why.risk), Fact(label: "Started", value: why.origin),
               Fact(label: "Launch trail", value: why.trail, data: true)].filter { !$0.value.isEmpty }
    }

    private static func exceptions(_ x: PlaceExceptions) -> String {
        var parts: [String] = []
        if !x.allowed.isEmpty { parts.append("allowed: \(x.allowed.map { PlaceExceptions.name($0) }.joined(separator: ", "))") }
        if !x.blocked.isEmpty { parts.append("blocked: \(x.blocked.map { PlaceExceptions.name($0) }.joined(separator: ", "))") }
        return parts.isEmpty ? "" : " · " + parts.joined(separator: " · ")
    }

    private static func waited(_ s: TimeInterval) -> String {
        let n = max(0, Int(s))
        return n < 60 ? "\(n) s" : "\(n / 60) min \(n % 60) s"
    }
}
