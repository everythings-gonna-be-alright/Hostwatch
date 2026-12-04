import Foundation

/// What the collector decided while the app was away (`HoldAway`), as the app shows it: a notification when the app
/// was ended without you quitting it, and each decision in the Decision Log. Pure. source:
/// docs/adr/0029-holds-without-the-app.md
struct AwayReport: Equatable {
    struct Item: Equatable {
        var date: Date
        var launch: Bool
        var path: String
        var file: String
        var args: String
        var allow: Bool
        var reason: String
    }

    var since: Date
    var until: Date
    var appEnded: Bool
    var passed: Int
    var blocked: Int
    var items: [Item]

    init(since: Date, until: Date, appEnded: Bool, passed: Int, blocked: Int, items: [Item]) {
        (self.since, self.until, self.appEnded, self.passed, self.blocked, self.items) = (since, until, appEnded, passed, blocked, items)
    }

    /// The collector's guard_away line.
    init?(_ obj: [String: Any]) {
        func date(_ v: Any?) -> Date? { (v as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) } }
        guard let since = date(obj["since"]), let until = date(obj["until"]) else { return nil }
        let items: [Item] = (obj["items"] as? [[String: Any]] ?? []).compactMap { i in
            guard let d = date(i["date"]), let path = i["path"] as? String, !path.isEmpty else { return nil }
            return Item(date: d, launch: i["what"] as? String != "open", path: path, file: i["file"] as? String ?? "",
                        args: i["args"] as? String ?? "", allow: i["allow"] as? Bool ?? true, reason: i["reason"] as? String ?? "")
        }
        self.init(since: since, until: until, appEnded: obj["ended"] as? Bool ?? false,
                  passed: (obj["passed"] as? NSNumber)?.intValue ?? 0, blocked: (obj["blocked"] as? NSNumber)?.intValue ?? 0,
                  items: items)
    }

    /// Worth telling you about: the app was ended from outside, or something was decided without it.
    var matters: Bool { appEnded || passed + blocked > 0 }

    var notification: (title: String, body: String) {
        let from = since.formatted(date: .omitted, time: .shortened), to = until.formatted(date: .omitted, time: .shortened)
        var body = appEnded ? "It stopped at \(from) without being quit and was back at \(to)."
            : "It lost its connection to the collector from \(from) to \(to)."
        if passed + blocked == 0 {
            body += " Nothing was held meanwhile."
        } else {
            body += " Meanwhile \(Self.count(passed, "launch or file access", "launches or file accesses")) went on without a "
                + "question and \(Self.count(blocked, "was", "were")) blocked. See the Decision Log."
        }
        return (appEnded ? "Hostwatch was ended without you quitting it" : "Hostwatch wasn't there to ask you", body)
    }

    private static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    /// One line for the time away, then each decision the collector made meanwhile.
    var decisions: [LoggedDecision] {
        let span = "\(since.formatted(date: .omitted, time: .standard)) to \(until.formatted(date: .omitted, time: .standard))"
        let summary = LoggedDecision(
            date: until, area: .mode, action: appEnded ? "Hostwatch Ended" : "Hostwatch Away", subject: "Protection without the app, \(span)",
            place: "Collector",
            facts: [LoggedDecision.Fact(label: "Went on", value: "\(passed)"), LoggedDecision.Fact(label: "Blocked", value: "\(blocked)")],
            by: .away)
        let each = items.map { i in
            let name = (i.path as NSString).lastPathComponent
            let subject = i.launch ? (i.args.isEmpty ? i.path : i.args)
                : "\(name) → \((i.file as NSString).abbreviatingWithTildeInPath)"
            return LoggedDecision(date: i.date, area: i.launch ? .launch : .file, action: i.allow ? "Went On Unasked" : "Blocked",
                                  subject: subject, place: "Collector", allow: i.allow,
                                  facts: [LoggedDecision.Fact(label: "Program", value: i.path, data: true),
                                          LoggedDecision.Fact(label: "Why", value: i.reason)],
                                  by: .away)
        }
        return [summary] + each
    }
}
