import Foundation

/// The views of one session, in their order on the switch and under ⌥1 to ⌥4.
enum AgentPage: Int, CaseIterable, Sendable {
    case trace = 1, timeline, graph, changes

    var title: String {
        switch self {
        case .trace: "Trace"
        case .timeline: "Timeline"
        case .graph: "Graph"
        case .changes: "Changes"
        }
    }

    var symbol: String {
        switch self {
        case .trace: "list.bullet.rectangle"
        case .timeline: "chart.bar.xaxis"
        case .graph: "point.3.filled.connected.trianglepath.dotted"
        case .changes: "plus.forwardslash.minus"
        }
    }

    var help: String {
        switch self {
        case .trace: "each prompt with what the agent thought, said and did, and what the Mac saw for each tool call"
        case .timeline: "a lane per command over time, with what each read, wrote and reached"
        case .graph: "the agent, its commands and what they touched, joined by lines"
        case .changes: "the files it created, edited or deleted, with the difference"
        }
    }
}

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
    let undo = AgentUndo()

    // Set by the app.
    /// Marks a pattern Dangerous, and hands back how to undo it.
    var blockPattern: (String) -> (() -> Void)? = { _ in nil }
    /// Your deliberate acts, for the decision log: what you did, to what.
    var log: (_ action: String, _ subject: String, _ allow: Bool) -> Void = { _, _, _ in }
    /// Asks before it ends the agent and what it started.
    var askToStop: (AgentSession) -> Void = { _ in }
    /// A session to bring into view (a notification's click).
    @Published var wanted: Int?
    /// A view of it to show, and a jump to what needs a look (the View menu, a notice's click).
    @Published var wantedPage: AgentPage?
    @Published var wantedLook = false
    @Published var wantedAll = false
    /// The session on screen, nil on All Sessions or another page. Not published: it only answers a question.
    var onScreen: Int?
    /// Each session's last finished turn.
    private(set) var runs: [Int: AgentRun] = [:]
    /// Opens Project Limits for a project folder.
    var openLimits: (String) -> Void = { _ in }

    init(sessions: AgentSessions, stories: StoryEngine, limits: AgentLimitsStore = AgentLimitsStore()) {
        self.sessions = sessions
        self.stories = stories
        self.limits = limits
        guarding = AgentLimitGuard(store: limits)
    }

    /// A turn ended: looks at what it changed, in the background, and hands over what it came to.
    func finished(_ s: AgentSession, start: Date, end: Date) async -> AgentRun {
        let from = start.timeIntervalSince1970
        let writes = (sessions.writes[s.id] ?? [:]).values.filter { $0.last >= from }, project = s.cwd
        let changes = writes.isEmpty ? [] : await Task.detached(priority: .utility) { [writes = Array(writes)] in
            AgentChanges.resolve(writes, project: project, since: start)
        }.value
        let now = sessions.session(s.id) ?? s
        let run = AgentFinish.run(now, start: start, end: end, changes: changes, stories: stories(of: now))
        runs = runs.filter { sessions.session($0.key) != nil }
        runs[now.id] = run
        return run
    }

    /// What a session is doing, for the menu bar and the dots: its transcript first.
    func doing(_ s: AgentSession, now: Date) -> AgentBrief.Doing {
        AgentBrief.doing(s, turn: sessions.turns[s.id], pausedSince: pause.paused[s.id]?.since, now: now)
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
        let held = sessions.markFine(f, in: s), project = s.projectRoot
        let subject = "\(f.program) \(f.reason): \(f.what)"
        log("Called Fine", subject, true)
        undo.did(AgentAct(session: s.id, words: "Marked fine", name: "Fine") { [weak self] in
            self?.sessions.takeBackFine(f.id, project: project, held: held)
            self?.log("Took Back Fine", subject, false)
        })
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
        func did(_ words: String, _ back: @escaping () -> Void) {
            undo.did(AgentAct(session: s.id, words: words, name: "Block", back: back))
        }
        if let key = f.patternKey, !key.isEmpty {
            if let back = blockPattern(key) { did("Marked the pattern Dangerous", back) }
            return
        }
        let project = s.projectRoot, was = limits.limits(project: project)
        if let site = f.site, !site.isEmpty {
            limits.blockSite(site, in: project)
            did("Blocked \(site)") { [weak self] in self?.limits.takeBack(site: site, in: project, was: was) }
        } else if let p = blockPlace(f, in: s) {
            limits.blockPlace(p.place, isFolder: p.isFolder, in: project)
            did("Blocked \(AppPlace(place: p.place, isFolder: p.isFolder).title)") { [weak self] in
                self?.limits.takeBack(place: p.place, in: project, was: was)
            }
        }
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
