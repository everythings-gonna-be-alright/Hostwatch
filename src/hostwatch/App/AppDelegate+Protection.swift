import AppKit
import SwiftUI

/// Launch and file protection: the rehearsal on the live feed, the collector's Endpoint Security questions, and the
/// panel that asks you. source: docs/adr/0011-protection.md
extension AppDelegate {
    func setUpProtection() {
        model.protection = protection
        protection.decidedByYou = { [weak signatures] key in signatures?.decidedByYou(key) ?? false }
        protection.onConfigChange = { [weak self] in
            guard let self else { return }
            self.model.guardConfig = self.protection.collectorConfig()
            self.firewall.rulesChanged()                     // a network rule may have changed what passes
        }
        protection.answer = { [weak self] id, allow, ttl in self?.model.sendGuardAnswer(id: id, allow: allow, ttl: ttl) }
        protection.waiting = { [weak self] id in self?.model.sendGuardWait(id: id) }
        protection.deferHold = { [weak self] id in self?.model.sendGuardDefer(id: id) }
        model.onGuardLate = { [weak self] id, pid in self?.protection.collectorLate(id: id, pid: pid) }
        protection.markPattern = { [weak self] event, status in
            guard let self else { return }
            // A held launch can be its pattern's first sighting: its event arrives after your answer. Setting a pattern
            // that isn't there does nothing, so Always Allow was forgotten and the same launch asked again next time.
            if self.signatures.entry(event.signatureKey) == nil { _ = self.signatures.observe(event) }
            self.signatures.set(status, keys: [event.signatureKey], note: status == .safe ? "allowed in Protection" : "blocked in Protection")
        }
        protection.onPromptsChange = { [weak self] in
            self?.refreshProtectionPanels()
            self?.refreshFirewallPanels()               // a held connection question may be next
        }
        // The collector holds programs invisibly to your shell when it runs as the root service.
        protection.engine.remote = ReactiveEnforcer.Remote(
            hold: { [weak self] pid in
                guard let self, self.collector.usesDaemon, self.model.connected else { return false }
                self.model.sendHold(pid: Int(pid))
                return true
            },
            release: { [weak self] pid, stop in self?.model.sendRelease(pid: Int(pid), stop: stop) })
        model.onHoldResult = { [weak self] pid, method in self?.protection.engine.holdResult(pid: pid, method: method) }
        protection.engine.onMethodKnown = { [weak self] _ in self?.refreshProtectionPanels() }
        protection.onLaunchAnswered = { [weak self] event, allowed in
            self?.firewall.launchAnswered(pid: event.pid, name: event.name, allowed: allowed)
        }
        protection.aiCheck = { [weak self] event in await self?.checkWithAI(event) }
        protection.onAIAllowed = { [weak self] ask, note in self?.aiNotices.allowed(.ask(ask), note: note) }
        let adopted = firewall.adoptPrograms(from: protection.destinations)
        if adopted != protection.destinations { protection.destinations = adopted }
        firewall.networkDecision = { [weak self] f in self?.protection.networkDecision(host: f.host, ip: f.ip, program: f.program) }
        model.onGuardStatus = { [weak self] state, detail in self?.protection.enforcerStatus(state, detail) }
        model.onGuardAsk = { [weak self] obj in
            guard let self, let ask = Self.protectionAsk(obj) else { return }
            self.protection.handleAsk(ask, status: self.signatures.status(for: ask.event))
        }
        model.onGuardBlock = { [weak self] obj in
            guard let self, let ask = Self.protectionAsk(obj) else { return }
            self.protection.collectorBlocked(ask.event, area: ask.area, reason: obj["reason"] as? String ?? "stopped")
        }
        model.onGuardAway = { [weak self] obj in
            guard let self, let report = AwayReport(obj), report.matters else { return }
            if report.appEnded {
                let n = report.notification
                self.criticalAlerts.appEnded(title: n.title, body: n.body)
            }
            for d in report.decisions { self.decisions.withoutYou(d) }
        }
        protection.launchPrograms = { [weak signatures] in
            guard let signatures else { return HoldPrograms() }
            return HoldPrograms.compile(signatures.entriesByKey.values.filter { $0.kind == .exec }.map {
                HoldPrograms.Seen(target: $0.exampleTarget, status: signatures.status(forKey: $0.id), risk: $0.risk)
            })
        }
        // Your launch decisions change what the collector settles itself: sent again once the patterns are quiet.
        signatures.$revision.debounce(for: .seconds(3), scheduler: RunLoop.main).sink { [weak self] _ in
            guard let self else { return }
            let config = self.protection.collectorConfig()
            if !NSDictionary(dictionary: config).isEqual(to: self.model.guardConfig) { self.model.guardConfig = config }
        }.store(in: &cancellables)
        model.guardConfig = protection.collectorConfig()
    }

    /// A collector line about a held (or stopped) launch or file access, as an event the patterns understand.
    static func protectionAsk(_ obj: [String: Any]) -> ProtectionAsk? {
        func str(_ k: String) -> String { obj[k] as? String ?? "" }
        func int(_ k: String) -> Int { (obj[k] as? NSNumber)?.intValue ?? 0 }
        let path = str("path")
        guard !path.isEmpty else { return nil }
        let name = (path as NSString).lastPathComponent
        let time = Date().formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().second())
        let event: ActivityEvent
        let area: ProtectionArea
        if str("what") == "open" {
            event = ActivityEvent(kind: .file, time: time, pid: int("pid"), ppid: int("ppid"), name: name, proc: path,
                                  target: str("file"), extra: str("mode").isEmpty ? "r" : str("mode"), parent: str("parent"),
                                  responsible: str("resp"), agent: str("agent"))
            area = .files
        } else {
            var e = ActivityEvent(kind: .exec, time: time, pid: int("pid"), ppid: int("ppid"), name: name, proc: path,
                                  target: path, extra: "", parent: str("parent"), args: str("args"),
                                  responsible: str("resp"), agent: str("agent"))
            e.cwd = str("cwd")
            event = e
            area = .launches
        }
        let seconds = (obj["deadline"] as? NSNumber)?.doubleValue ?? 10
        var ask = ProtectionAsk(id: int("id"), event: event, area: area, reason: "", group: nil,
                                deadline: Date().addingTimeInterval(seconds))
        if area == .files, let op = HoldOp(rawValue: str("op")), op != .open {
            ask.op = op
            ask.other = str("other")
            ask.into = obj["into"] as? Bool ?? false
            ask.escapes = obj["escapes"] as? Bool ?? false
        }
        return ask
    }

    /// A paused program, as the AI sees it: the fast model you chose (on-device, or your own server), the pattern
    /// with its context, the rule in LiveAICheck. Nil when no fast model is ready: then you are asked straight away.
    func checkWithAI(_ event: ActivityEvent) async -> LiveAICheck.Outcome? {
        let model = LocalModelChoice.model()
        guard model.status().isReady else { return nil }
        let entry = signatures.entry(event.signatureKey) ?? SignatureEntry.seen(event)
        // The paused launch's own chain: the pattern's stored example is an earlier run, usually gone from history.
        let context = triageContext(for: event) ?? classifier.context?(entry)
        let signs = TriagePrompt.warningSigns(entry, context: context)
        let verdict = try? await model.triage(TriagePrompt.pattern(entry, context: context))
        let why = LiveAICheck.AIWhy(signs: signs, trail: context?.trail ?? "", origin: context?.origin ?? "",
                                    risk: entry.risk == .high ? (entry.note ?? "") : "")
        let outcome = LiveAICheck.outcome(verdict: verdict, risk: entry.risk, warned: !signs.isEmpty,
                                          refusal: SignatureBuilder.aiSafeRefusal(entry, code: CodeOrigin.onDisk), why: why)
        countAICheck(event, outcome)
        return outcome
    }

    /// The AI's repeated allows stick (ADR 0051), counted here, where launches, files and connections are all checked.
    /// The third allow in a row is the AI's decision, logged as made without you.
    private func countAICheck(_ event: ActivityEvent, _ outcome: LiveAICheck.Outcome) {
        let key = event.signatureKey
        guard !key.isEmpty else { return }
        switch outcome {
        case .allow(let note):
            // A held launch can be its pattern's first sighting: its event arrives after the answer.
            if signatures.entry(key) == nil { _ = signatures.observe(event) }
            guard signatures.aiAllowed(key, note: note), let e = signatures.entry(key) else { return }
            decisions.withoutYou(LoggedDecision(date: Date(), area: .pattern, action: DecisionDiff.action(.safe),
                                                subject: "\(e.process) → \(e.pattern)", place: "AI checks", allow: true,
                                                facts: [LoggedDecision.Fact(label: "AI said", value: note)]
                                                    + DecisionFacts.pattern(e, key: e.id, before: .unclassified, note: nil),
                                                patternKey: e.id, by: .ai))
        case .ask(_, _?, _, _):                    // the AI answered, and not a clear Safe
            signatures.aiDoubted(key)
        case .ask:
            break                                   // no answer in time: the AI said nothing
        }
    }

    /// Every waiting launch and file question in one window, like the firewall's: the card for one, a list beside it
    /// for more. What the AI is still checking isn't a question yet: it shows as a notice.
    func refreshProtectionPanels() {
        let decided = protection.prompts.filter { !$0.checking && ($0.aiVerdict != nil || $0.aiNote != nil) }
        aiNotices.update([.launch, .file], checking: protection.prompts.filter(\.checking).map(AICheckNotices.Item.ask),
                         waiting: Dictionary(decided.map { ("p\($0.id)", AICheckNotices.summary($0.aiVerdict, $0.aiNote)) },
                                             uniquingKeysWith: { a, _ in a }))
        let questions = protectionQuestions.questions
        questions.shellPaused = { [weak self] ask in
            guard let self else { return false }
            // Paused the way the shell sees, from an interactive shell: after Allow, it goes on in the background.
            let shells: Set<String> = ["zsh", "bash", "fish", "sh", "dash", "ksh", "tcsh", "csh", "nu"]
            return shells.contains((ask.event.parent as NSString).lastPathComponent)
                && self.protection.engine.pausedTheShellWay(ask.event.pid)
        }
        questions.scheduleExpiry()
        protectionQuestions.refresh()
    }
}
