import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

extension AppDelegate {
    // MARK: Demo (screenshots)

    #if DEMO
    /// Scrolls the answer above the Ask field: the scroll view as wide as that answer, with more in it than shows.
    func demoScrollAnswer(by points: Double) {
        func scrolls(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(scrolls) }
        guard let root = activityWindow?.contentView,
              let answer = scrolls(root).first(where: { (500...700).contains($0.frame.width)
                  && ($0.documentView?.frame.height ?? 0) > $0.contentView.bounds.height }) else { return }
        let flipped = answer.documentView?.isFlipped ?? true
        let top = flipped ? 0 : (answer.documentView?.frame.height ?? 0) - answer.contentView.bounds.height
        answer.contentView.scroll(to: NSPoint(x: 0, y: flipped ? top + points : top - points))
        answer.reflectScrolledClipView(answer.contentView)
        // In front, as you see it: an inactive window draws its title grey and its list may not draw at all.
        NSApp.activate()
        activityWindow?.makeKeyAndOrderFront(nil)
    }

    /// Scrolls a window's tallest scroll view to `points` from its top, and brings the window forward.
    func demoScroll(_ window: NSWindow, to points: Double) {
        func scrolls(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(scrolls) }
        guard let root = window.contentView,
              let view = scrolls(root).max(by: { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }) else { return }
        let flipped = view.documentView?.isFlipped ?? true
        let top = flipped ? 0 : (view.documentView?.frame.height ?? 0) - view.contentView.bounds.height
        view.contentView.scroll(to: NSPoint(x: 0, y: flipped ? top + points : top - points))
        view.reflectScrolledClipView(view.contentView)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
    #endif

    /// Fills the app with Demo's made-up activity and opens the scene asked for.
    func runDemo() {
        #if DEMO
        // HOSTWATCH_DEMO_BACKDROP=1: black behind the demo's windows. Their glass shows what is behind them, so a light
        // desktop washed screenshots grey, and each shot came out a different shade.
        if ProcessInfo.processInfo.environment["HOSTWATCH_DEMO_BACKDROP"] != nil, let screen = NSScreen.main {
            let backdrop = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            backdrop.backgroundColor = .black
            backdrop.ignoresMouseEvents = true
            backdrop.isReleasedWhenClosed = false
            backdrop.orderFront(nil)
            Demo.backdrop = backdrop
            activityWindow?.orderFront(nil)
        }
        // The scene decides the look, not what was clicked in an earlier demo run: newest events on top.
        model.eventOrder = [KeyPathComparator(\.seq, order: .reverse)]
        if Demo.scene != "off" { model.demoConnect() }        // off: the window as when the collector is stopped
        domains.endLearning()
        firewall.mode = .ask
        for line in Demo.lines() { model.receive(line) }
        model.flushUI()
        firewall.relayStatus("on", "")
        signatures.showSeenOnce = true
        metrics.demoSample = { Demo.metricSample(at: $0) }
        // HOSTWATCH_RUNNING_COPIES=n: the list n times over, new pids each time, for a Mac's real count (~800).
        let copies = max(1, Int(ProcessInfo.processInfo.environment["HOSTWATCH_RUNNING_COPIES"] ?? "") ?? 1)
        // Answered on a later turn, as the collector's reply comes over its socket.
        running.request = { [weak self] in
            let list = Demo.runningList()
            DispatchQueue.main.async {
                self?.running.receive((0..<copies).flatMap { n in
                    list.map { p in var p = p; p.pid += n * 100_000; if p.ppid > 1 { p.ppid += n * 100_000 }; return p }
                })
            }
            return true
        }
        if let frame = NSScreen.main?.visibleFrame, let window = activityWindow {
            // 1280 × 780 for the website's screenshots. HOSTWATCH_DEMO_SIZE=full fills the screen, =fullscreen enters
            // full-screen mode, to check large windows.
            let size = ProcessInfo.processInfo.environment["HOSTWATCH_DEMO_SIZE"]
            window.setFrame(size == "full" ? frame : NSRect(x: frame.midX - 640, y: frame.midY - 390, width: 1280, height: 780), display: true)
            if size == "fullscreen" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { window.toggleFullScreen(nil) } }
        }
        model.overlayEnabled = Demo.scene == "hud"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
            // A few decisions, as if made over the past days.
            let safeKeys = model.history.filter { ["git", "ssh", "python3"].contains($0.name) }.map(\.signatureKey)
            signatures.set(.safe, keys: Array(Set(safeKeys)), note: "demo")
            let cleanerLaunch = model.history.first { $0.kind == .exec && $0.name == "DiskTonic" }
            // DEMO_SEARCH=text: the search field filled in (screenshots of a filtered list).
            if let q = ProcessInfo.processInfo.environment["DEMO_SEARCH"], !q.isEmpty { model.searchText = q }
            switch Demo.scene {
            case "hud":
                model.overlayEnabled = true
                activityWindow?.orderOut(nil)
            case "running":
                model.windowTab = 0
                running.showing = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [self] in
                    running.selection = running.rows.first { $0.name == "DiskTonic" }?.id
                    running.showInfo = true
                }
            case "patterns": model.windowTab = 1
            case "stories":
                model.windowTab = 2
                if let story = stories.stories.first { openStoryDetails(story) }
            case "network": model.windowTab = 3
            case "map":
                // HOSTWATCH_DEMO_MEASURE=sent: the map by data sent, DiskTonic selected.
                networkMap.announced = { Demo.announced[$0] }
                networkMap.apply(Demo.netMap(late: false), now: Date().addingTimeInterval(-3 * 86400))
                networkMap.apply(Demo.netMap(late: true))
                networkMap.demoAge(keepingNew: [Demo.cleaner, "/usr/bin/curl"])
                domains.setKnown(domains.records.keys.filter { !$0.contains("disktonic") }, true)
                networkState.mode = .map
                let sent = ProcessInfo.processInfo.environment["HOSTWATCH_DEMO_MEASURE"] == "sent"
                networkState.mapState.measure = sent ? .sent : .connections
                networkState.mapState.selection = sent ? "prog:" + Demo.cleaner : "dev:" + Demo.stranger.mac
                model.windowTab = 3
            case "firewall":
                model.windowTab = 3
                let ask = ActivityEvent(kind: .net, time: "", pid: 4471, ppid: 3306, name: "node",
                                        proc: "/usr/local/bin/node", target: "104.16.24.35:443", extra: "TCP", parent: "/bin/zsh",
                                        host: "registry.npmjs.org", hostSource: "dns")
                firewall.handleAsk(key: "demo", event: ask)
            case "protection":
                // HOSTWATCH_DEMO_PAGE=launches, files, found, firewall or packages: another Protection page, for screenshots.
                let pages: [String: RulesSegment] = ["launches": .launchKinds, "files": .protectedFiles, "found": .protectionFound, "firewall": .firewall,
                                                   "packages": .packages]
                rulesTab.open(pages[ProcessInfo.processInfo.environment["HOSTWATCH_DEMO_PAGE"] ?? ""] ?? .protectionOverview)
                model.windowTab = 4
            case "welcome":
                // HOSTWATCH_DEMO_PAGE=1…7: the welcome guide on that page, for screenshots.
                activityWindow?.orderOut(nil)
                openWelcomeGuide(start: (Int(ProcessInfo.processInfo.environment["HOSTWATCH_DEMO_PAGE"] ?? "") ?? 1) - 1)
            case "resizetiming":
                // Resizes the main window 80 times, once all tabs are built, and writes how long each step keeps the
                // main thread (resize, layout and drawing) to resize-timing.txt in the demo folder.
                // HOSTWATCH_RESIZE_TAB=0…4: on that tab.
                if let tab = Int(ProcessInfo.processInfo.environment["HOSTWATCH_RESIZE_TAB"] ?? "") { model.windowTab = tab }
                DispatchQueue.main.asyncAfter(deadline: .now() + 9) { [self] in
                    guard let window = activityWindow else { return }
                    let base = window.frame
                    var ms: [Double] = []
                    let steps = Int(ProcessInfo.processInfo.environment["HOSTWATCH_RESIZE_STEPS"] ?? "") ?? 80   // more, to sample it
                    for i in 0..<steps {
                        let grow = CGFloat(i % 20) * 12
                        let start = CFAbsoluteTimeGetCurrent()
                        window.setFrame(NSRect(x: base.minX, y: base.minY, width: 1280 + grow, height: 780 + grow / 2), display: true)
                        window.contentView?.layoutSubtreeIfNeeded()
                        window.displayIfNeeded()
                        ms.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
                    }
                    window.setFrame(base, display: true)
                    let sorted = ms.sorted()
                    let line = String(format: "resize: median %.1f ms, p90 %.1f ms, max %.1f ms, total %.0f ms over %d steps",
                                      sorted[sorted.count / 2], sorted[sorted.count * 9 / 10], sorted.last ?? 0, ms.reduce(0, +), ms.count)
                    try? line.write(to: Demo.root!.appendingPathComponent("resize-timing.txt"), atomically: true, encoding: .utf8)
                }
            case "tabtiming":
                // Switches through the tabs twice and writes how long each switch takes to draw, and its catch-up after it,
                // to tab-timing.txt in the demo folder.
                var log: [String] = []
                let order = [0, 1, 2, 3, 4, 0, 1, 2, 3, 4, 0, 2, 0, 3]
                @MainActor func step(_ i: Int) {
                    guard i < order.count else {
                        try? log.joined(separator: "\n").write(to: Demo.root!.appendingPathComponent("tab-timing.txt"),
                                                                atomically: true, encoding: .utf8)
                        return
                    }
                    // The switch's own frame, forced now, then the catch-up the window runs a turn later, forced the
                    // same way: the first is what you wait for, the second comes after the new page is on screen.
                    @MainActor func frame() {
                        activityWindow?.contentView?.layoutSubtreeIfNeeded()
                        activityWindow?.displayIfNeeded()
                        CATransaction.flush()
                    }
                    let start = CFAbsoluteTimeGetCurrent()
                    model.windowTab = order[i]
                    frame()
                    let switched = (CFAbsoluteTimeGetCurrent() - start) * 1000
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            let caught = CFAbsoluteTimeGetCurrent()
                            frame()
                            log.append(String(format: "tab %d: switch %.0f ms, catch-up %.0f ms", order[i], switched,
                                              (CFAbsoluteTimeGetCurrent() - caught) * 1000))
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { MainActor.assumeIsolated { step(i + 1) } }
                        }
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) { MainActor.assumeIsolated { step(0) } }   // after the tabs are built ahead
            case "runningtiming":
                // Walks Events' own pages (the list, Running Now, Agents) and writes how long each switch takes to draw,
                // and the page's arrival after it, to running-timing.txt in the demo folder.
                var log: [String] = []
                let order: [EventsPage] = [.running, .list, .agents, .list, .running, .agents, .running, .list, .agents, .list]
                @MainActor func frame() {
                    activityWindow?.contentView?.layoutSubtreeIfNeeded()
                    activityWindow?.displayIfNeeded()
                    CATransaction.flush()
                }
                @MainActor func step(_ i: Int) {
                    guard i < order.count else {
                        try? log.joined(separator: "\n").write(to: Demo.root!.appendingPathComponent("running-timing.txt"),
                                                                atomically: true, encoding: .utf8)
                        return
                    }
                    let page = order[i], start = CFAbsoluteTimeGetCurrent()
                    running.agentsShowing = page == .agents
                    running.showing = page == .running
                    frame()
                    let switched = (CFAbsoluteTimeGetCurrent() - start) * 1000
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            let arrived = CFAbsoluteTimeGetCurrent()
                            frame()
                            log.append(String(format: "%@: switch %.0f ms, page %.0f ms", "\(page)", switched,
                                              (CFAbsoluteTimeGetCurrent() - arrived) * 1000))
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { MainActor.assumeIsolated { step(i + 1) } }
                        }
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) { MainActor.assumeIsolated { step(0) } }
            case "sectiontiming":
                // Walks the Protection tab's sections, then Patterns', and writes how long each switch takes to draw,
                // and the section's arrival after it, to section-timing.txt in the demo folder.
                var log: [String] = []
                let order: [RulesSegment] = [.protectedFiles, .protectionFound, .firewall, .launchKinds, .packages, .decisionLog,
                                             .protectionOverview, .firewall, .protectedFiles, .protectionOverview,
                                             .needsYou, .rules, .decided, .allPatterns, .rules, .allPatterns]
                @MainActor func frame() {
                    activityWindow?.contentView?.layoutSubtreeIfNeeded()
                    activityWindow?.displayIfNeeded()
                    CATransaction.flush()
                }
                @MainActor func step(_ i: Int) {
                    guard i < order.count else {
                        try? log.joined(separator: "\n").write(to: Demo.root!.appendingPathComponent("section-timing.txt"),
                                                                atomically: true, encoding: .utf8)
                        return
                    }
                    let page = order[i]
                    if model.windowTab != page.windowTab { model.windowTab = page.windowTab; frame() }
                    DispatchQueue.main.asyncAfter(deadline: .now() + (i == 0 || order[i - 1].windowTab != page.windowTab ? 1.5 : 0)) {
                        MainActor.assumeIsolated {
                            let start = CFAbsoluteTimeGetCurrent()
                            self.rulesTab.open(page)
                            frame()
                            let switched = (CFAbsoluteTimeGetCurrent() - start) * 1000
                            DispatchQueue.main.async {
                                MainActor.assumeIsolated {
                                    let arrived = CFAbsoluteTimeGetCurrent()
                                    frame()
                                    log.append(String(format: "%@: switch %.0f ms, page %.0f ms", "\(page)", switched,
                                                      (CFAbsoluteTimeGetCurrent() - arrived) * 1000))
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { MainActor.assumeIsolated { step(i + 1) } }
                                }
                            }
                        }
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) { MainActor.assumeIsolated { step(0) } }
            case "chattiming":
                // Opens, widens, narrows and closes the chat beside Events, and writes the longest stall of the main
                // thread during each step's slide and after it to chat-timing.txt in the demo folder.
                let panel = assistant.panel
                let probe = StallProbe(steps: [
                    ("nothing", {}), ("open", { panel.shown = true }), ("full", { panel.full = true }), ("side", { panel.full = false }),
                    ("close", { panel.shown = false }), ("open", { panel.shown = true }), ("full", { panel.full = true }),
                    ("close", { panel.full = false; panel.shown = false }),
                ], file: Demo.root!.appendingPathComponent("chat-timing.txt"))
                DispatchQueue.main.asyncAfter(deadline: .now() + 9) { MainActor.assumeIsolated { probe.run(0) } }
            case "settingstiming":
                // Opens Settings and switches through its pages twice: the longest stall of the main thread during
                // each switch and after it, to settings-timing.txt in the demo folder.
                activityWindow?.orderOut(nil)
                openSettings(.general)
                var steps: [(String, @MainActor () -> Void)] = [("nothing", {})]
                for page in SettingsPage.allCases + SettingsPage.allCases {
                    steps.append(("\(page)", { [self] in settings.state.open(page) }))
                }
                let probe = StallProbe(steps: steps, file: Demo.root!.appendingPathComponent("settings-timing.txt"))
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) { MainActor.assumeIsolated { probe.run(0) } }
            case "storytime":
                // The demo's story in Time Travel, only its own events, for screenshots.
                if let story = stories.stories.first { showInTimeline(story) }
            case "settings":
                // HOSTWATCH_DEMO_PAGE=0…5: that Settings pane, for screenshots.
                activityWindow?.orderOut(nil)
                openSettings(SettingsPage(rawValue: Int(ProcessInfo.processInfo.environment["HOSTWATCH_DEMO_PAGE"] ?? "") ?? 0))
            case "access":
                // The Full Disk Access window, for screenshots.
                activityWindow?.orderOut(nil)
                showFullDiskAccessAlert(afterFailure: false)
            case "update":
                // The window a new release brings, for screenshots.
                activityWindow?.orderOut(nil)
                DispatchQueue.main.async { [self] in updates.presentAvailable(Demo.release) }
            case "watch":
                // DiskTonic's launch, made here when the history isn't read yet.
                let launch = cleanerLaunch ?? ActivityEvent(kind: .exec, time: "", pid: 4012, ppid: 1, name: "DiskTonic", proc: Demo.cleaner,
                                                            target: Demo.cleaner, extra: "", parent: "/sbin/launchd")
                do {
                    openWatch(for: launch)
                    // HOSTWATCH_DEMO_SCROLL=y: its window scrolled to y points from the top, for screenshots.
                    if let y = Double(ProcessInfo.processInfo.environment["HOSTWATCH_DEMO_SCROLL"] ?? "") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [self] in
                            if let window = watches.first?.value.window { demoScroll(window, to: y) }
                        }
                    }
                    if let (id, w) = watches.first {
                        w.session.receive(WatchMessage(id: id, state: "done", detail: "time limit", profile: Demo.watchProfile()))
                        w.session.prepareAnalysis()
                        w.session.analysis?.demoAnswer(Demo.watchAnswer)
                    }
                }
            case "assistant":
                // HOSTWATCH_DEMO_PAGE=side, full or ask: the assistant's answer about DiskTonic, for screenshots.
                let place = ProcessInfo.processInfo.environment["HOSTWATCH_DEMO_PAGE"] ?? "side"
                let a = assistant
                a.settings.enabled = true
                a.settings.bar = true
                a.settings.abilities = true
                a.settings.commandsOnly = false
                a.settings.engine = .claude          // a fresh demo folder has no engine chosen: the question waited for one
                a.makeBrain = { _ in DemoAssistantBrain() }
                // The demo writes no history: a real trace found nothing, the step failed and no map was drawn.
                a.lookup = { _ in await DemoAssistantBrain.cleanerTrace() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    _ = a.send("What did DiskTonic do?")
                    Task { @MainActor in
                        while a.working { try? await Task.sleep(for: .milliseconds(50)) }
                        if place == "ask" { a.panel.peek = true } else { a.panel.show(full: place == "full") }
                        // HOSTWATCH_DEMO_SCROLL=points: the answer scrolled down that far, for a shot of the whole map.
                        if let y = Double(ProcessInfo.processInfo.environment["HOSTWATCH_DEMO_SCROLL"] ?? "") {
                            try? await Task.sleep(for: .seconds(1))
                            self.demoScrollAnswer(by: y)
                        }
                    }
                }
            case "agents":
                // HOSTWATCH_DEMO_PAGE=timeline (default), trace, graph or changes: DemoAgent's Claude Code session.
                let page = ["trace": AgentPage.trace, "graph": .graph, "changes": .changes][ProcessInfo.processInfo.environment["HOSTWATCH_DEMO_PAGE"] ?? ""] ?? .timeline
                let projects = Demo.root!.appendingPathComponent("claude-projects")
                AgentSessions.projectsRoot = projects
                DemoAgent.writeTranscript(projects: projects)
                let realAlive = sessions.isAlive, realCwd = sessions.workingDirectory
                sessions.isAlive = { $0 == DemoAgent.pid || realAlive($0) }
                sessions.workingDirectory = { $0 == DemoAgent.pid ? DemoAgent.cwd : realCwd($0) }
                for line in DemoAgent.lines() { model.receive(line) }
                model.flushUI()
                assistant.settings.bar = false       // the Ask field would cover the lanes
                model.windowTab = 0
                running.agentsShowing = true
                agentDesk.wanted = DemoAgent.pid
                agentDesk.wantedPage = page
            case "composer":
                // HOSTWATCH_DEMO_PAGE=describe (default), review or approve: Pattern Composer on web and container work.
                for line in DemoAgent.lines() + DemoWork.lines() { model.receive(line) }
                model.flushUI()
                model.windowTab = 1
                let page = ProcessInfo.processInfo.environment["HOSTWATCH_DEMO_PAGE"] ?? "describe"
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in
                    for kind in WorkKind.all where ["web", "containers"].contains(kind.id) { composer.pick(kind) }
                    openComposer()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [self] in   // after the main window's own start
                        NSApp.activate()
                        composerWindow?.makeKeyAndOrderFront(nil)
                        composerWindow?.makeFirstResponder(nil)   // focus selects the whole text: the shot shows it plain
                    }
                    guard page != "describe" else { return }
                    composer.find()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in
                        if page == "approve" { composer.next() }
                    }
                }
            case "tour":
                // Every tab and Events page in turn, as a person clicks around: scripts/memory-check.sh weighs the app
                // after it. Pages kept built off screen held their drawn layers (1.9 GB on a busy Mac in 0.30.0).
                let stops: [(tab: Int, running: Bool, agents: Bool)] = [(0, false, false), (0, true, false), (0, false, true), (1, false, false),
                                                                         (4, false, false), (2, false, false), (3, false, false), (0, false, false)]
                for (i, stop) in stops.enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5 * Double(i + 1)) { [self] in
                        running.agentsShowing = stop.agents
                        running.showing = stop.running
                        model.windowTab = stop.tab
                    }
                }
            case "voice":
                // The Ask field while you speak: Blip and the microphone follow a made-up voice, words arriving.
                let a = assistant
                a.settings.enabled = true
                a.settings.bar = true
                a.settings.engine = .claude
                a.voice.available = true
                a.voice.launch = { line, _ in
                    let words = ["What", "did", "my", "coding", "agents", "do", "today"]
                    Task { @MainActor in
                        line(#"{"event":"listening"}"#)
                        for tick in 1... {
                            try? await Task.sleep(for: .milliseconds(80))
                            line(#"{"event":"level","value":\#(0.35 + 0.45 * abs(sin(Double(tick) * 0.7)))}"#)
                            if tick % 6 == 0, tick / 6 <= words.count {
                                line(#"{"event":"text","done":"\#(words.prefix(tick / 6).joined(separator: " "))","open":""}"#)
                            }
                        }
                    }
                    return VoiceHelper(stop: {}, kill: {})
                }
                model.windowTab = 0
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { a.speak() }
            case "live":
                // New events keep arriving, like a real Mac (for the website's video).
                model.windowTab = 0
                var i = 0
                Timer.scheduledTimer(withTimeInterval: 0.9, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.model.receive(Demo.liveLine(i))
                        i += 1
                    }
                }
            default:
                model.windowTab = 0
                if let e = cleanerLaunch { model.eventSelection = [e.id] }
            }
        }
        #endif
    }

    // MARK: Firewall

    func setUpFirewall() {
        firewall.status = { [weak self] e in self?.signatures.status(for: e) ?? .unclassified }
        firewall.knownBad = { [weak self] e in self?.intel.check(e)?.summary ?? "" }
        firewall.markPattern = { [weak self] key, status in
            self?.signatures.set(status, keys: [key], note: status == .safe ? "allowed in Firewall" : "blocked in Firewall")
        }
        firewall.answer = { [weak self] key, pass, ttl in self?.model.sendFirewallAnswer(key: key, pass: pass, ttl: ttl) }
        firewall.onPromptsChange = { [weak self] in self?.refreshFirewallPanels() }
        // New connections are looked at by the fast AI first, as launches and files are (LiveAICheck).
        firewall.aiCheck = { [weak self] event in await self?.checkWithAI(event) }
        firewall.onAIAllowed = { [weak self] prompt, note in self?.aiNotices.allowed(.connection(prompt), note: note) }
        firewall.flushAnswers = { [weak self] in self?.model.sendFirewall(flush: true) }
        signatures.onYouDecided = { [weak firewall, weak protection] keys in
            firewall?.decided(patternKeys: keys)
            protection?.decided(patternKeys: keys)
        }
        // A connection pattern decided or cleared (Unblock, Patterns): in effect at once, not when the collector's
        // remembered answer runs out (a minute for a block, five for an allow).
        signatures.onStatusSet = { [weak firewall] keys in
            if keys.contains(where: { $0.hasPrefix("net|") }) { firewall?.rulesChanged() }
        }
        firewall.onModeChange = { [weak self] mode in self?.model.firewallMode = mode.collector }
        model.onFirewallAsk = { [weak self] key, event in self?.firewall.handleAsk(key: key, event: event) }
        model.onFirewallStatus = { [weak self] state, detail in self?.firewall.relayStatus(state, detail) }
        model.onWatch = { [weak self] message in
            self?.watches[message.id]?.session.receive(message)
            self?.chatWatches[message.id]?.receive(message)
        }
        model.firewallMode = firewall.mode.collector
    }

    /// One window for every waiting question: today's card for one, a list beside it for more.
    func refreshFirewallPanels() {
        let questions = firewallQuestions.questions
        questions.chain = { [weak self] e in self?.launchChainReport(for: e) }
        // A connection from a program whose launch you're being asked about waits for that answer.
        let launching = Set(protection.prompts.filter { $0.area == .launches }.map(\.event.pid))
        if questions.held != launching { questions.held = launching }
        let decided = firewall.prompts.filter { !$0.checking && ($0.aiVerdict != nil || $0.aiNote != nil) }
        aiNotices.update([.connection], checking: firewall.prompts.filter(\.checking).map(AICheckNotices.Item.connection),
                         waiting: Dictionary(decided.map { ("n\($0.id.uuidString)", AICheckNotices.summary($0.aiVerdict, $0.aiNote)) },
                                             uniquingKeysWith: { a, _ in a }))
        firewallQuestions.refresh()
    }

    // MARK: Claude Code guard

    func setUpClaudeGuard() {
        claudeGuard.listed = { [weak self] host in
            MainActor.assumeIsolated {
                guard let intel = self?.intel, intel.enabled else { return nil }
                if host.first?.isNumber == true { return intel.listedIP(host, port: "") }
                return intel.listedDomain(host)?.detail
            }
        }
        claudeGuard.listedPackage = { [weak self] ref in MainActor.assumeIsolated { self?.packages.listedID(ref) } }
        claudeGuard.lookalikePackage = { [weak self] ref in
            MainActor.assumeIsolated {
                guard let p = self?.packages, p.enabled else { return nil }
                return PackageNames.lookalike(ref.name, ref.ecosystem, known: p.known[ref.ecosystem.osv] ?? [])
            }
        }
        claudeGuard.newPackages = { [weak self] refs in await self?.packages.newPackages(refs) ?? [] }
        claudeGuard.onPromptsChange = { [weak self] in self?.refreshGuardPanel() }
        claudeGuard.start()
    }

    /// "Claude Code wants to run a command": in front of everything while Hostwatch is asking.
    func refreshGuardPanel() {
        guard !claudeGuard.prompts.isEmpty else {
            guardPanel?.orderOut(nil)
            return
        }
        if guardPanel == nil { guardPanel = QuestionPanel.make(GuardPromptView(claudeGuard: claudeGuard)) }
        guard let panel = guardPanel, !panel.isVisible else { return }
        QuestionPanel.show(panel, slot: 0)
        AlertSound.play("Funk")
    }

    @objc func openGuardLog() {
        settings.showGuardLog()
    }

    @objc func restoreClaudeGuard() { claudeGuard.setEnabled(true) }

    // MARK: History

    func setUpHistory() {
        // Keep the recorder's filters in sync for "Leave out of history what isn't watched": your lines and the
        // cards'. Kind toggles only change what is shown, so history always records every kind.
        let notWatched = model.notWatched
        let sync = { [weak self] in
            self?.history.updateFilters(exclusions: notWatched.allLines, kinds: EventKind.allCases.map(\.rawValue))
        }
        sync()
        notWatched.objectWillChange.receive(on: RunLoop.main).sink { sync() }.store(in: &cancellables)
        // The apps' cards in Files and Network say what of theirs isn't watched (ADR 0028).
        protection.notWatched = notWatched
        protection.$appFiles.combineLatest(protection.$customPlaces, firewall.$apps)
            .receive(on: RunLoop.main)
            .sink { files, places, apps in
                notWatched.cardLines = NotWatched.cardLines(files: files, network: apps, places: places,
                                                            home: NSHomeDirectory())
            }
            .store(in: &cancellables)
        history.start()
    }

    @objc func customHistorySize() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Maximum history size"
        alert.informativeText = "Total size of all history files, in GB. The oldest files are deleted when the limit is reached."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        field.stringValue = String(format: "%g", Double(history.maxBytes) / 1e9)
        alert.accessoryView = field
        alert.addButton(withTitle: "Set")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let text = field.stringValue.replacingOccurrences(of: ",", with: ".")
        guard let gb = Double(text), gb >= 0.01, gb <= 100_000 else { NSSound.beep(); return }
        history.maxBytes = Int64(gb * 1e9)
    }

    @objc func changeHistoryLocation() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = history.directory
        panel.prompt = "Use Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        history.directory = url
    }

    @objc func clearHistory() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Delete all history files?"
        alert.informativeText = "This removes all recorded activity, resource and process history (activity-*, metrics-*, processes-*) in \(history.directory.path)."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            history.clearHistory()
            metrics.archive.removeAll()
            ProcessHistory(directory: history.directory).archive.removeAll()
            processRecorder.reset()
        }
    }
}

#if DEMO
/// Runs each step and measures the longest stall of the main thread during its slide and after it (a 2 ms timer that runs late).
@MainActor private final class StallProbe {
    let steps: [(String, @MainActor () -> Void)]
    let file: URL
    private var log: [String] = []
    private var last = 0.0, worst = 0.0, after = 0.0, start = 0.0
    private var timer: Timer?

    init(steps: [(String, @MainActor () -> Void)], file: URL) { (self.steps, self.file) = (steps, file) }

    func run(_ i: Int) {
        guard i < steps.count else { try? log.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8); return }
        (last, worst, after) = (CFAbsoluteTimeGetCurrent(), 0, 0)
        start = last
        let timer = Timer(timeInterval: 0.002, repeats: true) { [self] _ in
            MainActor.assumeIsolated {
                let now = CFAbsoluteTimeGetCurrent()
                // A stall counts where it began: during the slide (its first 0.25 s), or after it.
                if last - start < 0.25 { worst = max(worst, now - last) } else { after = max(after, now - last) }
                last = now
                guard now - start > 0.6 else { return }
                self.timer?.invalidate()
                log.append(String(format: "%@: longest stall during the slide %.0f ms, after it %.0f ms", steps[i].0,
                                  worst * 1000, after * 1000))
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { self.run(i + 1) } }
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        steps[i].1()
    }
}
#endif
