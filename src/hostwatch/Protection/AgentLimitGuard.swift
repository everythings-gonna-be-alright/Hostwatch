import Foundation

/// Holds sessions to their project's limits, in the earliest place that can: Claude Code's hook before a call runs,
/// the collector or the firewall before a file or a connection opens, else right after, when its event arrives. Not
/// while protection is paused. source: docs/adr/0032-agents-look-pause-limits.md
@MainActor
final class AgentLimitGuard {
    let store: AgentLimitsStore

    // Set by the app.
    var session: (ActivityEvent) -> AgentSession? = { _ in nil }
    var sessionByPid: (Int) -> AgentSession? = { _ in nil }
    /// Ends the command that did it. False when it may not be stopped, or is gone.
    var stop: (Int, String) -> Bool = { _, _ in false }
    /// The agent itself did it: ending it would lose your conversation, so it waits for you.
    var pause: (AgentSession, String) -> Bool = { _, _ in false }
    var off: () -> Bool = { false }
    /// What was refused before it happened has no event of its own: it joins the session's list here.
    var note: (ActivityEvent, AgentSession) -> Void = { _, _ in }
    /// A command was stopped, or the agent paused: the charts and a notification.
    var acted: (ActivityEvent, AgentSession, _ why: String, _ stopped: Bool, _ paused: Bool) -> Void = { _, _, _, _, _ in }

    /// Connections the firewall just refused, by process and place: their event still comes, with nothing left to stop.
    private var refused: [String: Date] = [:]

    init(store: AgentLimitsStore) { self.store = store }

    /// The agent's own work, not a command it started: its process, or another copy of it.
    static func isOwn(_ e: ActivityEvent, _ s: AgentSession) -> Bool { e.pid == s.id || CodingAgent.of(e.proc) == s.agent }

    private func judge(_ e: ActivityEvent) -> (AgentSession, String)? {
        guard !store.all.isEmpty, !off(), let s = session(e), let l = AgentLimitPolicy.limits(for: s, in: store.all),
              let why = AgentLimitPolicy.refusal(e, agent: s.agent, own: Self.isOwn(e, s), limits: l) else { return nil }
        return (s, why)
    }

    /// The collector or the firewall holds this and asks: why it may not happen, or nil when the limits don't mind.
    func refuses(_ e: ActivityEvent) -> String? {
        guard let (s, why) = judge(e) else { return nil }
        if e.kind == .net {
            let now = Date()
            refused = refused.filter { now.timeIntervalSince($0.value) < 30 }
            refused[Self.key(e)] = now
        }
        var seen = e
        if seen.ts == 0 { seen.ts = Date().timeIntervalSince1970 }
        seen.session = s.id
        seen.protection = .blocked
        seen.protectionReason = why
        // A refused connection's own event arrives too, and is counted then.
        if e.kind != .net { note(seen, s); acted(seen, s, why, true, false) }
        return why
    }

    /// An event of something that already happened: the command is stopped, the agent itself paused. True when a limit
    /// covered it, so nothing else needs to judge it.
    func enforce(_ e: inout ActivityEvent) -> Bool {
        guard let (s, why) = judge(e) else { return false }
        e.protectionReason = why
        if e.kind == .net, refused.removeValue(forKey: Self.key(e)) != nil {
            e.protection = .blocked
            return true
        }
        if Self.isOwn(e, s) {
            e.protection = .wouldBlock
            // Its own connections are only marked: it makes them all the time, and pausing takes nothing back.
            if e.kind == .file, pause(s, why) {
                e.protectionReason = why + " (the agent was paused)"
                acted(e, s, why, false, true)
            }
            return true
        }
        let stopped = stop(e.pid, e.proc)
        e.protection = stopped ? .blocked : .wouldBlock
        if !stopped { e.protectionReason = why + " (it had already ended, or couldn't be stopped)" }
        acted(e, s, why, stopped, false)
        return true
    }

    /// A Claude Code tool call, before it runs.
    func refuses(_ r: GuardRequest) -> String? {
        guard !store.all.isEmpty, !off() else { return nil }
        let s = sessionByPid(r.agentPid)
        let l = s.flatMap { AgentLimitPolicy.limits(for: $0, in: store.all) } ?? AgentLimitPolicy.limits(root: nil, cwd: r.cwd, in: store.all)
        guard let l, let why = AgentLimitPolicy.refusal(tool: r.tool, input: r.input, cwd: r.cwd, limits: l) else { return nil }
        if let s {
            var e = ActivityEvent(kind: .exec, time: "", pid: s.id, ppid: 0, name: r.tool, proc: r.tool, target: r.tool, extra: "", parent: "",
                                  args: String(Secrets.mask(r.subject, marker: Secrets.historyMarker).prefix(300)))
            e.ts = Date().timeIntervalSince1970
            e.session = s.id
            e.protection = .blocked
            e.protectionReason = why
            note(e, s)
        }
        return why
    }

    private static func key(_ e: ActivityEvent) -> String { "\(e.pid)|\(e.target)" }
}
