import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

extension AppDelegate {
    // MARK: Windows

    /// One window per question; evidence is collected as soon as it opens.
    /// A whole story: Claude sees the chain first, then the latest step in detail.
    func openAskAI(for story: Story) {
        guard let last = story.steps.last else { return }
        let related = story.steps.dropLast().map(\.event)
        openAskAI(for: last.event, related: related, preface: StoryEngine.evidence(for: story) + KnownAttack.reference(for: story),
                  title: "Ask AI About a Story", classifyPattern: false, story: story)
    }

    @objc func openDomains() {
        model.windowTab = 3
        openActivityWindow(fullScreen: false)
    }

    @objc func openStories() {
        model.windowTab = 2
        openActivityWindow(fullScreen: false)
    }

    func openAskAI(for event: ActivityEvent, related: [ActivityEvent]? = nil, preface: String = "",
                           title: String? = nil, classifyPattern: Bool = true, story: Story? = nil) {
        let analysis = askAnalysis(for: event, related: related, preface: preface, classifyPattern: classifyPattern)
        presentAskAI(analysis, title: title ?? "Ask AI: \(event.name)", story: story)
    }

    /// A double-click's question: a short answer in a small window by the pointer, asked at once. The full window is
    /// one click away and carries the same evidence on.
    func openQuickAsk(for event: ActivityEvent) {
        if let old = quickAsk { quickAsk = nil; old.analysis.cancel(); old.window.close() }
        let analysis = askAnalysis(for: event)
        analysis.brief = true
        analysis.askWhenReady = true
        let window = SecondaryWindow.make(title: "Ask AI: \(event.name)", size: NSSize(width: 460, height: 400),
                                          minSize: NSSize(width: 380, height: 260), miniaturizable: false) { [weak self] close in
            QuickAskView(analysis: analysis, openFull: { self?.openFullAnswer() }, close: close)
        }
        let closing = ObjectIdentifier(window)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                // Closed by hand: stop asking. Handed to the full window: it goes on there.
                guard let self, let q = self.quickAsk, ObjectIdentifier(q.window) == closing else { return }
                q.analysis.cancel()
                self.quickAsk = nil
            }
        }
        quickAsk = (window, analysis)
        Self.placeNearPointer(window)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// The quick answer's question in the full window: the same evidence, asked again for the whole report.
    func openFullAnswer() {
        guard let q = quickAsk else { return }
        quickAsk = nil
        q.window.close()
        let analysis = q.analysis
        if analysis.state == .asking { analysis.cancel() }
        analysis.brief = false
        presentAskAI(analysis, title: "Ask AI: \(analysis.event.name)", story: nil)
        if analysis.state == .gathering { analysis.askWhenReady = true } else { analysis.ask() }
    }

    /// Beside the pointer, below and to the right of it, kept on its screen.
    private static func placeNearPointer(_ window: NSWindow) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let f = screen.visibleFrame, size = window.frame.size
        let x = min(max(f.minX + 8, mouse.x + 16), f.maxX - size.width - 8)
        let y = min(max(f.minY + 8, mouse.y - size.height - 8), f.maxY - size.height - 8)
        window.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func askAnalysis(for event: ActivityEvent, related: [ActivityEvent]? = nil, preface: String = "",
                             classifyPattern: Bool = true) -> AIAnalysis {
        let related = related ?? model.history.filter { $0.pid == event.pid && $0.id != event.id }
        // The threat-list match (a connection's, or a program file's hash) goes into the window and the evidence.
        var event = event
        if event.knownBad.isEmpty, let bad = intel.flag(for: event) { event.knownBad = bad }
        let analysis = AIAnalysis(event: event, related: related, preface: preface, lineage: launchChainText(for: event))
        analysis.patternStatus = signatures.status(for: event)
        analysis.patternRisk = signatures.entry(event.signatureKey)?.risk ?? event.signatureRisk
        let key = event.signatureKey
        if classifyPattern {
            analysis.onVerdict = { [weak self, weak analysis] verdict, summary in
                guard let self else { return }
                let onDevice = analysis?.engine == .onDevice
                // A single verdict classifies the event's pattern unless you already decided it
                // (never Safe for a high-risk pattern: see SignatureStore.suggest).
                self.signatures.suggest(SignatureStatus(verdict: verdict), key: key,
                                        source: onDevice ? "on-device" : "claude", note: summary)
            }
        }
        return analysis
    }

    private func presentAskAI(_ analysis: AIAnalysis, title: String, story: Story?) {
        let window = SecondaryWindow.make(title: title, size: NSSize(width: 780, height: 820),
                                          root: AskAIView(analysis: analysis, story: story))
        let closing = ObjectIdentifier(window)            // which window: the notification itself stays on its side
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                analysis.cancel()
                self?.askWindows.removeAll { ObjectIdentifier($0) == closing }
            }
        }
        askWindows.append(window)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Ask AI about a coding-agent session: everything it ran, read, wrote and reached, and what was worth a look.
    func openAskAI(forAgent session: AgentSession, events: [ActivityEvent], said: [TranscriptEntry] = []) {
        let review = AgentReview(session: session, events: events, said: said)
        let window = SecondaryWindow.make(title: "Ask AI: \(session.agent.short) · \(session.topic)", size: NSSize(width: 780, height: 820),
                                          root: AgentReviewView(review: review, analysis: review.analysis))
        let closing = ObjectIdentifier(window)            // which window: the notification itself stays on its side
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                review.analysis.cancel()
                self?.askWindows.removeAll { ObjectIdentifier($0) == closing }
            }
        }
        askWindows.append(window)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Watch Closely: records what the event's process (and what it starts) does, in its own window.
    func openWatch(for event: ActivityEvent, seconds: Double = 60) {
        let path = event.kind == .exec ? event.target : event.proc
        let session = WatchSession(pid: event.pid, name: event.name, path: path.isEmpty ? ProcessList.path(event.pid) : path,
                                   seconds: seconds)
        session.send = AppPaths.isDemo ? { _ in true } : { [weak self] watch in self?.model.sendWatch(watch) ?? false }
        session.requestProcesses = { [weak self] in self?.model.requestProcesses() ?? false }
        let window = SecondaryWindow.make(title: "Watch Closely: \(event.name)", size: NSSize(width: 820, height: 860),
                                          root: WatchView(session: session))
        let id = session.id
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let w = self.watches.removeValue(forKey: id) else { return }
                if w.session.isRecording { w.session.stop() }
                w.session.analysis?.cancel()
            }
        }
        watches[id] = (session, window)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        session.start()
    }

    func openActivityWindow(fullScreen: Bool) {
        let window = activityWindow ?? makeActivityWindow()
        activityWindow = window
        // A regular app gets a Dock icon and Cmd-Tab entry, which full screen relies on.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        updateUIVisibility()
        if fullScreen && !window.styleMask.contains(.fullScreen) {
            DispatchQueue.main.async { window.toggleFullScreen(nil) }
        }
    }

    func makeActivityWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Hostwatch"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenPrimary]
        // Hosting controller bridges the SwiftUI .toolbar/.searchable/title into a native,
        // unified Liquid Glass toolbar.
        let host = NSHostingController(rootView: ActivityWindowView(model: model, stories: stories, domains: domains, networkState: networkState, incoming: networkMap.badge, firewall: firewall, rulesTab: rulesTab, vitals: vitals, heavyStrip: heavyStrip, intel: intel, sheets: sheets, rules: ruleBook, baseline: baseline, collector: collector, alerts: criticalAlerts, history: history,
                                                                   signatures: signatures, classifier: classifier, travel: travel, metrics: metrics, running: running, actions: actions, packages: packages,
                                                                   decisions: decisions, agentDesk: agentDesk, assistant: assistant, assistantPanel: assistant.panel, assistantSettings: assistant.settings).hostwatchStyle())
        host.sceneBridgingOptions = [.toolbars, .title]
        // The window sizes itself, never from SwiftUI: `.minSize` measured the whole tree, all five attached tabs,
        // after every update (a tenth of each tab switch), and the default resized the window to each tab's preferred
        // size. The minimum is fixed: ActivityWindowView's frame says 1,240 × 720.
        host.sizingOptions = []
        window.contentViewController = host
        window.contentMinSize = ActivityWindowView.minSize
        // Also as constraints: the hosting view resets contentMinSize, and the window then went down to a few hundred
        // points, where every page breaks.
        let least = ActivityWindowView.minSize
        NSLayoutConstraint.activate([host.view.widthAnchor.constraint(greaterThanOrEqualToConstant: least.width),
                                     host.view.heightAnchor.constraint(greaterThanOrEqualToConstant: least.height)])
        window.toolbarStyle = .unified
        // Roomier than the smallest on a first start (macOS keeps it on a smaller screen).
        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        window.setContentSize(NSSize(width: max(1240, min(1360, screen.width)), height: max(720, min(840, screen.height - 60))))
        window.setFrameAutosaveName("HostwatchActivity")
        // A frame saved while the minimum didn't hold comes back as it was: grow it to the minimum.
        let content = window.contentRect(forFrameRect: window.frame).size
        if content.width < least.width || content.height < least.height {
            window.setContentSize(NSSize(width: max(content.width, least.width), height: max(content.height, least.height)))
        }
        window.center()
        window.delegate = self
        return window
    }

    // The overlay would only duplicate the full-screen window, so hide it there.
    func windowDidEnterFullScreen(_ notification: Notification) {
        guard notification.object as? NSWindow === activityWindow else { return }
        activityFullScreen = true
        refreshOverlayVisibility()
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        guard notification.object as? NSWindow === activityWindow else { return }
        activityFullScreen = false
        refreshOverlayVisibility()
    }

    // Minimizing changes the window's occlusion mid-animation, and flipping `windowShown` then rebuilt the whole
    // window while the Dock animated it. The flip waits until the window is in the Dock, and on the way back until
    // it is out. Its look is held meanwhile (SteadyActivity), so resigning and becoming key update nothing.
    func windowWillMiniaturize(_ notification: Notification) {
        guard notification.object as? NSWindow === activityWindow else { return }
        activityMiniaturizing = true
        WindowActivity.main.settling = true
    }

    func windowDidMiniaturize(_ notification: Notification) {
        guard notification.object as? NSWindow === activityWindow else { return }
        activityMiniaturizing = false
        updateUIVisibility()
        activityInDock = true
        updatePresence()
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        guard notification.object as? NSWindow === activityWindow else { return }
        activityInDock = false
        // After the frame the Dock's animation ends on: the tab comes back to life in the window, not during it.
        DispatchQueue.main.async { [weak self] in
            self?.updateUIVisibility()
            WindowActivity.main.settling = false
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === activityWindow else { return }
        activityInDock = false                                                   // closed from the Dock
        WindowActivity.main.settling = false
        DispatchQueue.main.async { [weak self] in self?.updateUIVisibility() }   // after it's gone
        activityFullScreen = false
        refreshOverlayVisibility()
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: Termination

    /// Quitting from anywhere (menu, overlay ×, full-screen Quit, Cmd-Q) stops
    /// the collector we started before the app exits.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        protection.releaseAll()
        agentDesk.pause.releaseAll()
        history.stop()
        signatures.save(sync: true)
        stories.save()
        domains.save()
        networkMap.save(sync: true)
        firewall.save()
        protection.save(sync: true)
        // A background service keeps running after the app quits: nothing to stop, but it is told this is a quit,
        // so it ends the holds instead of keeping them as for a Hostwatch that was ended (ADR 0029).
        let stopsCollector = collector.isRunning && !collector.usesDaemon
        guard !terminating, stopsCollector || model.connected else { return .terminateNow }
        terminating = true
        model.sendGuardBye { [weak self] in
            guard let self else { return }
            if stopsCollector { self.collector.stop(via: self.model) { [weak self] in self?.replyToTerminate() } }
            else { self.replyToTerminate() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.replyToTerminate() }
        return .terminateLater
    }

    private func replyToTerminate() {
        guard !terminateReplied else { return }
        terminateReplied = true
        NSApp.reply(toApplicationShouldTerminate: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
