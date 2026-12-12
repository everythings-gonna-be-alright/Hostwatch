import AppKit
import Combine

/// The decision log: every answer you gave, every pattern you marked, every rule and mode you changed, with its time.
/// Answers come from the monitors' callbacks. Rules and modes are watched from outside: some change through a SwiftUI
/// binding straight into the list, so a before-and-after comparison is the one place that sees them all.
extension AppDelegate {
    func setUpDecisionLog() {
        let log = decisions
        firewall.onAnswered = { [weak log] p, allow, once in
            log?.answered(LoggedDecision(date: Date(), area: .connection,
                                   action: allow && once && p.again ? Self.forSession : Self.answer(allow: allow, once: once),
                                   subject: "\(p.who) → \(p.destination):\(p.event.remotePort)",
                                   place: "Firewall question", allow: allow,
                                   facts: DecisionFacts.connection(p), patternKey: p.patternKey))
        }
        protection.onAnswered = { [weak log, weak protection] ask, choice in
            let e = ask.event
            let subject = ask.area == .launches ? (e.args.isEmpty ? e.target : e.args)
                : "\(e.name) → \((e.target as NSString).abbreviatingWithTildeInPath)"
            let allow = choice.allows
            var action = choice == .allowOnce && ask.again ? Self.forSession
                : Self.answer(allow: allow, once: choice == .allowOnce || choice == .blockOnce)
            var facts = DecisionFacts.protection(ask, place: ask.group.flatMap { protection?.placeTitle(group: $0) })
            if case .allowFolder(let folder) = choice {
                action = "Always Allow in Folder"
                facts.append(.init(label: "Folder", value: AccessRules.display(folder), data: true))
            }
            log?.answered(LoggedDecision(date: Date(), area: ask.area == .launches ? .launch : .file,
                                   action: action, subject: subject, place: "Protection question", allow: allow,
                                   facts: facts,
                                   patternKey: e.signatureKey))
        }
        claudeGuard.onAnswered = { [weak log] p, allow in
            let masked = String(Secrets.mask(p.subject, marker: Secrets.historyMarker).prefix(2_000))
            log?.answered(LoggedDecision(date: Date(), area: .claudeCode, action: allow ? "Allowed" : "Declined",
                                   subject: "\(p.tool): \(masked.prefix(300))", place: "Claude Code guard", allow: allow,
                                   facts: DecisionFacts.claudeCode(p, subject: masked)))
        }
        signatures.onYouSet = { [weak log, weak signatures] status, keys, note, before in
            for key in keys {
                let entry = signatures?.entry(key)
                let subject = entry.map { "\($0.process) → \($0.pattern)" } ?? key
                log?.changed(LoggedDecision(date: Date(), area: .pattern, action: DecisionDiff.action(status), subject: subject,
                                      place: note.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "Patterns",
                                      allow: DecisionDiff.allows(status),
                                      facts: DecisionFacts.pattern(entry, key: key, before: before[key], note: nil), patternKey: key))
            }
        }
        watchWithoutYou(log)
        watchRules(log)
        watchModes(log)
        // Loading and moving old settings at launch are not your decisions: the log starts once that's done.
        DispatchQueue.main.async { log.recording = true }
    }

    /// What happened without you: the AI let it through this time, or a question ran out. Marked, so the log shows
    /// every decision made, and which were yours. Chained after what was set before (the AI notice).
    private func watchWithoutYou(_ log: DecisionLog) {
        let noticeProtection = protection.onAIAllowed
        protection.onAIAllowed = { [weak log, weak protection] ask, note in
            noticeProtection?(ask, note)
            log?.withoutYou(Self.protectionEntry(ask, action: "Allowed This Time", allow: true, by: .ai, aiNote: note,
                                                 place: ask.group.flatMap { protection?.placeTitle(group: $0) }))
        }
        let noticeFirewall = firewall.onAIAllowed
        firewall.onAIAllowed = { [weak log] p, note in
            noticeFirewall?(p, note)
            log?.withoutYou(LoggedDecision(date: Date(), area: .connection, action: "Allowed This Time",
                                           subject: "\(p.who) → \(p.destination):\(p.event.remotePort)", place: "Firewall question",
                                           allow: true, facts: [LoggedDecision.Fact(label: "AI said", value: note)] + DecisionFacts.connection(p),
                                           patternKey: p.patternKey, by: .ai))
        }
        protection.onExpired = { [weak log, weak protection] ask in
            // Paused by Hostwatch, or started by your test run: it goes on without an answer. Else macOS blocks it.
            let wentOn = ask.reactive || ask.testRun
            log?.withoutYou(Self.protectionEntry(ask, action: wentOn ? "No Answer: Went On" : "No Answer: Blocked",
                                                 allow: wentOn, by: .noAnswer, aiNote: nil,
                                                 place: ask.group.flatMap { protection?.placeTitle(group: $0) }))
        }
    }

    private static func protectionEntry(_ ask: ProtectionAsk, action: String, allow: Bool, by: LoggedDecision.By,
                                        aiNote: String?, place: String?) -> LoggedDecision {
        let e = ask.event
        let subject = ask.area == .launches ? (e.args.isEmpty ? e.target : e.args)
            : "\(e.name) → \((e.target as NSString).abbreviatingWithTildeInPath)"
        let said = aiNote.map { [LoggedDecision.Fact(label: "AI said", value: $0)] } ?? []
        return LoggedDecision(date: Date(), area: ask.area == .launches ? .launch : .file, action: action, subject: subject,
                              place: "Protection question", allow: allow,
                              facts: said + DecisionFacts.protection(ask, place: place), patternKey: e.signatureKey, by: by)
    }

    static let forSession = "Allow for This Session"

    static func answer(allow: Bool, once: Bool) -> String {
        once ? (allow ? "Allow Once" : "Block Once") : (allow ? "Always Allow" : "Always Block")
    }

    private func watchRules(_ log: DecisionLog) {
        func rule(_ subject: String, _ action: String, _ place: String, before: String? = nil, after: String? = nil) {
            log.changed(LoggedDecision(date: Date(), area: .rule, action: action, subject: subject, place: place,
                                       facts: DecisionFacts.change(before: before, after: after)))
        }
        /// Each changed item of a list, with how it read before and after.
        func each<T: Equatable & Identifiable>(_ old: [T], _ new: [T], _ subject: (T) -> String, _ place: String,
                                               _ line: (T) -> String) where T.ID: Hashable {
            let was = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            for (item, change) in DecisionDiff.changes(old, new, id: \.id) {
                let before = change == "Added" ? nil : (change == "Removed" ? item : was[item.id]).map(line)
                rule(subject(item), change, place, before: before, after: change == "Removed" ? nil : line(item))
            }
        }
        pairs(protection.$accessRules) { old, new in
            each(old, new, { "\($0.program.map { PlaceExceptions.name($0) } ?? "Any program") → \($0.target)" }, "Rules",
                 DecisionFacts.line)
        }
        pairs(protection.$destinations) { old, new in
            each(old, new, { "Destination \($0.target)" }, "Network rules", DecisionFacts.line)
        }
        pairs(protection.$customPlaces) { old, new in
            each(old, new, { "Protected place \(($0.path as NSString).abbreviatingWithTildeInPath)" }, "Protected Files and Folders",
                 DecisionFacts.line)
        }
        pairs(protection.$appFiles) { old, new in
            each(old, new, { "File rules for \($0.name)" }, "App rules", DecisionFacts.line)
        }
        pairs(protection.$groups) { old, new in
            for (id, change) in DecisionDiff.changes(old, new) {
                let title = ProtectedGroup.all.first { $0.id == id }?.title ?? id
                let on = new[id]?.on
                rule("Protected files: \(title)", change == "Changed" && on != old[id]?.on ? (on == true ? "On" : "Off") : change,
                     "Protected Files and Folders", before: old[id].map(DecisionFacts.line), after: new[id].map(DecisionFacts.line))
            }
        }
        pairs(firewall.$apps) { old, new in
            each(old, new, { "Network rules for \($0.name)" }, "App rules", DecisionFacts.line)
        }
        pairs(firewall.$everywhereBlocked) { _, on in
            rule("Any other program: Block", on ? "On" : "Off", "Global rules")
        }
    }

    private func watchModes(_ log: DecisionLog) {
        func mode(_ subject: String, _ action: String, from: String? = nil) {
            log.changed(LoggedDecision(date: Date(), area: .mode, action: action, subject: subject, place: "Protection",
                                       facts: from.map { [LoggedDecision.Fact(label: "Before", value: $0)] }))
        }
        pairs(protection.$launchMode) { old, m in mode("Launches", m.short, from: old.short) }
        pairs(protection.$fileMode) { old, m in mode("Files", m.short, from: old.short) }
        pairs(firewall.$mode) { [weak firewall] old, m in
            guard firewall?.fallingBack != true else { return }          // the firewall turned itself to Watch
            mode("Network", m.short, from: old.short)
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
