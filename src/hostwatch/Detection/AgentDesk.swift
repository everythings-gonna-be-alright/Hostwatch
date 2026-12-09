import Foundation

/// What you can do with a session from Events ▸ Agents, in one place for the views: pause and stop it, call a finding
/// fine, block what it touched, set its project's limits. source: docs/adr/0032-agents-look-pause-limits.md
@MainActor
final class AgentDesk: ObservableObject {
    let sessions: AgentSessions
    let stories: StoryEngine
    let pause = AgentPause()
    let limits: AgentLimitsStore
    let guarding: AgentLimitGuard
    let tokens = AgentTokens()

    // Set by the app.
    /// Marks a pattern Dangerous.
    var blockPattern: (String) -> Void = { _ in }
    /// Your deliberate acts, for the decision log: what you did, to what.
    var log: (_ action: String, _ subject: String, _ allow: Bool) -> Void = { _, _, _ in }
    /// Asks before it ends the agent and what it started.
    var askToStop: (AgentSession) -> Void = { _ in }
    /// A session to bring into view (a notification's click).
    @Published var wanted: Int?
    /// Opens Project Limits for a project folder.
    var openLimits: (String) -> Void = { _ in }

    init(sessions: AgentSessions, stories: StoryEngine, limits: AgentLimitsStore = AgentLimitsStore()) {
        self.sessions = sessions
        self.stories = stories
        self.limits = limits
        guarding = AgentLimitGuard(store: limits)
    }

    func pauseOrResume(_ s: AgentSession) {
        if pause.isPaused(s.id) {
            pause.resume(s.id)
            log("Resumed", s.name, true)
        } else if pause.pause(s.id, known: sessions.started(by: s.id)) {
            log("Paused", s.name, false)
        }
    }

    func stop(_ s: AgentSession) {
        pause.stop(s.id, known: sessions.started(by: s.id))
        log("Stopped", s.name, false)
    }

    /// The programs a stop would end now, the agent left out: named before you confirm.
    func running(under s: AgentSession) -> [KernelProcess] {
        Array(AgentTree.members(agent: Int32(clamping: s.id), known: sessions.started(by: s.id), in: pause.table()).dropFirst())
    }

    /// The stories of a session, as its list shows them.
    func stories(of s: AgentSession) -> [Story] {
        (s.storyIDs ?? []).compactMap { id in stories.stories.first { $0.id == id } }
    }

    func fine(_ f: AgentFinding, in s: AgentSession) {
        sessions.markFine(f, in: s)
        log("Called Fine", "\(f.program) \(f.reason): \(f.what)", true)
    }

    /// What Block would do with a finding, in words, or nil when there is nothing to block: it was stopped already, or
    /// a limit there would stop the agent itself.
    func blockWords(_ f: AgentFinding, in s: AgentSession) -> String? {
        guard f.kind != .stopped else { return nil }
        if let key = f.patternKey, !key.isEmpty { return "Marks this pattern Dangerous, for every program that runs it" }
        guard !s.projectRoot.isEmpty, s.projectRoot != AppPaths.userHome else { return nil }
        let name = (s.projectRoot as NSString).lastPathComponent
        if let site = f.site, !site.isEmpty { return "Agents in \(name) may not reach \(site) any more" }
        guard let place = blockPlace(f, in: s) else { return nil }
        return "Agents in \(name) may not open \(AppPlace(place: place.place, isFolder: place.isFolder).title) any more"
    }

    func block(_ f: AgentFinding, in s: AgentSession) {
        if let key = f.patternKey, !key.isEmpty { blockPattern(key); return }
        if let site = f.site, !site.isEmpty { limits.blockSite(site, in: s.projectRoot); return }
        if let p = blockPlace(f, in: s) { limits.blockPlace(p.place, isFolder: p.isFolder, in: s.projectRoot) }
    }

    /// Already limited: the row says so instead of offering it again.
    func isBlocked(_ f: AgentFinding, in s: AgentSession) -> Bool {
        let l = limits.limits(project: s.projectRoot)
        guard l.on else { return false }
        if let site = f.site, f.patternKey == nil { return l.blockedSites.contains(site) }
        return blockPlace(f, in: s).map { p in l.places.contains { $0.place == p.place } } ?? false
    }

    private func blockPlace(_ f: AgentFinding, in s: AgentSession) -> (place: String, isFolder: Bool)? {
        if let g = f.place {
            return AgentLimits.groups.contains { AppPlace.group($0.id) == g } ? (g, true) : nil
        }
        guard let path = f.path else { return nil }
        let area = AgentFindings.area(path)
        let isFolder = area != path
        return AgentLimitPolicy.refusal(adding: area, project: s.projectRoot) == nil ? (area, isFolder) : nil
    }
}
