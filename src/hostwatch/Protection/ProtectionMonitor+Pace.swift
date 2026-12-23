import Foundation

/// Questions at a human pace (ADR 0049). While you're answering, the questions behind wait for you instead of running
/// out under you: a hold the collector keeps goes on and is paused the old way, a paused program stays paused, for
/// `ReactiveEnforcer.longestPause` at most. Three programs you let into one folder offer your developer tools there.
extension ProtectionMonitor {
    /// You answered within this long: you're working through the questions.
    static let stillAnswering: TimeInterval = 30
    /// A collector hold becomes a pause this long before its deadline, so the request reaches it in time.
    static let deferLead: TimeInterval = 1
    /// Programs you let into one folder before Hostwatch offers your developer tools there.
    static let toolsOffer = 3

    func answering(at now: Date) -> Bool {
        lastAnswer.map { now.timeIntervalSince($0) < Self.stillAnswering } ?? false
    }

    /// Whether this question's clock may wait for you. Not in Strict, where a hold you didn't answer is blocked, and
    /// not a copy or link that gives the file a name elsewhere: letting it go would make the copy. Nor a secret:
    /// letting it go opens it.
    func mayWait(_ ask: ProtectionAsk) -> Bool {
        ask.reactive || (mode(ask.area) != .strict && ask.op == .open && !ask.escapes && !Self.isSecret(ask.event))
    }

    /// A file in a sensitive place (SSH keys, credentials, browsers…), or a project's secret (.env, a key).
    nonisolated static func isSecret(_ e: ActivityEvent) -> Bool {
        e.kind == .file && (ProtectionPolicy.label(of: e.signaturePattern) != nil || ProjectTools.isSecret(e.target))
    }

    /// Its clock waits for you right now: the card says so instead of counting down.
    func waitsForYou(_ ask: ProtectionAsk, now: Date = Date()) -> Bool {
        answering(at: now) && mayWait(ask) && now < ask.asked.addingTimeInterval(ReactiveEnforcer.longestPause)
            && (ask.reactive || ask.deferring || mayPause(ask))
    }

    /// When the window's timer looks again: a deadline, or a moment before a collector hold's.
    func nextDue(now: Date = Date()) -> Date? {
        let busy = answering(at: now)
        func soon(_ ask: ProtectionAsk) -> Date? {
            guard !ask.reactive, !ask.deferring else { return nil }
            let t = ask.deadline.addingTimeInterval(-Self.deferLead)
            return t > now ? t : busy && ask.deadline > now ? now : nil      // you started answering: right away
        }
        let asks = prompts.filter { !$0.checking }
        return (asks.map(\.deadline) + asks.compactMap(soon) + repeats.values.joined().compactMap(soon)).min()
    }

    /// The questions due now. While you're answering, each waits for you, else it runs out as before.
    func tick(now: Date = Date()) {
        var changed = false
        for ask in prompts where !ask.checking {
            let soon = ask.reactive || ask.deferring ? ask.deadline : ask.deadline.addingTimeInterval(-Self.deferLead)
            guard soon <= now else { continue }
            if waitsForYou(ask, now: now), keepWaiting(ask.id, now: now) { changed = true; continue }
            if ask.deadline <= now { expire(ask.id) }
        }
        if answering(at: now) {
            for (leader, asks) in repeats {
                for (i, ask) in asks.enumerated() where !ask.reactive && !ask.deferring && ask.deadline.addingTimeInterval(-Self.deferLead) <= now
                    && waitsForYou(ask, now: now) {
                    repeats[leader]?[i].deferring = true
                    deferHold?(ask.id)
                }
            }
        }
        if changed { onPromptsChange?() }
    }

    /// A paused program stays paused a while longer. A hold the collector keeps is let go and reported late, then
    /// paused here (`collectorLate`). False when it can't wait: already let go and no word came back.
    private func keepWaiting(_ id: Int, now: Date) -> Bool {
        guard let i = prompts.firstIndex(where: { $0.id == id }) else { return true }
        if prompts[i].reactive {
            let last = prompts[i].asked.addingTimeInterval(ReactiveEnforcer.longestPause)
            prompts[i].deadline = min(last, now.addingTimeInterval(ReactiveEnforcer.pauseTimeout))
            return prompts[i].deadline > now
        }
        guard !prompts[i].deferring else { return false }
        prompts[i].deferring = true
        deferHold?(id)
        return true
    }

    /// Let go early only what can be paused at once. A terminal, another user's program, or one past
    /// `ReactiveEnforcer.maxPaused` would run on, so it's blocked at its deadline as before. Counts the ones on their
    /// way back from the collector.
    private func mayPause(_ ask: ProtectionAsk) -> Bool {
        let pid = ask.event.pid
        guard engine.couldPause(pid: pid, path: Self.subject(ask.event), launching: ask.area == .launches) else { return false }
        if engine.holds(pid) { return true }
        let coming = Set((prompts + repeats.values.joined()).filter { $0.deferring && !$0.reactive }.map(\.event.pid))
        return coming.contains(pid) || engine.pausedCount + coming.count < ReactiveEnforcer.maxPaused
    }

    /// The collector let it go and it couldn't be paused: it's running, and the log and its finding say so.
    func wentOn(_ ask: ProtectionAsk) {
        var gone = ask
        gone.reactive = true                                     // logged as let go, not as blocked by macOS
        onExpired?(gone)
        record(area: ask.area, event: ask.event,
               decision: .init(verdict: .ask, reason: "it went on before you answered: it couldn't be paused", group: ask.group),
               verdict: .ask, enforced: false)
    }

    /// You stopped a paused program: its other questions are about a program that's gone. Another program waiting on
    /// one of them wasn't stopped, so it takes the question over.
    func stopped(pid: Int, now: Date = Date()) {
        let before = prompts.map(\.id)
        defer { if prompts.map(\.id) != before { onPromptsChange?() } }
        for other in prompts where other.reactive && other.event.pid == pid {
            guard let i = prompts.firstIndex(where: { $0.id == other.id }) else { continue }
            var rest = repeats.removeValue(forKey: other.id) ?? []
            for ask in rest where ask.event.pid == pid && !ask.reactive { answer?(ask.id, false, 0) }
            rest.removeAll { $0.event.pid == pid }
            guard !rest.isEmpty else { prompts.remove(at: i); continue }
            var next = other                                     // the same card: its reason, place and the AI's view
            let first = rest.removeFirst()
            (next.id, next.event, next.reactive, next.deferring) = (first.id, first.event, first.reactive, first.deferring)
            (next.asked, next.deadline, next.checking) = (first.asked, first.deadline, false)
            if first.reactive {
                next.deadline = min(first.asked.addingTimeInterval(ReactiveEnforcer.longestPause),
                                    now.addingTimeInterval(ReactiveEnforcer.pauseTimeout))
            }
            (next.repeats, next.alsoFiles) = (0, [])
            prompts[i] = next
            for ask in rest { join(ask, to: next.id) }
        }
    }

    // MARK: Your developer tools in a project

    /// May count as one of your developer tools: not a shell, an interpreter or a LOLBin (each runs whatever it's
    /// told, CLAUDE.md), not from temp or Downloads, not carrying macOS's downloaded mark.
    nonisolated static func isDeveloperTool(_ program: String, quarantined: (String) -> Bool = ScriptFolders.quarantined) -> Bool {
        program.hasPrefix("/") && !SignatureBuilder.isLolbin(program) && !LaunchKinds.isInterpreter(program)
            && !SignatureBuilder.isDropZone(SignatureBuilder.normalize(program)) && !quarantined(program)
    }

    /// Remembered per program: a card asks on every draw, and the downloaded mark is read from disk.
    func developerTool(_ program: String) -> Bool {
        if let known = developerTools[program] { return known }
        let tool = Self.isDeveloperTool(program)
        developerTools[program] = tool
        return tool
    }

    /// Goes on without a question: a file in a folder you let your developer tools into, opened by one of them. Never a
    /// secret.
    func toolsGoOn(_ area: ProtectionArea, _ e: ActivityEvent, escapes: Bool = false, op: HoldOp = .open) -> Bool {
        guard area == .files, !escapes, op == .open, !Self.isSecret(e), toolFolders.contains(where: { AccessRules.covers($0, e.target) })
        else { return false }
        return developerTool(e.proc)
    }

    func toolsGoOn(_ ask: ProtectionAsk) -> Bool { toolsGoOn(ask.area, ask.event, escapes: ask.escapes, op: ask.op) }

    /// The folder this question offers your developer tools: you let three programs into it this session. The
    /// narrowest, when several cover the file.
    func toolsOffer(_ ask: ProtectionAsk) -> (folder: String, programs: Int)? {
        guard ask.area == .files, !ask.escapes, ask.op == .open, !Self.isSecret(ask.event) else { return nil }
        let folders = folderAllows.filter { $0.value.count >= Self.toolsOffer && !toolFolders.contains($0.key)
            && AccessRules.covers($0.key, ask.event.target) }
        guard let best = folders.max(by: { $0.key.count < $1.key.count }), developerTool(ask.event.proc) else { return nil }
        return (best.key, best.value.count)
    }

    /// Lets your developer tools into the folder until you quit, and answers the waiting questions it covers.
    func allowTools(in folder: String, confirmed: Bool = false) {
        let name = (folder as NSString).lastPathComponent
        if presence.waits("let your developer tools into \(name)", confirmed: confirmed,
                          then: { [weak self] in self?.allowTools(in: folder, confirmed: true) }) { return }
        lastAnswer = Date()
        toolFolders.insert(folder)
        for ask in prompts where toolsGoOn(ask) { respond(ask.id, .allowOnce, confirmed: true) }
    }
}

// MARK: Your projects' own tools, when you turn them on

extension ProtectionMonitor {
    /// The place you protect whose "Your projects' own tools", turned on, would let this through: the question offers
    /// it (ADR 0050). Worked out once, when asked: it reads the disk.
    func projectsOffer(_ ask: ProtectionAsk) -> String? {
        guard ask.area == .files, !ask.escapes, ask.op == .open, let facts = projectFacts,
              let place = customPlaces.filter({ $0.on && $0.covers(ask.event.target) }).max(by: { $0.path.count < $1.path.count }),
              place.isFolder, !place.projects else { return nil }
        var on = place
        on.projects = true
        let writes = ask.event.extra.contains("w") || ask.event.signaturePattern.split(separator: " ").first?.contains("w") == true
        return ProjectTools.expected(program: cardProgram(ask.event.proc), file: ask.event.target, writes: writes,
                                     place: on, facts: facts) != nil ? place.id : nil
    }

    /// Turns on "Your projects' own tools" for the place, and lets go the waiting questions it covers.
    func trustProjects(in placeID: String, confirmed: Bool = false) {
        guard let i = customPlaces.firstIndex(where: { $0.id == placeID }) else { return }
        if presence.waits("let your projects' own tools into \(customPlaces[i].name)", confirmed: confirmed,
                          then: { [weak self] in self?.trustProjects(in: placeID, confirmed: true) }) { return }
        lastAnswer = Date()
        customPlaces[i].projects = true
        for ask in prompts where ask.projectsHere == placeID { respond(ask.id, .allowOnce, confirmed: true) }
    }
}
