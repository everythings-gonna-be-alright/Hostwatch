import Foundation

extension AppDelegate {
    /// A connection the firewall stopped without asking: why and who decided, for the map, and once a day in the
    /// Decision Log, so "who blocked gmail.com, and when" has an answer.
    func firewallBlocked(_ e: ActivityEvent, _ decision: FirewallDecision, now: Date = Date()) -> MapBlock {
        let key = e.signatureKey.isEmpty ? nil : e.signatureKey
        let status = signatures.status(for: e)
        let blame = FirewallBlame.words(decision, entry: key.flatMap(signatures.entry), status: status)
        let destination = e.host.isEmpty ? (e.remoteHost ?? e.target) : e.host
        let subject = "\(e.name.isEmpty ? (e.proc as NSString).lastPathComponent : e.name) → \(destination):\(e.remotePort)"
        if firewall.blockMemo.first(subject, now: now) {
            decisions.withoutYou(LoggedDecision(date: now, area: .connection, action: "Blocked", subject: subject, place: "Firewall",
                                                   allow: false, facts: [LoggedDecision.Fact(label: "Why", value: blame.why)],
                                                   patternKey: key, by: blame.by))
        }
        return MapBlock(why: blame.why, at: now, patternKey: key)
    }
}
