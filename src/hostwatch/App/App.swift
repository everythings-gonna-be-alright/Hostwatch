import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation, NSWindowDelegate {
    let signatures = SignatureStore()
    /// The Full Disk Access setup window (one at a time); it notices the grant by itself.
    var accessWindow: NSWindow?
    let stories = StoryEngine()
    /// Devices next to this Mac, who tried to reach it, listeners and routes: the Network tab's map.
    let networkMap = NetworkMapStore()
    /// Names and models devices on your network announce (Bonjour), for the map.
    let bonjour = BonjourDevices()
    let domains = DomainRegistry()
    let networkState = NetworkViewState()
    let rulesTab = RulesTabState()
    /// Processes Hostwatch saw start that still run heavy (CPU or memory).
    let vitals = ProcessVitals()
    let running = RunningProcesses()
    let heavyStrip = HeavyStripState()
    /// Threat lists and exploited macOS vulnerabilities (downloaded daily, matched locally).
    let intel = ThreatIntel()
    /// Malicious packages in your projects' lockfiles (ADR 0024).
    let packages = PackageGuard()
    /// Claude Code's actions, checked before they run (a PreToolUse hook asks this app).
    let claudeGuard = ClaudeGuard()
    var guardPanel: NSPanel?
    /// Firewall rules; Watch mode lists what they would block (nothing is blocked yet).
    let firewall = FirewallMonitor()
    /// Notifications for what must not go unnoticed: the collector or the network filter stopping by itself.
    let criticalAlerts = CriticalAlerts()
    /// Keeps the menu bar's red dot following `criticalAlerts.active`.
    var alertDot: AnyCancellable?
    /// Checks the collector the moment the connection drops, not at the next tick.
    var collectorWatch: AnyCancellable?
    /// Launch and file protection: Watch rehearses on the live feed, Ask and Strict need Endpoint Security.
    let protection = ProtectionMonitor()
    /// The welcome guide's window, while it's open.
    var welcomeWindow: NSWindow?
    /// A fresh install (nothing learned yet), noted at launch: the welcome guide shows once then.
    var firstRun = false
    /// "Checking … with AI": shown while the AI looks at a paused launch or file access.
    let aiNotices = AICheckNotices()
    /// The firewall's questions, in one window however many wait.
    lazy var firewallQuestions = FirewallQuestionsPanel(questions: FirewallQuestions(firewall: firewall))
    /// Launch and file questions, the same way.
    /// Every decision you made, with its time (Protection ▸ Decision Log).
    lazy var decisions = DecisionLog(fileURL: AppPaths.support.appendingPathComponent("decisions.jsonl"))
    lazy var protectionQuestions = ProtectionQuestionsPanel(questions: ProtectionQuestions(
        protection: protection, chain: { [unowned self] e in self.launchChainReport(for: e) }))   // the delegate lives as long as the app
    /// Asked once a launch whether to use this copy's collector (AppDelegate+CollectorCopy).
    var collectorCopyAsked = false
    /// When this copy's collector last said hello (a silent one is from before 0.19).
    var collectorHelloAt: Date?
    let sheets = WindowSheetState()
    let sessions = AgentSessions()
    /// What you can do with a session from Events ▸ Agents: pause, stop, what is fine, its project's limits.
    lazy var agentDesk = AgentDesk(sessions: sessions, stories: stories)
    /// Project Limits windows, by project folder, and when a limit was last notified.
    var limitWindows: [String: NSWindow] = [:]
    var limitNotified: [String: Date] = [:]
    lazy var model = HUDModel(signatures: signatures, stories: stories, domains: domains, sessions: sessions)
    lazy var classifier = PatternClassifier(store: signatures)
    lazy var ruleBook = RuleBook(store: signatures)
    let collector = Collector()
    let history = HistoryRecorder()
    let updates = UpdateChecker()
    let notices = NoticeChecker()
    lazy var metrics = MetricsStore(directory: { [history] in history.directory })
    lazy var processRecorder = ProcessRecorder(directory: { [history] in history.directory })
    lazy var travel = TimeTravel(history: history, stories: stories, domains: domains, metrics: metrics)
    var panel: NSPanel?
    /// Whether the overlay is ordered in: while it is out, its view is not built and follows no data.
    let overlayPresence = OverlayPresence()
    var statusItem: NSStatusItem?
    lazy var settings = SettingsWindowController(context: SettingsContext(
        model: model, collector: collector, history: history, domains: domains, stories: stories,
        signatures: signatures, classifier: classifier, updates: updates, notices: notices,
        baseline: baseline, intel: intel, claudeGuard: claudeGuard, firewall: firewall, criticalAlerts: criticalAlerts, openBaseline: { [weak self] in self?.openBaselineReport() },
        showNetwork: { [weak self] in self?.openDomains() },
        toggleCollector: { [weak self] in self?.toggleCollector() },
        resetOverlayFrame: { [weak self] in self?.resetOverlayFrame() },
        customHistorySize: { [weak self] in self?.customHistorySize() },
        changeHistoryLocation: { [weak self] in self?.changeHistoryLocation() },
        clearHistory: { [weak self] in self?.clearHistory() },
        reset: { [weak self] plan in
            PresenceCheck.then("reset Hostwatch") { [weak self] in
                guard let self else { return }
                Reset.run(plan, collector: self.collector, model: self.model, historyDir: self.history.directory)
            }
        }))
    var activityWindow: NSWindow?
    var cancellables = Set<AnyCancellable>()
    var activityFullScreen = false
    /// The main window is on its way into the Dock: visibility changes wait until the animation is over.
    var activityMiniaturizing = false
    /// In the Dock, or on its way back: visibility waits for windowDidDeminiaturize.
    var activityInDock = false
    var hotKey: GlobalHotKey?
    var terminating = false
    var terminateReplied = false

    lazy var actions = HUDActions(
        openFullScreen: { [weak self] in self?.openActivityWindow(fullScreen: true) },
        openWindow: { [weak self] in self?.openActivityWindow(fullScreen: false) },
        openExclusions: { [weak self] in self?.openProtectionOverview() },
        toggleCollector: { [weak self] in self?.toggleCollector() },
        quit: { NSApp.terminate(nil) },
        askAI: { [weak self] event in self?.openAskAI(for: event) },
        openComposer: { [weak self] in self?.openComposer() },
        quickAsk: { [weak self] event in self?.openQuickAsk(for: event) },
        askStory: { [weak self] story in self?.openAskAI(for: story) },
        askAgent: { [weak self] session, events, said in self?.openAskAI(forAgent: session, events: events, said: said) },
        openStories: { [weak self] in self?.openStories() },
        openSettings: { [weak self] in self?.openSettings(nil) },
        exclude: { [weak self] pattern in self?.model.addExclusion(pattern) },
        showInTimeline: { [weak self] date in self?.showInTimeline(date) },
        showStoryInTimeline: { [weak self] story in self?.showInTimeline(story) },
        openBaseline: { [weak self] in self?.openBaselineReport() },
        openDomain: { [weak self] domain in self?.openDomainDetails(domain) },
        openFirewallSettings: { [weak self] in self?.openFirewallPane() },
        watch: { [weak self] event in self?.openWatch(for: event) },
        showSpawn: { [weak self] pid, start in self?.showSpawn(pid: pid, start: start) },
        openStory: { [weak self] story in self?.openStoryDetails(story) },
        showLaunchChain: { [weak self] event in self?.showLaunchChain(for: event) },
        launchChain: { [weak self] event in self?.launchChainReport(for: event) }
    )
    var askWindows: [NSWindow] = []
    /// The double-click's quick answer: one at a time, the next double-click takes its place.
    var quickAsk: (window: NSWindow, analysis: AIAnalysis)?
    /// The chat beside the main window's pages.
    let composer = PatternComposer()
    lazy var assistant = Assistant(composer: composer)
    var composerWindow: NSWindow?
    var assistantSwitch: AnyCancellable?, assistantGivesWay: AnyCancellable?, voiceStops: AnyCancellable?, voiceSwitch: AnyCancellable?
    lazy var assistantMenuItem = item("Assistant", #selector(toggleAssistant), key: "a", modifiers: [.command, .option])
    lazy var speakMenuItem = item("Speak to Assistant", #selector(speakToAssistant), key: "s", modifiers: [.command, .option])
    lazy var fullAssistantMenuItem = item("Assistant in Full Window", #selector(toggleFullAssistant), key: "a", modifiers: [.command, .option, .shift])
    /// Watch Closely windows, by session id.
    var watches: [String: (session: WatchSession, window: NSWindow)] = [:]
    /// Watches the assistant runs in the chat, without a window.
    var chatWatches: [String: WatchSession] = [:]
    /// Learns this Mac's normal behaviour in waves after the first launch (a fresh pattern store).
    lazy var baseline = BaselineLearner(store: signatures, classifier: classifier,
                                                freshInstall: signatures.total == 0)

    /// Opening the app again (Finder, Dock, Spotlight) shows the activity window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { openActivityWindow(fullScreen: false) }
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Vault.shared.isLocked {
            let alert = NSAlert()
            alert.messageText = "Hostwatch can't open its data"
            alert.informativeText = Vault.shared.problem ?? ""
            alert.addButton(withTitle: "Quit")
            alert.runModal()
            exit(1)
        }
        NSApp.setActivationPolicy(.accessory)
        firstRun = signatures.total == 0
        collector.onNeedsFullDiskAccess = { [weak self] in self?.showFullDiskAccessAlert(afterFailure: true) }
        setUpPanel()
        setUpStatusItem()
        // ⌃⌥⌘H toggles the HUD from anywhere (Carbon hot keys need no Accessibility permission).
        hotKey = GlobalHotKey(keyCode: UInt32(kVK_ANSI_H),
                              modifiers: UInt32(controlKey | optionKey | cmdKey)) { [weak self] in
            self?.model.overlayEnabled.toggle()
        }
        setUpCriticalAlerts()
        // Settings found outside the sealed store, or the store gone: you decide before anything comes in (ADR 0046).
        // From a timer: an alert opened inside a main queue block holds the queue, and the collector's messages with it.
        RunLoop.main.add(Timer(timeInterval: 0.1, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.reviewSettingsIfNeeded() }
        }, forMode: .common)
        if !AppPaths.isDemo { baseline.schedule() }               // first run: the learning day's waves
        // The welcome guide, once, on a fresh install: after the Full Disk Access window if that's showing.
        if firstRun, !AppPaths.isDemo { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.showWelcomeOnce() } }
        // Only draw events while the window or the HUD is actually on screen.
        NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateUIVisibility() }
        }
        // In front or not: the pace of display-only announcements (UIPresence).
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updatePresence() }
            }
        }
        model.onTop = { [weak self] procs, read, write in self?.metrics.receiveTop(procs, diskRead: read, diskWrite: write) }
        model.onVitals = { [weak self] samples in self?.vitals.receive(samples) }
        model.onNetMap = { [weak self] m in
            self?.networkMap.apply(m)
            if let traffic = m.traffic { self?.metrics.receiveTraffic(traffic) }   // Running Now's network by program
        }
        wireAssistant()
        networkMap.onAlert = { [weak self] alert in self?.raiseNetworkStory(alert) }
        networkState.map = networkMap
        networkMap.announced = { [bonjour] ip in bonjour.byAddress[ip] }
        networkMap.onBlocks = { [weak self] addresses, ports in self?.model.blocks = (addresses, ports) }
        networkMap.onProfile = { [weak self] p in self?.applyNetworkProfile(p) }
        networkMap.sendBlocks(force: true)
        networkState.mapActions = mapActions()
        bonjour.onChange = { [weak self] in self?.networkMap.announcementsChanged() }
        if !AppPaths.isDemo { bonjour.start() }
        networkState.mapOutgoing = { [weak self] window in self?.mapOutgoing(window) ?? [] }
        networkState.interfaceName = { AppDelegate.interfaceName($0) }
        model.onProcessList = { [weak self] list in
            self?.running.receive(list)
            self?.processRecorder.receive(list)             // about once a minute, for Running Now in Time Travel
            self?.sessions.learn(list)
            for w in (self?.watches.values.map({ $0.session }) ?? []) + (self?.chatWatches.values.map { $0 } ?? []) { w.receive(processes: list) }    // Watch Closely: CPU and memory
        }
        // The process list at once on connecting: agents already running show in Agents within a second, not at the
        // next list (a minute, or never while history and Running Now are off). A minute without one ends the wait.
        model.onConnected = { [weak self] in _ = self?.model.requestProcesses() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in self?.sessions.doneLooking() }
        claudeGuard.onRequest = { [weak self] request in
            self?.sessions.learn(hookAgentPid: request.agentPid, sessionID: request.session, cwd: request.cwd,
                                 transcript: request.transcript)
        }
        signatures.sessionKeys = { [weak self] id in self?.sessions.session(id)?.keys ?? [] }
        travel.onProcesses = { [weak self] snapshot, moment in self?.running.showRecorded(snapshot, at: moment) }
        running.historyDirectory = history.directory
        // Asked for only while the window is on screen.
        running.request = { [weak self] in
            guard let self, self.activityWindow?.isVisible == true,
                  self.activityWindow?.occlusionState.contains(.visible) == true else { return true }
            return self.model.requestProcesses()
        }
        metrics.eventsSeen = { [weak self] in self?.model.eventsSeen }              // events per second
        metrics.heavyProvider = { [weak self] in self?.vitals.snapshot ?? [] }      // recorded for Time Travel
        model.batchInterval = 0.25                 // events in four batches a second: one SwiftUI update each, not one per read
        model.onEvent = { [weak self] event in
            guard let self else { return }
            if event.kind == .exec { self.vitals.noteLaunch(event) }
            if event.kind == .net {
                let decision = self.firewall.observe(event, status: self.signatures.status(for: event))
                // Blocked only where the firewall stops it (Watch only says what it would do).
                let stops = self.firewall.mode == .ask || self.firewall.mode == .strict
                let why = stops ? decision.flatMap { $0.verdict == .block ? self.firewallBlocked(event, $0) : nil } : nil
                self.networkMap.observeOutgoing(event, blocked: why != nil, why: why)
            }
        }
        model.intel = intel
        intel.seenDomains = { [weak self] in
            let since = Date().addingTimeInterval(-30 * 86400)
            return (self?.domains.records.values.filter { $0.lastSeen >= since } ?? []).map { ($0.domain, $0.programs) }
        }
        stories.onFired = { [weak self] story in
            self?.signatures.reopen(keys: story.steps.map(\.event.signatureKey), reason: "part of a story: \(story.title)")
            if !AppPaths.isDemo { self?.criticalAlerts.storyAlert(story) }              // the demo's stories are made up
        }
        // A pattern reopened by a match today's lists no longer make (an older version flagged a local address) is
        // freed of that reason: it read as "contacted ThreatFox" to the AI on every new question.
        intel.onLoaded = { [weak self] in
            guard let self else { return }
            self.signatures.dropStaleThreatReopens { [intel = self.intel] in intel.stillListed($0) }
            self.stories.markDelisted { [intel = self.intel] in intel.stillListed($0) }
        }
        intel.onHit = { [weak self] hit, event in
            guard let self else { return }
            // A program that contacted known malware infrastructure, or is a known malware file: everything it
            // was trusted to do goes back to you.
            // Not for a sign only (a browser loading a page's script from a listed host): every Safe pattern of
            // Chrome went back to you because a shop's page used it.
            if !hit.path.isEmpty, hit.kind == .file || hit.confident(for: hit.path) {
                self.signatures.reopen(keys: self.signatures.safeKeys(program: hit.path),
                                       reason: "\(hit.process) \(hit.kind == .file ? "is known malware" : "contacted \(hit.indicator)") (\(hit.source))")
            }
            // A connection already carries the match into its story; a file (hashed later) and a past
            // contact found by the retro-check join or start one here.
            if hit.kind == .file, let event {
                _ = self.stories.ingest(event, decidedSafe: false, extra: [(.knownBad, hit.summary)])
            } else if hit.retro {
                var past = ActivityEvent(kind: .net, time: "", pid: 0, ppid: 0, name: hit.process.isEmpty ? "?" : hit.process,
                                         proc: hit.path, target: hit.indicator, extra: "TCP", parent: "", host: hit.indicator,
                                         hostSource: "dns")
                past.knownBad = hit.summary + " (contacted earlier)"
                past.listedOnly = !hit.confident(for: hit.path)
                _ = self.stories.ingest(past, decidedSafe: false)
            }
        }
        packages.onFinding = { [weak self] f in
            guard let self else { return }
            self.stories.raise(.maliciousPackage, origin: f.project,
                               note: "\(f.package.label) (\(f.package.ecosystem.title)) is on the malicious-package list (\(f.malwareID))",
                               target: f.lockfile, severity: .dangerous, kind: .file)
            self.criticalAlerts.packageAlert(id: f.id, title: "Malicious package in \(f.project)",
                                             body: "\(f.package.label) (\(f.package.ecosystem.title)) is on the malicious-package "
                                                 + "list. Remove or upgrade it, then change any keys this Mac holds.")
        }
        packages.onWatch = { [weak self] w in
            guard let self else { return }
            let projects = w.projects.count == 1 ? w.projects[0] : "\(w.projects.count) projects"
            self.criticalAlerts.packageAlert(id: w.id, title: "\(w.name) has a compromised version",
                                             body: "\(w.listed) of \(w.name) (\(w.ecosystem.title)) is malicious. \(projects) "
                                                 + "\(w.projects.count == 1 ? "uses" : "use") \(w.installed.joined(separator: ", ")), "
                                                 + "not affected. Don't update until a clean release is out.")
        }
        packages.onCollectorConfig = { [weak self] config in self?.model.packageConfig = config }
        model.onPackageLine = { [weak self] obj in self?.packageLine(obj) }
        packages.onSign = { [weak self] stop in
            self?.stories.raise(.packageSign, origin: stop.package.name,
                                note: "\(stop.detail) installed \(stop.package.name), first published \(stop.target ?? "recently").",
                                target: stop.args.isEmpty ? stop.program : stop.args, severity: .suspicious, kind: .exec)
        }
        if !AppPaths.isDemo {
            setUpListFailures()
            intel.start()
            packages.start()
            setUpClaudeGuard()
        }
        setUpFirewall()
        setUpProtection()
        setUpAgents()
        setUpDecisionLog()                                   // after the answers and rules it watches are wired
        setUpCollectorCopyCheck()
        classifier.context = { [weak self] entry in self?.triageContext(for: entry) }
        // A pattern an open story points at is kept while the story is open, even a one-off.
        signatures.inUse = { [weak self] in
            Set((self?.stories.stories ?? []).filter { !$0.dismissed }.flatMap(\.steps).map(\.event.signatureKey))
        }
        vitals.onHeavyUntrusted = { [weak self] launch, tracked in
            guard let self else { return }
            let cpu = Int(self.vitals.cpuAverage(tracked, at: Date()))
            let note = "\(launch.name) keeps running heavy (\(cpu)% CPU, \(ProcessVitals.memory(tracked.memNow))) "
                + "and isn't trusted code: the cryptominer pattern"
            _ = self.stories.ingest(launch.event, decidedSafe: false, extra: [(.heavyUntrusted, note)])
        }
        metrics.start()                   // CPU, memory, network every 5 s (recorded for Time Travel)
        if !AppPaths.isDemo {
            processRecorder.enabled = { [weak self] in self?.history.enabled == true }
            processRecorder.request = { [weak self] in _ = self?.model.requestProcesses() }
            processRecorder.start()           // the process list once a minute (Running Now in Time Travel)
        }
        if !AppPaths.isDemo {
            updates.schedule()            // daily, if allowed in Settings ▸ General
            // A signed urgent notice (ADR 0027) opens at once, over other apps.
            notices.onNew = { [weak self] notice in
                UrgentNoticeWindow.show(notice) { self?.notices.markRead($0.id) }
            }
            notices.schedule()
            model.connect()
        }
        setUpHistory()
        // The list isn't empty after a restart; launches from before it are still followed if running.
        model.restoreRecent(from: history.directory) { [weak self] in
            guard let self else { return }
            for e in self.model.history.reversed() where e.kind == .exec && e.pstart > 0 { self.vitals.noteLaunch(e) }
        }
        _ = ruleBook                      // load approved rules and apply them before events arrive
        ruleBook.history = { [weak self] in DecisionHistory(self?.decisions.decisions ?? []) }
        // Signing: re-score a binary's patterns if its signature turns out invalid; trust the
        // developers of already-installed apps on first run, then re-score everything.
        SigningCache.shared.onChange = { [weak self] path in
            self?.signatures.reassess { SignatureStore.subjectPath($0) == path }
        }
        SigningCache.shared.seedTrustFromInstalledApps { [weak self] in self?.signatures.reassess() }
        // First run: domains already in recorded history are the baseline for "new domain".
        domains.seedBaseline(fromHistory: history.directory)

        // The main window opens with the app (the setup window, if needed, comes in front of it).
        openActivityWindow(fullScreen: false)

        if AppPaths.isDemo { runDemo(); return }
        // Start the bundled collector unless one (e.g. run-agent.sh) is already serving.
        collector.onNeedsApproval = { [weak self] in self?.showServiceApproval() }
        if collector.startAtLaunch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, !self.model.connected else { return }
                // The service, once approved, is already up: the socket connects by itself. Otherwise register it
                // (first run) or show where to approve it.
                if self.collector.usesDaemon {
                    self.collector.daemon.refresh()
                    if self.collector.daemon.isEnabled {
                        // Registered but launchd can't spawn it (the app bundle was replaced while it restarted). Gave
                        // up already: register it again now (waiting first cost every launch after an update 20 s).
                        if CollectorDaemon.spawnFailed() { self.collector.daemon.reregister(); return }
                        // Still trying, perhaps: after a while with no collector, register it again.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                            guard let self, !self.model.connected, CollectorDaemon.spawnFailed() else { return }
                            self.collector.daemon.reregister()
                        }
                        return
                    }
                    if self.collector.daemon.needsApproval { self.showServiceApproval(); return }
                }
                self.startCollector()
            }
        }
    }

}

extension AppDelegate {
    /// A package-guard line from the collector, as a story (ADR 0024).
    func packageLine(_ obj: [String: Any]) {
        switch obj["kind"] as? String {
        case "guard_package":
            guard let stop = packages.stopped(obj) else { return }
            let listed = stop.malwareID.isEmpty ? "the malicious-package list" : "the malicious-package list (\(stop.malwareID))"
            stories.raise(.maliciousPackage, origin: stop.package.name,
                          note: "\(stop.sentence) (\(stop.package.ecosystem.title)). It is on \(listed).",
                          target: stop.args.isEmpty ? stop.program : stop.args, severity: .dangerous, kind: .exec)
            notifyPackageStop(stop)
        case "guard_contain":
            guard let stop = packages.contained(obj) else { return }
            let sign = stop.what == "lookalike" || stop.what == "connect"
            stories.raise(stop.what == "lookalike" ? .packageSign : .installScript, origin: stop.package.name,
                          note: "\(stop.sentence) (\(stop.package.ecosystem.title))", target: stop.target ?? stop.program,
                          severity: sign ? .suspicious : .dangerous, kind: .exec,
                          by: StoryEngine.Doer(pid: stop.pid ?? 0, ppid: stop.ppid ?? 0, program: stop.program, args: stop.args))
            notifyPackageStop(stop)
        case "guard_install":
            packages.installSeen(obj)
        default: break
        }
    }

    /// What an install did, as a notification too (PackageStopAlert decides which, and folds a burst into one).
    private func notifyPackageStop(_ stop: PackageStop) {
        guard let alert = PackageStopAlert.text(stop, recent: packages.stops) else { return }
        criticalAlerts.packageAlert(id: alert.id, title: alert.title, body: alert.body)
    }
}
