import AppKit
import Combine

/// The assistant's side of the app: what it can open, the cards it can offer, and what you're looking at. Nothing
/// here changes a setting or a decision, and nothing may be added that does (ADR 0035). `+Workload` marks and `+Quit` ends processes, after you.
extension AppDelegate {
    func wireAssistant() {
        assistant.open = { [weak self] in self?.openForAssistant($0) }
        assistant.watchProcess = { [weak self] pid, seconds, progress in
            await self?.watchForChat(pid: pid, seconds: seconds, progress: progress) ?? .init(problem: "Hostwatch is closing.")
        }
        assistant.card = { [weak self] in self?.assistantCard($0) }
        assistant.scene = { [weak self] in self?.assistantScene() ?? "" }
        assistant.page = { [weak self] in self?.assistantPage() ?? .events }
        assistant.select = { [weak self] in self?.selectForAssistant($0, $1) }
        wireWorkload()
        wireQuit()
        wireNoise()
        // Off takes its menu item along, and with it ⌥⌘A (a hidden item's shortcut does nothing).
        assistantSwitch = assistant.settings.$enabled.sink { [weak self] on in
            self?.assistantMenuItem.isHidden = !on
            self?.fullAssistantMenuItem.isHidden = !on
            if !on { self?.assistant.panel.shown = false }
        }
        // ⌥⌘S only while both the assistant and voice are on (Settings ▸ AI), in a build with the helper.
        let helper = VoiceInput.helper() != nil
        voiceSwitch = assistant.settings.$enabled.combineLatest(assistant.voice.settings.$enabled).sink { [weak self] on, voice in
            self?.speakMenuItem.isHidden = !(on && voice && helper)
        }
        // Never listening with nothing on screen that says so.
        let center = NotificationCenter.default
        let gone = Publishers.Merge(center.publisher(for: NSWindow.willCloseNotification), center.publisher(for: NSWindow.didMiniaturizeNotification))
            .filter { [weak self] n in MainActor.assumeIsolated { (n.object as? NSWindow) === self?.activityWindow } }.map { _ in }
        let hidden = assistant.panel.$shown.combineLatest(assistant.settings.$bar).filter { !$0 && !$1 }.map { _ in }
        voiceStops = gone.merge(with: hidden).sink { [weak self] in self?.assistant.voice.cancel() }
        // Going to a page, by a tab, a menu, a search or the assistant itself, shows that page. Said again counts too.
        assistantGivesWay = Publishers.Merge3(model.$windowTab.dropFirst().map { _ in }, model.$searchText.dropFirst().filter { !$0.isEmpty }.map { _ in },
                                              signatures.$search.dropFirst().filter { !$0.isEmpty }.map { _ in })
            .sink { [weak self] in self?.assistant.panel.giveWay() }
    }

    /// View ▸ Assistant (⌥⌘A).
    @objc func toggleAssistant() {
        guard assistant.settings.enabled else { return }
        let panel = assistant.panel
        if panel.shown, activityWindow?.isKeyWindow == true { panel.shown = false; return }
        openActivityWindow(fullScreen: false)
        panel.shown = true
        panel.peek = false
        panel.focus += 1
    }

    /// View ▸ Assistant in Full Window (⇧⌥⌘A): the whole window, or back to the side.
    @objc func toggleFullAssistant() {
        guard assistant.settings.enabled else { return }
        let panel = assistant.panel
        let back = panel.shown && panel.full && activityWindow?.isKeyWindow == true
        openActivityWindow(fullScreen: false)
        panel.show(full: !back)
    }

    /// View ▸ Speak to Assistant (⌥⌘S): listens, or stops and keeps the words.
    @objc func speakToAssistant() {
        guard assistant.settings.enabled, assistant.voice.available else { return }
        openActivityWindow(fullScreen: false)
        if !assistant.settings.bar, !assistant.panel.shown { assistant.panel.shown = true }
        assistant.speak()
    }

    /// The menu bar's Ask Hostwatch…: always opens, never closes.
    @objc func askHostwatch() {
        openActivityWindow(fullScreen: false)
        assistant.panel.shown = true
        assistant.panel.peek = false
        assistant.panel.focus += 1
    }

    /// Shows a page and says its name, nil when there is no such thing.
    func openForAssistant(_ target: AssistantTarget) -> String? {
        switch target {
        case .place(let place, let search): return openPlace(place, search: search)
        case .story(let id):
            guard let story = assistantStory(id) else { return nil }
            openStoryDetails(story)
            return "the story \(story.title)"
        case .domain(let domain):
            guard domains.records[domain] != nil else { return nil }
            openDomainDetails(domain)
            return domain
        case .agent(let pid):
            guard let s = sessions.session(pid) else { return nil }
            openAgent(s.id)
            return "the session \(s.topic)"
        case .process(let pid):
            return openPlace(.events, search: String(pid)).map { "\($0) of process \(pid)" }
        case .highlight(let what):
            return highlight(what)
        case .moment(let date):
            showInTimeline(date)
            return "Time Travel at \(date.formatted(date: .abbreviated, time: .standard))"
        case .watch(let pid, let seconds):
            let path = ProcessList.path(pid)
            guard !path.isEmpty else { return nil }
            let name = (path as NSString).lastPathComponent
            openWatch(for: ActivityEvent(kind: .exec, time: "", pid: pid, ppid: ProcessList.parent(pid), name: name, proc: path, target: path,
                                         extra: "", parent: ""), seconds: Double(seconds))
            return "Watch Closely on \(name) (\(pid)) for \(seconds) s. Its window draws the map when the recording ends"
        }
    }

    func openPlace(_ place: AssistantPlace, search: String) -> String? {
        let pane: SettingsPane? = switch place {
        case .settings: .general
        case .settingsNotifications: .notifications
        case .settingsHUD: .hud
        case .settingsDetection: .detection
        case .settingsAI: .ai
        case .settingsHistory: .history
        default: nil
        }
        if let pane { openSettings(pane); return place.title }
        if place == .composer { openComposer(); return place.title }
        let page: RulesSegment? = switch place {
        case .patterns: .allPatterns
        case .needsYou: .needsYou
        case .rules: .rules
        case .decided: .decided
        case .protection: .protectionOverview
        case .protectedFiles: .protectedFiles
        case .firewall: .firewall
        case .found: .protectionFound
        case .packages: .packages
        case .decisionLog: .decisionLog
        default: nil
        }
        openActivityWindow(fullScreen: false)
        if let page {
            rulesTab.open(page)
            model.windowTab = page.windowTab
            if place == .patterns { signatures.scope = nil; signatures.search = search }
            return place.title
        }
        model.windowTab = switch place { case .stories: 2; case .network: 3; default: 0 }
        if model.windowTab == 0 {
            running.agentsShowing = place == .agents
            running.showing = place == .runningNow
        }
        model.searchText = search
        return place.title
    }

    func assistantStory(_ id: String) -> Story? {
        stories.stories.first { $0.id.uuidString.lowercased().hasPrefix(id) }
    }

    /// A card's words are Hostwatch's, from its own records, never the model's.
    func assistantCard(_ target: AssistantTarget) -> Assistant.Card? {
        switch target {
        case .place(let place, _):
            return .init(target: target, title: place.title, detail: "Open this page", symbol: "macwindow")
        case .story(let id):
            guard let s = assistantStory(id) else { return nil }
            return .init(target: target, title: s.title, detail: "\(s.severity.title) story · \(s.summary)",
                         symbol: "point.3.connected.trianglepath.dotted")
        case .domain(let domain):
            guard let r = domains.records[domain] else { return nil }
            let programs = r.programs.prefix(2).joined(separator: ", ")
            return .init(target: target, title: r.domain, detail: programs.isEmpty ? "Domain" : "Reached by \(programs)", symbol: "network")
        case .agent(let pid):
            guard let s = sessions.session(pid) else { return nil }
            return .init(target: target, title: s.topic, detail: "\(s.agent.short) session", symbol: "terminal")
        case .process(let pid):
            let name = model.history.first { $0.pid == pid }?.name ?? (ProcessList.path(pid) as NSString).lastPathComponent
            guard !name.isEmpty else { return nil }
            return .init(target: target, title: name, detail: "Events of process \(pid)", symbol: "gearshape.2")
        case .highlight:
            return nil
        case .moment(let date):
            return .init(target: target, title: date.formatted(date: .abbreviated, time: .standard), detail: "Open Time Travel here", symbol: "clock.arrow.circlepath")
        case .watch(let pid, _):
            let name = (ProcessList.path(pid) as NSString).lastPathComponent
            guard !name.isEmpty else { return nil }
            return .init(target: target, title: name, detail: "Watch Closely", symbol: "binoculars")
        }
    }

    /// The page on screen and the rows selected in it, so "is this dangerous?" has a this.
    /// The page the window shows, as the assistant names pages.
    private func assistantPage() -> AssistantPlace {
        switch model.windowTab {
        case 1: .patterns
        case 2: .stories
        case 3: .network
        case 4: .protection
        default: running.agentsShowing ? .agents : running.showing ? .runningNow : .events
        }
    }

    /// "Select curl": what is named lights up on its page, found by Hostwatch in its own records. A button or setting
    /// named by its title lights up wherever it is.
    func selectForAssistant(_ place: AssistantPlace, _ text: String) -> String? {
        let q = text.lowercased()
        let bare = q.split(separator: " ").filter { !["button", "switch", "setting", "toggle"].contains($0) }.joined(separator: " ")
        if let element = AssistantElement.allCases.first(where: { $0.title.lowercased() == bare }) { return highlight(.element(element)) }
        let most = AssistantHighlight.most
        switch place {
        case .events, .runningNow:
            let shown = running.rows.flatMap { [$0] + ($0.children ?? []) }.map(\.info)
            let pids = shown.isEmpty ? KernelProcess.all().filter { $0.name.lowercased().contains(q) }.map { Int($0.pid) }
                : shown.filter { $0.name.lowercased().contains(q) }.map(\.pid)
            return highlight(.processes(Array(Set(pids)).sorted().prefix(most).map { $0 }, by: ""))
        case .patterns, .needsYou, .rules, .decided:
            return highlight(.patterns(search: text))
        case .network:
            return highlight(.domains(domains.records.keys.filter { $0.contains(q) }.sorted().prefix(most).map { $0 }))
        case .stories:
            return highlight(.stories(stories.stories.filter { $0.title.lowercased().contains(q) }.prefix(most).map { $0.id.uuidString.lowercased() }))
        case .agents:
            return highlight(.agents(sessions.sessions.filter { "\($0.topic) \($0.name)".lowercased().contains(q) }.prefix(most).map(\.id)))
        default:
            return nil
        }
    }

    private func assistantScene() -> String {
        guard activityWindow?.isVisible == true else { return "" }
        let page = switch model.windowTab {
        case 1: "Patterns"
        case 2: "Stories"
        case 3: "Network"
        case 4: "Protection"
        default: running.agentsShowing ? "Events ▸ Agents" : running.showing ? "Events ▸ Running Now" : "Events"
        }
        guard model.windowTab == 0, !running.agentsShowing, !running.showing, !selectedEvents.isEmpty else { return "The window shows \(page)." }
        let rows = selectedEvents.prefix(3).map { "\($0.time) \($0.kind.rawValue) \($0.name) (pid \($0.pid)) \($0.fullDetail.prefix(300))" }
        return "The window shows \(page) with \(selectedEvents.count) selected.\n"
            + Assistant.framed("selection", rows.joined(separator: "\n"), limit: 1_200)
    }
}

extension AppDelegate {
    /// Watch Closely for the chat: the same recording as the window, without it. Waits until the recording ends,
    /// saying how far it is, and gives back the profile and its map.
    func watchForChat(pid: Int, seconds: Int, progress: @escaping @MainActor (String) -> Void) async -> Assistant.WatchOutcome {
        let path = ProcessList.path(pid)
        guard !path.isEmpty else { return .init(problem: "Process \(pid) isn't running. Find it again first.") }
        let name = (path as NSString).lastPathComponent
        let session = WatchSession(pid: pid, name: name, path: path, seconds: Double(seconds))
        session.send = AppPaths.isDemo ? { _ in true } : { [weak self] watch in self?.model.sendWatch(watch) ?? false }
        session.requestProcesses = { [weak self] in self?.model.requestProcesses() ?? false }
        chatWatches[session.id] = session
        defer { chatWatches[session.id] = nil }
        session.start()
        while session.isRecording {
            if Task.isCancelled { session.stop() }
            let done = Int(session.profile?.seconds ?? 0)
            progress("Watching \(name) closely · \(done) of \(seconds) s")
            try? await Task.sleep(for: .seconds(1))
        }
        if case .failed(let why) = session.state { return .init(problem: why) }
        return .init(profile: session.profile, map: session.map)
    }
}

