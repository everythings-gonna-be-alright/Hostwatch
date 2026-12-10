import AppKit
import Combine
import SwiftUI

/// Events ▸ Agents' actions: what needs a look, pause and stop, limits. source: docs/adr/0032-agents-look-pause-limits.md
extension AppDelegate {
    func setUpAgents() {
        let desk = agentDesk
        // The stories a session is in, whenever the list of stories changes.
        stories.$stories.receive(on: RunLoop.main).sink { [weak self] list in self?.sessions.learn(stories: list) }.store(in: &cancellables)
        desk.blockPattern = { [weak self] key in
            guard let self, let was = self.signatures.entry(key) else { return nil }
            self.signatures.set(.dangerous, keys: [key], note: "blocked in Agents")
            return { [weak self] in self?.signatures.takeBack(to: was, from: .dangerous, note: "taken back in Agents") }
        }
        desk.undo.manager = { [weak self] in self?.activityWindow?.undoManager }
        desk.log = { [weak self] action, subject, allow in
            let masked = String(Secrets.mask(subject, marker: Secrets.historyMarker).prefix(300))
            self?.decisions.changed(LoggedDecision(date: Date(), area: .agent, action: action, subject: masked, place: "Agents", allow: allow, facts: []))
        }
        desk.askToStop = { [weak self] s in self?.askToStop(s) }
        desk.openLimits = { [weak self] project in self?.openAgentLimits(project) }

        let guarding = desk.guarding
        guarding.off = { [weak self] in self?.protection.paused ?? false }
        guarding.session = { [weak self] e in
            guard let self else { return nil }
            return e.session > 0 ? self.sessions.session(e.session) : self.sessions.session(of: e)
        }
        guarding.sessionByPid = { [weak self] in self?.sessions.session($0) }
        guarding.stop = { [weak self] pid, path in self?.protection.engine.stop(pid: pid, path: path) ?? false }
        guarding.pause = { [weak self, weak desk] s, why in
            guard let self, let desk else { return false }
            return desk.pause.pause(s.id, known: self.sessions.started(by: s.id), why: why)
        }
        guarding.note = { [weak self] e, _ in self?.sessions.look(e) }
        guarding.acted = { [weak self] e, s, why, stopped, paused in
            guard let self else { return }
            if e.kind == .file {
                self.protection.record(area: .files, event: e, decision: ProtectionDecision(verdict: .block, reason: why, byYou: true),
                                       verdict: .block, enforced: stopped)
            }
            self.notifyLimit(s, program: e.name, why: why, stopped: stopped, paused: paused)
        }
        model.agentLimits = guarding
        protection.agentLimit = { [weak guarding] e in guarding?.refuses(e) }
        firewall.agentLimit = { [weak guarding] e in guarding?.refuses(e) }
        claudeGuard.agentLimit = { [weak guarding] r in guarding?.refuses(r) }
        sessions.onTurn = { [weak self] s, was, now in
            // A one-off (`claude -p`) is a script's, not a conversation you wait for.
            guard s.oneShot != true, let done = AgentFinish.finished(from: was, to: now, now: Date()) else { return }
            Task { [weak self] in await self?.notifyFinished(s, start: done.start, end: done.end) }
        }
        desk.limits.onChange = { [weak self, weak desk] old, new in
            self?.firewall.rulesChanged()                                             // the collector forgets its answers
            for c in AgentLimits.changes(old, new) { desk?.log(c.action, c.subject, c.allow) }
        }
    }

    /// One notification per session and limit every five minutes: a build that tries a site forty times is one.
    private func notifyLimit(_ s: AgentSession, program: String, why: String, stopped: Bool, paused: Bool) {
        guard !AppPaths.isDemo, UserDefaults.standard.object(forKey: "notificationsAllowed") as? Bool ?? true else { return }
        guard stopped || paused else { return }
        let id = "\(s.id)|\(why)"
        if let last = limitNotified[id], Date().timeIntervalSince(last) < 300 { return }
        limitNotified[id] = Date()
        let reason = why.prefix(1).uppercased() + why.dropFirst() + "."
        criticalAlerts.agentAlert(id: "\(s.id)", title: paused ? "\(s.agent.short) was paused in \(s.projectName)" : "\(program) was stopped in \(s.projectName)",
                                  body: paused ? "\(reason) It waits until you resume or stop it in Events ▸ Agents." : "\(reason) You set this limit.")
    }

    /// "Done in 14 min: 6 files changed, nothing unusual." Not when you are looking at it.
    private func notifyFinished(_ s: AgentSession, start: Date, end: Date) async {
        let run = await agentDesk.finished(s, start: start, end: end)
        let defaults = UserDefaults.standard
        guard !AppPaths.isDemo, defaults.object(forKey: AgentFinish.key) as? Bool ?? true,
              defaults.object(forKey: "notificationsAllowed") as? Bool ?? true, !(agentsOnScreen && agentDesk.onScreen == s.id) else { return }
        criticalAlerts.agentFinished(session: s.id, title: "\(s.agent.short) is done in \(s.projectName)", body: "\(s.topic)\n\(run.words)")
    }

    /// Names what ends, then ends it.
    private func askToStop(_ s: AgentSession) {
        let others = agentDesk.running(under: s)
        let names = Dictionary(grouping: others.map(\.name).filter { !$0.isEmpty }, by: { $0 }).sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }
            .prefix(6).map { $0.value.count > 1 ? "\($0.key) ×\($0.value.count)" : $0.key }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Stop \(s.agent.short) in \(s.projectName)?"
        alert.informativeText = (others.isEmpty ? "The agent ends now."
            : "The agent ends now, with the \(others.count) program\(others.count == 1 ? "" : "s") it started: \(names.joined(separator: ", ")).")
            + " What they were writing may be left half done. The conversation is kept, and your agent can go on with it later."
        alert.addButton(withTitle: "Stop")
        alert.addButton(withTitle: "Cancel")
        alert.buttons[0].hasDestructiveAction = true
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        agentDesk.stop(s)
    }

    /// Project Limits: one window per project.
    func openAgentLimits(_ project: String) {
        guard !project.isEmpty else { return }
        if let w = limitWindows[project], w.isVisible { w.makeKeyAndOrderFront(nil); return }
        let w = SecondaryWindow.make(title: "Project Limits", size: NSSize(width: 560, height: 640), minSize: NSSize(width: 480, height: 420),
                                     root: AgentLimitsView(project: project, store: agentDesk.limits, sessions: sessions, claudeGuard: claudeGuard,
                                                           firewall: firewall))
        limitWindows[project] = w
        w.makeKeyAndOrderFront(nil)
    }

    /// "An agent finished" was clicked: what it changed, or what it said when it changed nothing.
    func openAgentRun(_ id: Int) {
        openAgent(id)
        agentDesk.wantedPage = agentDesk.runs[id]?.changed == 0 ? .trace : .changes
    }

    /// A notification about an agent was clicked: its session.
    func openAgent(_ id: Int) {
        openActivityWindow(fullScreen: false)
        model.windowTab = 0
        running.agentsShowing = true
        agentDesk.wanted = id
    }
}

private extension AgentSession {
    var projectName: String { place.isEmpty ? "your session" : place }
}
