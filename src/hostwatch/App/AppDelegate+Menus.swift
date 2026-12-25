import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

extension AppDelegate {
    // MARK: Menu bar

    func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = MenuBarIcon.image
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    /// The tray menu: a glance and a few quick actions. Settings live in the Settings window,
    /// commands in the app's menu bar, row actions on right-click.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === statusItem?.menu else { return }
        menu.removeAllItems()

        let watching = model.connected ? "Live" : collector.isRunning ? "Starting…" : "Collector off"
        // Whether you're protected comes first, as in every security menu bar app: "Live · Protecting".
        let state = model.connected ? "\(watching) · \(protectionStatusTitle)" : watching
        var attention: [String] = []
        if stories.activeCount > 0 { attention.append("\(stories.activeCount) open \(stories.activeCount == 1 ? "story" : "stories")") }
        let highRisk = signatures.newHighRiskCount()
        if highRisk > 0 { attention.append("\(highRisk) high-risk") }
        let status = NSMenuItem(title: ([state] + attention).joined(separator: " · "), action: nil, keyEquivalent: "")
        status.image = symbol("circle.fill", color: protection.paused ? .systemYellow : model.connected ? .systemGreen : .systemOrange)
        status.isEnabled = false
        menu.addItem(status)
        if firewall.fallback != nil {
            menu.addItem(item("Firewall turned itself to Watch…", #selector(openFirewallPane), symbol: "exclamationmark.triangle.fill"))
        }
        // Counts what it opens: known-bad matches in open stories this week (dismissed or deleted ones don't count).
        let knownBad = stories.openKnownBadMatches(since: Date().addingTimeInterval(-7 * 86400))
        if knownBad > 0 {
            menu.addItem(item("\(knownBad) known-bad \(knownBad == 1 ? "match" : "matches") this week…", #selector(openStories),
                              symbol: "xmark.octagon.fill"))
        }
        if intel.vulnerabilitiesEnabled, intel.unfixedCount > 0 {
            let n = intel.unfixedCount
            let title = intel.pendingUpdate != nil ? "A macOS update fixes \(n) exploited \(n == 1 ? "flaw" : "flaws")…"
                : "\(n) exploited macOS \(n == 1 ? "flaw" : "flaws") since your last update…"
            menu.addItem(item(title, #selector(showVulnerabilities), symbol: "exclamationmark.shield.fill"))
        }
        if claudeGuard.enabled, claudeGuard.status == .missing {
            menu.addItem(item("Claude Code guard was removed — Restore", #selector(restoreClaudeGuard),
                              symbol: "exclamationmark.shield.fill"))
        }
        if claudeGuard.recentBlocked > 0 {
            let n = claudeGuard.recentBlocked
            menu.addItem(item("Claude Code: \(n) \(n == 1 ? "action" : "actions") blocked today…", #selector(openGuardLog),
                              symbol: "xmark.shield.fill"))
        }
        if case .learning = baseline.phase {
            let learning = NSMenuItem(title: baseline.statusText, action: nil, keyEquivalent: "")
            learning.image = symbol("hourglass")
            learning.isEnabled = false
            menu.addItem(learning)
        }
        if let release = updates.available {
            menu.addItem(item("\(release.name) Available…", #selector(showAvailableUpdate),
                              symbol: "arrow.down.circle.fill"))
        }
        if !collector.isRunning, !model.connected {
            let start = item("Start Collector…", #selector(toggleCollector), symbol: "play.circle")
            start.isEnabled = collector.state != .starting
            menu.addItem(start)
        }
        menu.addItem(.separator())
        addAgents(to: menu)

        menu.addItem(item("Open Hostwatch", #selector(openWindowed), key: "o", symbol: "macwindow"))
        if assistant.settings.enabled { menu.addItem(item("Ask Hostwatch…", #selector(askHostwatch), symbol: "sparkles")) }
        // Doors into the window, without counters: 1,068 New patterns or 161 new domains aren't tasks (the tabs show
        // what needs you).
        menu.addItem(item("Stories", #selector(openStories), symbol: "point.3.connected.trianglepath.dotted"))
        menu.addItem(item("Patterns", #selector(openPatterns), symbol: "square.stack.3d.up"))
        menu.addItem(item("Protection", #selector(openProtectionOverview), symbol: "shield.lefthalf.filled"))
        let domainsItem = item("Network", #selector(openDomains), symbol: "network.badge.shield.half.filled")
        domainsItem.toolTip = "Firewall and domains"
        // Someone tried to connect to this Mac: worth a look, as on the Network tab.
        if networkMap.badge.count > 0 {
            domainsItem.badge = NSMenuItemBadge(count: networkMap.badge.count)
            domainsItem.toolTip = "\(networkMap.badge.count) tried to connect to this Mac"
        }
        menu.addItem(domainsItem)
        menu.addItem(.separator())

        // A pause always ends by itself: a tray click must never leave the Mac unprotected until someone remembers.
        if protection.paused {
            menu.addItem(item("Resume Protection", #selector(resumeProtection), symbol: "play.fill"))
        } else if protection.state(network: firewall.mode) != .off {
            let pause = NSMenuItem(title: "Pause Protection", action: nil, keyEquivalent: "")
            pause.image = NSImage(systemSymbolName: "pause.fill", accessibilityDescription: nil)
            pause.submenu = pauseSubmenu()
            menu.addItem(pause)
        }
        let hud = item("Show HUD", #selector(toggleOverlay), key: "h", modifiers: [.control, .option, .command])
        hud.state = model.overlayEnabled ? .on : .off
        menu.addItem(hud)
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(showSettings), key: ","))
        menu.addItem(item("Quit Hostwatch", #selector(quit), key: "q"))
    }

    // MARK: App menu bar

    /// Shown while a Hostwatch window makes the app regular.
    func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [NSMenuItem]) {
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            holder.submenu = menu
            main.addItem(holder)
        }
        func std(_ title: String, _ action: Selector, _ key: String = "",
                 _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
            mi.keyEquivalentModifierMask = mods
            return mi
        }
        func tagged(_ mi: NSMenuItem, _ value: Any) -> NSMenuItem { mi.representedObject = value; return mi }

        let hideOthers = std("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
        submenu("Hostwatch", [
            std("About Hostwatch", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            item("Check for Updates…", #selector(checkForUpdates)),
            .separator(),
            item("Settings…", #selector(showSettings), key: ","),
            .separator(),
            std("Hide Hostwatch", #selector(NSApplication.hide(_:)), "h"),
            hideOthers,
            std("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            std("Quit Hostwatch", #selector(NSApplication.terminate(_:)), "q"),
        ])
        submenu("File", [
            item("Export Events…", #selector(exportEvents), key: "e", modifiers: [.command, .shift]),
            .separator(),
            std("Close Window", #selector(NSWindow.performClose(_:)), "w"),
        ])
        submenu("Edit", [
            std("Undo", Selector(("undo:")), "z"),
            std("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            std("Cut", #selector(NSText.cut(_:)), "x"),
            std("Copy", #selector(NSText.copy(_:)), "c"),
            std("Paste", #selector(NSText.paste(_:)), "v"),
            std("Select All", #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            item("Find", #selector(focusSearch), key: "f"),
        ])

        // Shown in this order (⌘1–⌘5); the tag is the window tab's index.
        let tabs = [("Events", 0), ("Patterns", 1), ("Protection", 4), ("Stories", 2), ("Network", 3)].enumerated().map { i, tab in
            tagged(item(tab.0, #selector(showTab(_:)), key: "\(i + 1)"), tab.1)
        }
        let kinds = EventKind.allCases.map { tagged(item($0.title, #selector(toggleKindItem(_:))), $0.rawValue) }
        // View: how the window shows things. Filters belong to one tab each, so they're enabled only there.
        let show = NSMenuItem(title: "Show", action: nil, keyEquivalent: "")
        let showMenu = NSMenu()
        kinds.forEach(showMenu.addItem)
        showMenu.addItem(.separator())
        for f in SignatureFilter.allCases { showMenu.addItem(tagged(item(f.title, #selector(setFilter(_:))), f.rawValue)) }
        show.submenu = showMenu
        submenu("View", tabs + [
            .separator(),
            item("Collapse Sidebar", #selector(toggleSidebar), key: "s", modifiers: [.control, .command]),
            item("Two-Line Rows", #selector(toggleTwoLineRows)),
            item("Running Now", #selector(toggleRunningNow), key: "r", modifiers: [.command, .option]),
            item("Agents", #selector(toggleAgents), key: "g", modifiers: [.command, .option]),
            agentViewMenuItem(),
            assistantMenuItem,
            fullAssistantMenuItem,
            speakMenuItem,
            show,
            .separator(),
            item("Show HUD", #selector(toggleOverlay), key: "h", modifiers: [.control, .option, .command]),
            std("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        // History: moving through time, and the list itself. Pausing the list never pauses detection.
        submenu("History", [
            item("Time Travel", #selector(toggleTimeTravel), key: "t", modifiers: [.command, .option]),
            item("Earlier", #selector(timeTravelEarlier), key: "["),
            item("Later", #selector(timeTravelLater), key: "]"),
            item("Back to Now", #selector(backToNow)),
            .separator(),
            item("Pause List", #selector(togglePause), key: "p", modifiers: [.command, .option]),
            item("Clear List", #selector(clearEvents), key: "k"),
        ])
        // Selection: what you do to the selected events or patterns, named for what it acts on.
        let markAs = NSMenuItem(title: "Mark As", action: nil, keyEquivalent: "")
        let marks = NSMenu()
        for status in SignatureStatus.allCases { marks.addItem(tagged(item(status.title, #selector(markSelection(_:))), status.rawValue)) }
        markAs.submenu = marks
        submenu("Selection", [
            item("Ask AI…", #selector(askAboutSelection), key: "\r"),
            item("Watch Closely…", #selector(watchSelection), key: "w", modifiers: [.command, .option]),
            item("Show Launch Chain", #selector(launchChainOfSelection), key: "l", modifiers: [.command, .option]),
            .separator(),
            markAs,
            item("Pattern Composer…", #selector(openComposer), key: "p", modifiers: [.command, .shift]),
            item("Stop Watching…", #selector(excludeSelection)),
        ])
        submenu("Protection", protectionMenuItems())
        let windowMenu = NSMenu(title: "Window")
        [std("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
         std("Zoom", #selector(NSWindow.performZoom(_:))),
         .separator(),
         item("Hostwatch", #selector(openWindowed), key: "0"),
         .separator(),
         std("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)))].forEach(windowMenu.addItem)
        let windowHolder = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
        windowHolder.submenu = windowMenu
        main.addItem(windowHolder)
        NSApp.windowsMenu = windowMenu
        let helpMenu = NSMenu(title: "Help")
        [item("Hostwatch Help", #selector(openHelp)),
         item("Welcome Guide", #selector(showWelcomeGuide)),
         .separator(),
         item("Threat Model and Coverage", #selector(openThreatModel)),
         .separator(),
         item("Collector Log", #selector(showCollectorLog)),
         item("Full Disk Access Settings…", #selector(openFDA))].forEach(helpMenu.addItem)
        let helpHolder = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
        helpHolder.submenu = helpMenu
        main.addItem(helpHolder)
        NSApp.helpMenu = helpMenu
        return main
    }

    /// Checkmarks, titles and enabled state for menu items, at the moment a menu opens.
    func validateMenuItem(_ mi: NSMenuItem) -> Bool {
        if let answer = validateProtectionItem(mi) ?? validateAgentItem(mi) { return answer }
        switch mi.action {
        case #selector(showTab(_:)):
            mi.state = activityWindow?.isVisible == true && model.windowTab == mi.representedObject as? Int ? .on : .off
        case #selector(setFilter(_:)):
            mi.state = model.signatureFilter.rawValue == mi.representedObject as? String ? .on : .off
            return model.windowTab == 1                                         // a Patterns filter
        case #selector(backToNow):
            return travel.active
        case #selector(toggleSidebar):
            let shown = agentsSidebarHere ? AgentsView.sidebarOpen : rulesTab.sidebarShown(model.windowTab)
            mi.title = shown ? "Collapse Sidebar" : "Expand Sidebar"
            return agentsSidebarHere || RulesTabState.hasSidebar(model.windowTab)
        case #selector(toggleTwoLineRows):
            mi.state = UserDefaults.sealed.object(forKey: PatternsView.twoLineKey) as? Bool ?? true ? .on : .off
            return model.windowTab == 1
        case #selector(focusSearch):
            return ToolbarSearchField.current?.window != nil && model.windowTab != 4
        case #selector(exportEvents):
            return !model.history.isEmpty
        case #selector(launchChainOfSelection):
            return hasSelectedEvents && selectedEvents.count == 1
        case #selector(toggleKindItem(_:)):
            mi.state = model.visibleKinds.contains { $0.rawValue == mi.representedObject as? String } ? .on : .off
            return model.windowTab == 0                                         // an Events filter
        case #selector(toggleOverlay):
            mi.state = model.overlayEnabled ? .on : .off
        case #selector(toggleTimeTravel):
            mi.state = travel.active ? .on : .off
        case #selector(timeTravelEarlier), #selector(timeTravelLater):
            return travel.active
        case #selector(clearEvents):
            return !travel.active
        case #selector(toggleRunningNow):
            mi.state = running.showing && model.windowTab == 0 ? .on : .off
        case #selector(toggleAgents):
            mi.state = running.agentsShowing && model.windowTab == 0 ? .on : .off
        case #selector(toggleAssistant):
            mi.state = assistant.panel.shown && activityWindow?.isVisible == true ? .on : .off
        case #selector(toggleFullAssistant):
            mi.state = assistant.panel.shown && assistant.panel.full && activityWindow?.isVisible == true ? .on : .off
        case #selector(togglePause):
            mi.title = model.paused ? "Resume List" : "Pause List"
        case #selector(toggleCollector):
            if mi.menu !== statusItem?.menu {
                mi.title = collector.isRunning ? "Stop Collector" : "Start Collector…"
            }
            return collector.state != .starting && (collector.isRunning || !model.connected)
        case #selector(checkForUpdates):
            return !updates.checking
        case #selector(askAboutSelection), #selector(markSelection(_:)), #selector(excludeSelection), #selector(watchSelection):
            // Asked for every item each time a menu opens: whether anything is selected, not the events themselves
            // (after ⌘A, a filter over the whole history per item).
            return hasSelectedEvents || (model.windowTab == 1 && !signatures.selection.isEmpty
                                               && mi.action == #selector(markSelection(_:)))
        default:
            break
        }
        return true
    }

    var hasSelectedEvents: Bool {
        activityWindow?.isKeyWindow == true && model.windowTab == 0 && !model.eventSelection.isEmpty
    }

    /// Events selected in the Events tab (newest first).
    var selectedEvents: [ActivityEvent] {
        guard activityWindow?.isKeyWindow == true, model.windowTab == 0, !model.eventSelection.isEmpty else { return [] }
        return model.history.filter { model.eventSelection.contains($0.id) }
    }

    @objc func showTab(_ sender: NSMenuItem) {
        guard let tab = sender.representedObject as? Int else { return }
        model.windowTab = tab
        openActivityWindow(fullScreen: false)
    }

    @objc func setFilter(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let f = SignatureFilter(rawValue: raw) else { return }
        model.signatureFilter = f
    }

    @objc func toggleKindItem(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let kind = EventKind(rawValue: raw) else { return }
        model.toggle(kind)
    }

    @objc func askAboutSelection() {
        guard let first = selectedEvents.first else { return }
        openAskAI(for: first)
    }

    @objc func watchSelection() {
        guard let first = selectedEvents.first else { return }
        openWatch(for: first)
    }

    @objc func markSelection(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let status = SignatureStatus(rawValue: raw) else { return }
        let keys = model.windowTab == 1 ? signatures.keys(forSelection: signatures.selection) : selectedEvents.map(\.signatureKey)
        signatures.mark(status, keys: Array(Set(keys)))
    }

    /// Asks what of the selected event not to watch (Protection, ADR 0028).
    @objc func excludeSelection() {
        guard let e = selectedEvents.first else { return }
        let alert = NSAlert()
        alert.messageText = "Stop Watching \(e.name)?"
        alert.informativeText = "What isn't watched isn't recorded or judged: no patterns, stories or alerts. Change it "
            + "any time in Protection: the Overview's Programs not watched, and Not watched in Files and Network."
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 360, height: 26), pullsDown: false)
        for (title, pattern) in e.exclusionSuggestions {
            popup.addItem(withTitle: title)
            popup.lastItem?.representedObject = pattern
        }
        alert.accessoryView = popup
        alert.addButton(withTitle: "Stop Watching")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn,
              let pattern = popup.selectedItem?.representedObject as? String else { return }
        model.addExclusion(pattern)
    }

    @objc func toggleRunningNow() {
        model.windowTab = 0                   // in Time Travel: what was running at the playhead
        running.showing.toggle()
        openActivityWindow(fullScreen: false)
    }

    /// Events ▸ Agents: what each coding agent does.
    @objc func toggleAgents() {
        model.windowTab = 0
        running.agentsShowing.toggle()
        openActivityWindow(fullScreen: false)
    }

    /// Running Now ▸ Show Spawn in Timeline.
    func showSpawn(pid: Int, start: Date) {
        running.showing = false
        running.agentsShowing = false
        model.windowTab = 0
        openActivityWindow(fullScreen: false)
        travel.reveal(pid: pid, start: start)
    }

    @objc func toggleTimeTravel() {
        if travel.active { travel.exit(); return }
        // Running Now stays: it then shows the playhead's moment. The Network tab travels in place (its map).
        if model.windowTab != 3 || activityWindow?.isVisible != true { model.windowTab = 0 }
        openActivityWindow(fullScreen: false)
        travel.enter()
    }

    @objc func timeTravelEarlier() { travel.step(-1) }
    @objc func timeTravelLater() { travel.step(1) }

    /// Opens the Events tab in time travel, with `date` inside the shown slice.
    func showInTimeline(_ date: Date) {
        model.windowTab = 0
        openActivityWindow(fullScreen: false)
        travel.enter(at: date.addingTimeInterval(min(travel.span / 2, 60)))
    }

    /// A story's own events: only its processes, every status shown, with a bar that names the story and clears
    /// the filter. From the live list when its events are still there (a recent story), else in Time Travel at its
    /// start (which needs recorded history; leaving Time Travel clears the filter too).
    func showInTimeline(_ story: Story) {
        let pids = Set(story.steps.map(\.pid).filter { $0 > 0 })
        guard !pids.isEmpty else { return showInTimeline(story.firstSeen) }
        model.onlyPids = pids
        model.onlyStory = story.title
        model.signatureFilter = .all
        running.showing = false
        running.agentsShowing = false
        if model.history.contains(where: { pids.contains($0.pid) && $0.kind == .exec }) {
            if travel.active { travel.exit() }
            model.windowTab = 0
            openActivityWindow(fullScreen: false)
        } else {
            showInTimeline(story.firstSeen)
        }
    }

    @objc func checkForUpdates() { updates.checkAndReport() }

    @objc func showAvailableUpdate() {
        if let release = updates.available { updates.presentAvailable(release) }
    }

    @objc func showBaselineReport() { openBaselineReport() }

    @objc func showVulnerabilities() {
        openActivityWindow(fullScreen: false)
        sheets.showVulns = true
    }

    private static func when(_ ts: Double?) -> Date { ts.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil } ?? Date() }

    /// A domain's details: risk score, programs, connections, Ask AI.
    func openDomainDetails(_ domain: String) {
        let connections = model.history.filter {
            $0.kind == .net && ($0.registrableDomain == domain || $0.host == domain || $0.host.hasSuffix("." + domain))
        }
        // A destination the map knows only from its traffic, or one always blocked before anything resolved it, has
        // no record of its own: the details are drawn from its connections rather than the button doing nothing.
        let record = domains.records[domain] ?? DomainRecord(
            domain: domain, firstSeen: Self.when(connections.map(\.ts).filter { $0 > 0 }.min()),
            lastSeen: Self.when(connections.map(\.ts).max()),
            count: connections.count, programs: Array(Set(connections.map(\.name)).sorted().prefix(6)),
            hosts: Array(Set(connections.map(\.host).filter { !$0.isEmpty }).sorted().prefix(6)), baseline: false)
        let details = DomainDetails(record: record, connections: Array(connections.prefix(200)),
                                    knownBad: intel.reason(forDomain: domain))
        let window = SecondaryWindow.make(title: "Domain", size: NSSize(width: 780, height: 820), root: DomainDetailView(
            details: details, analysis: details.analysis, domains: domains,
            markKnown: { [weak self] known in self?.domains.setKnown([domain], known) },
            showInTimeline: { [weak self] date in self?.showInTimeline(date) }))
        let closing = ObjectIdentifier(window)            // which window: the notification itself stays on its side
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                details.analysis.cancel()
                self?.askWindows.removeAll { ObjectIdentifier($0) == closing }
            }
        }
        askWindows.append(window)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// The whole chain of a story, event by event (double-click a story).
    func openStoryDetails(_ story: Story) {
        let details = StoryDetails(story: story, historyDirectory: history.directory, live: model.history)
        let window = SecondaryWindow.make(title: "Story", size: NSSize(width: 820, height: 760)) { close in
            StoryDetailView(details: details, actions: actions,
                            dismiss: { [weak self] in self?.stories.dismiss(story.id); close() },
                            ignore: { [weak self] in self?.stories.notAThreat(story.id); close() })
        }
        let closing = ObjectIdentifier(window)            // which window: the notification itself stays on its side
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.askWindows.removeAll { ObjectIdentifier($0) == closing } }
        }
        askWindows.append(window)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// The baseline review is Patterns ▸ Needs You.
    func openBaselineReport() {
        rulesTab.open(.needsYou)
        model.windowTab = 1
        openActivityWindow(fullScreen: false)
    }

    @objc func showSettings() { openSettings(nil) }
    @objc func showAISettings() { openSettings(.models) }
    @objc func showCollectorLog() { collector.openLog() }

    func openSettings(_ page: SettingsPage?) { settings.show(page) }

    /// The firewall's settings live in Protection ▸ Network Firewall, with launch and file protection.
    @objc func openFirewallPane() {
        rulesTab.open(.firewall)
        model.windowTab = 4
        openActivityWindow(fullScreen: false)
    }

    @objc func openHelp() {
        // The docs on the website (built from docs/reference.md).
        if let url = URL(string: "https://everythings-gonna-be-alright.github.io/Hostwatch/docs/") {
            NSWorkspace.shared.open(url)
        }
    }

    func symbol(_ name: String, color: NSColor? = nil) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        guard let color else { return image }
        return image?.withSymbolConfiguration(.init(paletteColors: [color]).applying(.init(scale: .small)))
    }

    func item(_ title: String, _ action: Selector, key: String = "",
                      modifiers: NSEvent.ModifierFlags = .command, symbol name: String? = nil) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
        mi.keyEquivalentModifierMask = modifiers
        mi.target = self
        if let name { mi.image = NSImage(systemSymbolName: name, accessibilityDescription: nil) }
        return mi
    }

    // MARK: Actions

    @objc func toggleOverlay() { model.overlayEnabled.toggle() }

    @objc func resetOverlayFrame() {
        model.overlayScale = 1.0
        model.overlayWidth = 360
        model.overlayRows = 24
        guard let panel, let visible = NSScreen.main?.visibleFrame else { return }
        let size = overlaySize()
        panel.setFrame(NSRect(x: visible.maxX - size.width - 14, y: visible.maxY - size.height - 14,
                              width: size.width, height: size.height), display: true)
    }

    @objc func openPatterns() {
        rulesTab.open(.allPatterns)
        model.windowTab = 1
        openActivityWindow(fullScreen: false)
    }

    @objc func togglePause() { model.paused.toggle() }
    @objc func backToNow() { travel.exit() }
    @objc func toggleSidebar() {
        if agentsSidebarHere { AgentsView.sidebarOpen.toggle() } else { rulesTab.toggleSidebar(model.windowTab) }
    }
    /// Events ▸ Agents has a sidebar of its own: the sessions.
    private var agentsSidebarHere: Bool { model.windowTab == 0 && running.agentsShowing }
    @objc func toggleTwoLineRows() {
        let on = UserDefaults.sealed.object(forKey: PatternsView.twoLineKey) as? Bool ?? true
        UserDefaults.sealed.set(!on, forKey: PatternsView.twoLineKey)
    }
    /// Edit ▸ Find: the window's search field, on the tabs that have one.
    @objc func focusSearch() {
        guard let field = ToolbarSearchField.current, let window = field.window else { return }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(field)
    }
    @objc func launchChainOfSelection() {
        guard let e = selectedEvents.first else { return }
        showLaunchChain(for: e)
    }
    @objc func openThreatModel() {
        if let url = URL(string: "https://hostwatch.tech/docs/threat-model.html") { NSWorkspace.shared.open(url) }
    }
    @objc func clearEvents() { model.clear() }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func openFullScreen() { openActivityWindow(fullScreen: true) }
    @objc func openWindowed() { openActivityWindow(fullScreen: false) }
    /// Not granted yet: the window with the steps. System Settings alone doesn't say them.
    @objc func openFDA() {
        if Collector.appearsToHaveFullDiskAccess { Collector.openFullDiskAccessSettings() } else { showFullDiskAccessAlert(afterFailure: false) }
    }

    @objc func toggleCollector() {
        guard collector.isRunning else { startCollector(); return }
        PresenceCheck.then("stop the collector") { [weak self] in
            guard let self, collector.isRunning else { return }
            collector.stop(via: model)
        }
    }

    /// The service is registered and waits in System Settings ▸ Login Items: say so, with the way there.
    func showServiceApproval() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Allow Hostwatch's collector in the background"
        alert.informativeText = "macOS lists Hostwatch's collector under System Settings ▸ General ▸ Login Items ▸ "
            + "Allow in the Background. Turn it on once: it then starts at boot as a background service and never asks for "
            + "your password at launch again."
        alert.addButton(withTitle: "Open Login Items…")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn { collector.daemon.openLoginItems() }
    }

    /// Checks Full Disk Access first so a missing grant doesn't cost a password prompt.
    func startCollector() {
        if Collector.appearsToHaveFullDiskAccess {
            collector.start()
        } else {
            showFullDiskAccessAlert(afterFailure: false)
        }
    }


    /// The Full Disk Access setup window (one at a time); it notices the grant by itself.
    func showFullDiskAccessAlert(afterFailure: Bool) {
        NSApp.activate(ignoringOtherApps: true)
        if let accessWindow { accessWindow.makeKeyAndOrderFront(nil); return }
        let setup = FullDiskAccessSetup(afterFailure: afterFailure)
        weak var shown: NSWindow?
        let close: () -> Void = { shown?.close() }
        let window = FullDiskAccessView.window(size: FullDiskAccessView.size(setup.page, mustAdd: setup.mustAdd), content: FullDiskAccessView.host(FullDiskAccessView(
            setup: setup,
            start: { [weak self] in close(); self?.collector.start(); self?.model.askSensorRetry() },
            close: close,
            startAnyway: afterFailure ? nil : { [weak self] in close(); self?.collector.start() })))
        shown = window
        window.center()
        setup.turned = { [weak window, mustAdd = setup.mustAdd] page in
            if let window { Self.place(window, for: page, size: FullDiskAccessView.size(page, mustAdd: mustAdd)) }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { setup.stop(); self?.accessWindow = nil }
        }
        accessWindow = window
        // In front of everything when it appears (even at login, before Hostwatch is the active app);
        // an ordinary window after that, so System Settings can come forward.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    /// The guide floats at the screen's edge, so its steps stay in view over System Settings. The other pages stand in
    /// the middle, as ordinary windows. Access given brings the last one to the front without taking the keyboard.
    private static func place(_ window: NSWindow, for page: FullDiskAccessSetup.Page, size: CGSize) {
        guard let screen = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
        window.level = page == .guide ? .floating : .normal
        let frame = page == .guide ? FullDiskAccessGuide.frame(size, on: screen)
            : CGRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2, width: size.width, height: size.height)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            window.setFrame(frame, display: true)
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                window.animator().setFrame(frame, display: true)
            }
        }
        if page == .ready { window.orderFrontRegardless() }
    }
}

extension NSMenuItem {
    func withTag(_ tag: Int) -> NSMenuItem { self.tag = tag; return self }
}

// MARK: Welcome guide

extension AppDelegate {
    static let welcomeShownKey = "welcomeGuideShown"

    /// The first launch shows the guide once, after the Full Disk Access window closes when that is up.
    func showWelcomeOnce() {
        guard !UserDefaults.sealed.bool(forKey: Self.welcomeShownKey) else { return }
        if let accessWindow, accessWindow.isVisible {
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: accessWindow, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.showWelcomeOnce() } }
            }
            return
        }
        UserDefaults.sealed.set(true, forKey: Self.welcomeShownKey)
        showWelcomeGuide()
    }

    /// Help ▸ Welcome Guide: the pages again, showing the settings as they are now.
    @objc func showWelcomeGuide() { openWelcomeGuide(start: 0) }

    func openWelcomeGuide(start: Int) {
        NSApp.activate(ignoringOtherApps: true)
        if let welcomeWindow { welcomeWindow.makeKeyAndOrderFront(nil); return }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 600),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.title = "Welcome to Hostwatch"
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let close: () -> Void = { [weak window] in window?.close() }
        window.contentView = NSHostingView(rootView: WelcomeGuideView(
            context: WelcomeContext(baseline: baseline, classifier: classifier, claudeGuard: claudeGuard, intel: intel,
                                    updates: updates, model: model),
            start: start, done: close).hostwatchStyle())
        window.center()
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.welcomeWindow = nil }
        }
        welcomeWindow = window
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }
}
