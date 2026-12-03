import Foundation

/// The holds while no Hostwatch app is there to ask: what they get, and a small ring of what happened, sent to the app
/// when it comes back. Pure. source: docs/adr/0029-holds-without-the-app.md
struct HoldAway: Sendable {
    static let capacity = 200

    struct Item: Equatable, Sendable {
        var date: Date
        var what: HoldRequest.What
        var path: String
        var file: String
        var args: String
        var allow: Bool
        var reason: String
    }

    let since: Date
    /// The app's process is gone and it didn't say it was quitting: ended from outside, or crashed.
    let appEnded: Bool
    private(set) var items: [Item] = []
    private(set) var passed = 0
    private(set) var blocked = 0

    init(since: Date, appEnded: Bool) {
        self.since = since
        self.appEnded = appEnded
    }

    /// Strict blocks what nobody allowed, Ask lets it go on: the app would have asked, and nobody is there to.
    static func verdict(_ r: HoldRequest, config: HoldConfig) -> (allow: Bool, reason: String) {
        let strict = r.what == .exec ? config.strictLaunches : config.strictFiles
        return strict ? (false, "Hostwatch wasn't there, and Strict blocks what you haven't allowed")
            : (true, "Hostwatch wasn't there to ask you")
    }

    mutating func note(_ r: HoldRequest, allow: Bool, reason: String, at date: Date) {
        if allow { passed += 1 } else { blocked += 1 }
        items.append(Item(date: date, what: r.what, path: r.path, file: r.file, args: r.args, allow: allow, reason: reason))
        if items.count > Self.capacity { items.removeFirst(items.count - Self.capacity) }
    }

    /// {"kind": "guard_away", ...}: the counts cover everything, the items only the newest `capacity`.
    func line(until: Date) -> AgentEvent {
        let list: [JValue] = items.map { i in
            .object([("date", .double(i.date.timeIntervalSince1970)), ("what", .str(i.what.rawValue)), ("path", .str(i.path)),
                     ("file", .str(i.file)), ("args", .str(i.args)), ("allow", .bool(i.allow)), ("reason", .str(i.reason))])
        }
        return AgentEvent([("kind", .str("guard_away")), ("since", .double(since.timeIntervalSince1970)),
                           ("until", .double(until.timeIntervalSince1970)), ("ended", .bool(appEnded)),
                           ("passed", .int(passed)), ("blocked", .int(blocked)), ("items", .array(list))])
    }
}
