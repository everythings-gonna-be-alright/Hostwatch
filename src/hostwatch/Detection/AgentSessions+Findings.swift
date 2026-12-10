import Foundation

// What in each session needs a look: kept on the session, so the count and the list agree and neither shrinks when
// the events list lets old events go.

extension AgentSessions {
    /// An event of a session, judged after protection and the threat lists had their say.
    func look(_ e: ActivityEvent) {
        guard let id = e.session > 0 ? e.session : session(of: e)?.id, let s = session(id),
              let f = AgentFindings.of(e, project: s.cwd), !fine.has(f.id, project: s.projectRoot) else { return }
        edit(s.id) { AgentFindings.add(f, to: &$0.findings.orEmpty) }
    }

    /// What the session did before says about this event (`AgentChain`).
    func chain(_ e: ActivityEvent) -> AgentChain.Mark? {
        guard let id = e.session > 0 ? e.session : session(of: e)?.id, let s = session(id) else { return nil }
        return chains[s.id, default: AgentChain(agents: Set([s.id] + (s.formerIDs ?? [])))].learn(e)
    }

    /// The open stories a session's processes are in. A story goes from the count when you decide about it.
    func learn(stories: [Story]) {
        let open = stories.filter { $0.fired && !$0.dismissed }
        for s in store {
            let mine = open.filter { Self.involves($0, s) }.map(\.id)
            if mine != s.storyIDs ?? [] { edit(s.id) { $0.storyIDs = mine.isEmpty ? nil : mine } }
        }
    }

    /// A story is a session's when one of its steps was made by the session's processes while it ran (pids come back).
    nonisolated static func involves(_ story: Story, _ s: AgentSession) -> Bool {
        let from = s.started.addingTimeInterval(-60), to = (s.ended ?? .distantFuture).addingTimeInterval(60)
        return story.steps.contains { s.pids.contains($0.pid) && $0.date >= from && $0.date <= to }
    }

    /// You called this fine in the session's project: gone from every session there, now and later. Returns what each
    /// session's list held, to take it back.
    @discardableResult
    func markFine(_ f: AgentFinding, in s: AgentSession) -> [Int: AgentFinding] {
        var held: [Int: AgentFinding] = [:]
        for other in store where other.id == s.id || !s.projectRoot.isEmpty && other.projectRoot == s.projectRoot {
            held[other.id] = other.findings?.first { $0.id == f.id }
            edit(other.id) { $0.findings?.removeAll { $0.id == f.id } }
        }
        guard !s.projectRoot.isEmpty else { return held }
        fine.mark(f.id, project: s.projectRoot)
        saveFine()
        return held
    }

    /// Undo: it counts again, and is back on the lists it was on.
    func takeBackFine(_ id: String, project: String, held: [Int: AgentFinding]) {
        if !project.isEmpty { fine.unmark(id, project: project); saveFine() }
        for (session, f) in held { edit(session) { AgentFindings.add(f, to: &$0.findings.orEmpty) } }
    }

    /// Everything called fine in a project counts again from now on.
    func forgetFine(project: String) { fine.forget(project); saveFine() }

    nonisolated static let fineFile = "agent-fine.json"

    nonisolated static func readFine(_ url: URL?) -> AgentFineList {
        guard let url, let data = Vault.shared.read(url) else { return AgentFineList() }
        return (try? JSONDecoder().decode(AgentFineList.self, from: data)) ?? AgentFineList()
    }

    private func saveFine() {
        guard let url = fineURL else { return }
        let list = fine
        DiskWriter.write(sync: false) {
            if let data = try? JSONEncoder().encode(list) { try? Vault.shared.write(data, to: url) }
        }
    }
}

extension Optional where Wrapped: RangeReplaceableCollection {
    /// The collection, an empty one when there is none, written back on change.
    var orEmpty: Wrapped {
        get { self ?? Wrapped() }
        set { self = newValue }
    }
}
