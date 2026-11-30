import AppKit
import Combine

/// The decision log: every answer you gave, every pattern you marked, every rule and mode you changed, with its time.
/// Answers come from the monitors' callbacks. Rules and modes are watched from outside: some change through a SwiftUI
/// binding straight into the list, so a before-and-after comparison is the one place that sees them all.
extension AppDelegate {
    func setUpDecisionLog() {
        let log = decisions
        firewall.onAnswered = { [weak log] p, allow, once in
            log?.answered(LoggedDecision(date: Date(), area: .connection, action: Self.answer(allow: allow, once: once),
                                   subject: "\(p.who) → \(p.destination):\(p.event.remotePort)",
                                   place: "Firewall question", allow: allow))
        }
        protection.onAnswered = { [weak log] ask, choice in
            let e = ask.event
            let subject = ask.area == .launches ? (e.args.isEmpty ? e.target : e.args)
                : "\(e.name) → \((e.target as NSString).abbreviatingWithTildeInPath)"
            let allow = choice == .allowOnce || choice == .alwaysAllow
            log?.answered(LoggedDecision(date: Date(), area: ask.area == .launches ? .launch : .file,
                                   action: Self.answer(allow: allow, once: choice == .allowOnce || choice == .blockOnce),
                                   subject: subject, place: "Protection question", allow: allow))
        }
        claudeGuard.onAnswered = { [weak log] p, allow in
            let subject = String(Secrets.mask(p.subject, marker: Secrets.historyMarker).prefix(300))
            log?.answered(LoggedDecision(date: Date(), area: .claudeCode, action: allow ? "Allowed" : "Declined",
                                   subject: "\(p.tool): \(subject)", place: "Claude Code guard", allow: allow))
        }
        signatures.onYouSet = { [weak log, weak signatures] status, keys, note in
            for key in keys {
                let subject = signatures?.entry(key).map { "\($0.process) → \($0.pattern)" } ?? key
                log?.changed(LoggedDecision(date: Date(), area: .pattern, action: DecisionDiff.action(status), subject: subject,
                                      place: note.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "Patterns",
                                      allow: DecisionDiff.allows(status)))
            }
        }
        watchRules(log)
        watchModes(log)
        // Loading and moving old settings at launch are not your decisions: the log starts once that's done.
        DispatchQueue.main.async { log.recording = true }
    }

    static func answer(allow: Bool, once: Bool) -> String {
        once ? (allow ? "Allow Once" : "Block Once") : (allow ? "Always Allow" : "Always Block")
    }

    private func watchRules(_ log: DecisionLog) {
        func rule(_ subject: String, _ action: String, _ place: String) {
            log.changed(LoggedDecision(date: Date(), area: .rule, action: action, subject: subject, place: place))
        }
        pairs(protection.$accessRules) { old, new in
            for (r, change) in DecisionDiff.changes(old, new, id: \.id) {
                rule("\(r.program.map { PlaceExceptions.name($0) } ?? "Any program") → \(r.target): \(r.action.rawValue)\(r.on ? "" : ", off")",
                     change, "Rules")
            }
        }
        pairs(protection.$destinations) { old, new in
            for (d, change) in DecisionDiff.changes(old, new, id: \.id) { rule("Destination \(d.target)", change, "Network rules") }
        }
        pairs(protection.$customPlaces) { old, new in
            for (p, change) in DecisionDiff.changes(old, new, id: \.id) {
                rule("Protected place \((p.path as NSString).abbreviatingWithTildeInPath)", change, "Protected Files and Folders")
            }
        }
        pairs(protection.$appFiles) { old, new in
            for (a, change) in DecisionDiff.changes(old, new, id: \.id) { rule("File rules for \(a.name)", change, "App rules") }
        }
        pairs(protection.$groups) { old, new in
            for (id, change) in DecisionDiff.changes(old, new) {
                let title = ProtectedGroup.all.first { $0.id == id }?.title ?? id
                let on = new[id]?.on
                rule("Protected files: \(title)", change == "Changed" && on != old[id]?.on ? (on == true ? "On" : "Off") : change,
                     "Protected Files and Folders")
            }
        }
        pairs(firewall.$apps) { old, new in
            for (a, change) in DecisionDiff.changes(old, new, id: \.id) { rule("Network rules for \(a.name)", change, "App rules") }
        }
        pairs(firewall.$everywhereBlocked) { _, on in
            rule("Any other program: Block", on ? "On" : "Off", "Global rules")
        }
    }

    private func watchModes(_ log: DecisionLog) {
        func mode(_ subject: String, _ action: String) {
            log.changed(LoggedDecision(date: Date(), area: .mode, action: action, subject: subject, place: "Protection"))
        }
        pairs(protection.$launchMode) { _, m in mode("Launches", m.short) }
        pairs(protection.$fileMode) { _, m in mode("Files", m.short) }
        pairs(firewall.$mode) { [weak firewall] _, m in
            guard firewall?.fallingBack != true else { return }          // the firewall turned itself to Watch
            mode("Network", m.short)
        }
        pairs(protection.$pausedUntil) { _, until in
            if let until, until > Date() {
                mode("Protection", "Paused until \(until.formatted(date: .omitted, time: .shortened))")
            } else {
                mode("Protection", "Resumed")
            }
        }
    }

    /// Calls `report` with the value before and after each change (a @Published publisher sends the new value as it is
    /// about to be set, and the current one first).
    private func pairs<T: Equatable>(_ publisher: Published<T>.Publisher, _ report: @escaping (T, T) -> Void) {
        var last: T?
        publisher.sink { new in
            defer { last = new }
            guard let old = last, old != new else { return }
            report(old, new)
        }
        .store(in: &cancellables)
    }
}
