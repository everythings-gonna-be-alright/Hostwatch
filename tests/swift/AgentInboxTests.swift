import Foundation
import Testing
@testable import Hostwatch

/// The header's one sentence: what a session is doing, for how long, and whether something needs a look.
@Suite struct AgentInOneSentence {
    let now = Date(timeIntervalSince1970: 10_000)

    func session(ended: Date? = nil, lastWork: Double = 9_990) -> AgentSession {
        var s = AgentSession(id: 1, agent: .claude, started: Date(timeIntervalSince1970: 1_000), ended: ended, lastSeen: now, pids: [1])
        s.lastWork = Date(timeIntervalSince1970: lastWork)
        return s
    }

    func entry(_ kind: TranscriptEntry.Kind, _ ts: Double, ends: Bool = false, sidechain: Bool = false) -> TranscriptEntry {
        var e = TranscriptEntry(id: "\(ts)", kind: kind, ts: ts)
        e.endsTurn = ends
        e.sidechain = sidechain
        return e
    }

    func said(_ s: AgentSession, _ entries: [TranscriptEntry] = [], look: Int = 0) -> String {
        AgentBrief.sentence(AgentBrief.doing(s, turn: AgentBrief.turn(entries), now: now), look: look, now: now)
    }

    @Test func workingCountsFromYourPrompt() {
        let entries = [entry(.prompt, 9_280), entry(.tool, 9_300)]
        #expect(said(session(), entries, look: 2) == "Working for 12 min. 2 things need a look.")
        // It may think for minutes without a command: the transcript wins over its last one.
        #expect(said(session(lastWork: 9_300), entries) == "Working for 12 min. Nothing unusual.")
    }

    @Test func aFinishedTurnSaysHowLongItTookAndHowLongItWaits() {
        let entries = [entry(.prompt, 8_980), entry(.said, 9_820, ends: true)]
        #expect(said(session(), entries, look: 1) == "Done in 14 min, waiting for you for 3 min. 1 thing needs a look.")
    }

    /// A subagent's prompt isn't yours.
    @Test func aSubagentDoesntRestartTheClock() {
        #expect(AgentBrief.turn([entry(.prompt, 100), entry(.tool, 200), entry(.prompt, 300, sidechain: true)])
                == .init(start: Date(timeIntervalSince1970: 100)))
    }

    @Test func withoutATranscriptItsLastWorkTells() {
        #expect(said(session()) == "Working. Nothing unusual.")
        #expect(said(session(lastWork: 9_700)) == "Idle for 5 min. Nothing unusual.")
    }

    @Test func pausedAndEndedComeFirst() {
        let entries = [entry(.prompt, 9_280)]
        let turn = AgentBrief.turn(entries), s = session()
        #expect(AgentBrief.doing(s, turn: turn, pausedSince: Date(timeIntervalSince1970: 9_940), now: now) == .paused(since: Date(timeIntervalSince1970: 9_940)))
        let end = Date(timeIntervalSince1970: 3_400)
        #expect(AgentBrief.doing(session(ended: end), turn: turn, pausedSince: end, now: now) == .ended(at: end, after: 2_400))
        #expect(AgentBrief.doing(s, turn: turn, traveling: true, now: now) == .recorded(from: s.started, to: s.lastSeen))
    }
}

@Suite struct AgentsInTheMenuBar {
    @Test func theyShowOnlyWhenYouTurnThemOn() throws {
        let name = "agents-in-menu-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(!AgentsInMenuBar.isOn(defaults))
        defaults.set(true, forKey: AgentsInMenuBar.key)
        #expect(AgentsInMenuBar.isOn(defaults))
    }
}

/// Needs a Look as an inbox: the keys, and taking things back.
@MainActor @Suite struct NeedsALookInbox {
    @Test func theArrowsStopAtBothEnds() {
        let ids = ["a", "b", "c"]
        #expect(AgentLook.step(nil, by: 1, in: ids) == "a" && AgentLook.step(nil, by: -1, in: ids) == "c")
        #expect(AgentLook.step("a", by: 1, in: ids) == "b" && AgentLook.step("a", by: -1, in: ids) == "a")
        #expect(AgentLook.step("c", by: 1, in: ids) == "c" && AgentLook.step("gone", by: 1, in: ids) == "a")
        // The review card: the one you moved to, else the most serious, and the first again once yours is answered.
        #expect(AgentLook.current(nil, in: ids) == "a" && AgentLook.current("b", in: ids) == "b")
        #expect(AgentLook.current("gone", in: ids) == "a" && AgentLook.current("a", in: []) == nil)
        #expect(AgentLook.step("a", by: 1, in: []) == nil)
    }

    @Test func aRowThatLeavesHandsItsSelectionOn() {
        #expect(AgentLook.after("a", in: ["a", "b"]) == "b" && AgentLook.after("b", in: ["a", "b"]) == "a")
        #expect(AgentLook.after("a", in: ["a"]) == nil)
    }

    /// The header's fold frees room: on a short page that would bring the top back and open it again.
    @Test func theHeaderFoldsOnceAndNotOnAShortPage() {
        #expect(AgentLook.compact(false, offset: 60, hidden: 2_000) && !AgentLook.compact(false, offset: 60, hidden: 200))
        #expect(!AgentLook.compact(false, offset: 30, hidden: 2_000) && AgentLook.compact(true, offset: 30, hidden: 2_000))
        #expect(!AgentLook.compact(true, offset: 0, hidden: 2_000))
    }

    // MARK: Undo

    let project = "\(home)/Documents/app"
    let claude = "\(home)/.local/share/claude/versions/2.1.316"
    let node = "/opt/homebrew/bin/node"

    /// Two sessions of one project, each with the same finding.
    func desk() throws -> (AgentDesk, UndoManager) {
        _ = TestEnv.ready
        let s = AgentSessions(fileURL: nil)
        s.isAlive = { _ in true }
        s.workingDirectory = { [project] _ in project }
        for pid in [100, 200] {
            s.observe(exec(claude, pid: pid, ppid: 50, parent: "/bin/zsh", args: "claude"))
            s.observe(exec(node, pid: pid + 1, ppid: pid, parent: claude, args: "node x.js"))
            var e = file(node, pid: pid + 1, "r", "\(home)/.ssh/id_ed25519")
            e.ts = 100
            s.look(e)
        }
        let desk = AgentDesk(sessions: s, stories: StoryEngine(persistent: false), limits: AgentLimitsStore(fileURL: nil))
        let undo = UndoManager()
        desk.undo.manager = { undo }
        return (desk, undo)
    }

    @Test func undoPutsAFineBackOnEveryListItWasOn() throws {
        let (desk, undo) = try desk()
        let session = try #require(desk.sessions.session(100)), f = try #require(session.findings?.first)
        desk.fine(f, in: session)
        #expect(desk.sessions.session(200)?.warnings == 0 && desk.undo.offered?.words == "Marked fine")
        #expect(undo.undoActionName == "Fine")
        undo.undo()
        #expect(desk.sessions.session(100)?.findings == [f] && desk.sessions.session(200)?.warnings == 1)
        #expect(!desk.sessions.fine.has(f.id, project: session.projectRoot) && desk.undo.offered == nil)
    }

    /// The button takes back its own act, and ⌘Z then doesn't do it a second time.
    @Test func theButtonAndTheKeyTakeBackOnce() throws {
        let (desk, undo) = try desk()
        let session = try #require(desk.sessions.session(100)), f = try #require(session.findings?.first)
        desk.fine(f, in: session)
        desk.undo.takeBack(try #require(desk.undo.offered))
        undo.undo()
        #expect(desk.sessions.session(100)?.findings == [f])
    }

    @Test func undoingABlockKeepsWhatElseYouLimited() throws {
        let (desk, _) = try desk()
        let session = try #require(desk.sessions.session(100)), f = try #require(session.findings?.first), root = session.projectRoot
        desk.limits.edit(root) { $0.sites = ["example.com"]; $0.onlySites = true }
        desk.block(f, in: session)
        #expect(desk.isBlocked(f, in: session))
        desk.limits.blockSite("tracker.example", in: root)
        desk.undo.takeBack(try #require(desk.undo.offered))
        let l = desk.limits.limits(project: root)
        #expect(l.places.isEmpty && l.onlySites && l.sites == ["example.com"] && l.blockedSites == ["tracker.example"])
    }

    /// Unblocking a site that was on your allowed list puts it back there.
    @Test func aBlockedSiteReturnsToWhereItWas() {
        let limits = AgentLimitsStore(fileURL: nil)
        limits.edit(project) { $0.onlySites = true; $0.sites = ["example.com"]; $0.on = false }
        let was = limits.limits(project: project)
        limits.blockSite("example.com", in: project)
        limits.takeBack(site: "example.com", in: project, was: was)
        #expect(limits.limits(project: project) == was)
    }

    @Test func aPatternGoesBackToWhoDecidedItBefore() throws {
        let store = SignatureStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("undo-\(UUID())"))
        _ = store.observe(exec(node, pid: 5, ppid: 1, parent: "/bin/zsh", args: "node x.js"))
        let key = try #require(store.entriesByKey.keys.first)
        store.set(.safe, keys: [key], source: "claude", note: "a build step")
        let was = try #require(store.entry(key))
        store.set(.dangerous, keys: [key], note: "blocked in Agents")
        store.takeBack(to: was, from: .dangerous, note: "taken back in Agents")
        let now = try #require(store.entry(key))
        #expect(now.status == .safe && now.source == "claude" && now.note == "a build step")
        // Decided again since: that decision stands.
        store.set(.suspicious, keys: [key])
        store.takeBack(to: was, from: .dangerous, note: "")
        #expect(store.entry(key)?.status == .suspicious)
    }
}

/// What you picked stays picked from view to view.
@MainActor @Suite struct OnePickInEveryView {
    let t0 = 1_800_000_000.0

    private func e(_ kind: EventKind, pid: Int, ppid: Int = 200, target: String = "", args: String = "", extra: String = "r", host: String = "", at: Double) -> ActivityEvent {
        var ev = ActivityEvent(kind: kind, time: "", pid: pid, ppid: ppid, name: "swift", proc: "/usr/bin/swift", target: target, extra: extra,
                               parent: "", host: host, args: args)
        ev.ts = at
        return ev
    }

    @Test func aCallFindsItsBoxAndABoxItsCall() throws {
        let run = e(.exec, pid: 200, ppid: 100, args: "/usr/bin/swift build", at: t0)
        let write = e(.file, pid: 201, target: "/repo/.build/a.o", extra: "w", at: t0 + 2)
        let site = e(.net, pid: 200, ppid: 100, target: "140.82.112.3:443", host: "api.github.com", at: t0 + 3)
        let child = e(.exec, pid: 201, args: "/x/swift-frontend -c", at: t0 + 1)
        let g = AgentGraph.build(AgentActivity.tree([run, child, write, site], agentPid: 100, mode: .process))
        let command = try #require(g.commands.first?.id)
        #expect(g.box(of: run) == command && g.box(of: child) == command)
        #expect(g.box(of: write) == "f|/repo/.build" && g.box(of: site) == "n|github.com")
        #expect(g.event(of: "f|/repo/.build")?.id == write.id && g.event(of: AgentGraph.agentID) == nil)
        // A folder pushed off the screen by newer ones: the command that wrote there.
        #expect(g.box(of: e(.file, pid: 201, target: "/elsewhere/b", at: t0)) == command)
        let lanes = AgentTimeline.build([run, child, write, site], agentPid: 100)
        #expect(AgentTimeline.lane(of: write, in: lanes) == lanes.first?.title)
    }

    @Test func theTimelineMovesOnlyWhenThePickIsOutOfView() {
        func edge(_ ts: Double, _ edge: Double? = nil, _ range: AgentTimeline.Range = .five) -> Double? {
            AgentTimeline.edge(for: ts, range: range, sessionStart: t0, end: t0 + 7_200, edge: edge)
        }
        #expect(edge(t0 + 7_100) == nil && edge(t0 + 3_000) == t0 + 3_060)
        #expect(edge(t0 + 2_000, t0 + 2_100) == t0 + 2_100 && edge(t0 + 10, nil, .session) == nil)
    }

    /// A button that names its own place in the trace wins over an older pick, once.
    @Test func aPlaceOfItsOwnWinsOnce() {
        let state = AgentsState()
        state.view = .graph
        let seen = [e(.exec, pid: 1, at: t0), e(.exec, pid: 2, at: t0 + 1)]
        state.show(inTrace: seen)
        #expect(state.view == .trace && state.pinned?.id == seen[1].id)
        #expect(state.takePlaced() && !state.takePlaced())
        state.show(inTrace: seen)                                   // already there: nothing to hold back later
        #expect(!state.takePlaced())
    }
}
