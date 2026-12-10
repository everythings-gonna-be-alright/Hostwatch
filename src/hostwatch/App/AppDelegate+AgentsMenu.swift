import AppKit

/// Settings ▸ General ▸ Show agents in the menu bar menu. Off until you turn it on: they are in Events ▸ Agents anyway.
enum AgentsInMenuBar {
    static let key = "agentsInMenuBar"
    static func isOn(_ defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: key) }
}

/// The agents in the menus: the running ones in the menu bar, and View ▸ Agent View, where the keys of Events ▸ Agents
/// can be found.
extension AppDelegate {
    /// ⌥1 to ⌥4 and ⌥⌘N.
    func agentViewMenuItem() -> NSMenuItem {
        let holder = NSMenuItem(title: "Agent View", action: nil, keyEquivalent: "")
        let menu = NSMenu()
        for page in AgentPage.allCases {
            let mi = item(page.title, #selector(showAgentPage(_:)), key: "\(page.rawValue)", modifiers: .option)
            mi.representedObject = page.rawValue
            menu.addItem(mi)
        }
        menu.addItem(.separator())
        menu.addItem(item("Go to Needs a Look", #selector(goToNeedsALook), key: "n", modifiers: [.command, .option]))
        holder.submenu = menu
        return holder
    }

    /// The running agents, in the menu bar when you want them there: who works, who waits for you, what needs a look. Each opens to Pause and Stop.
    func addAgents(to menu: NSMenu) {
        guard AgentsInMenuBar.isOn() else { return }
        let running = AgentSessionOrder.newest.sorted(sessions.shown)
        guard !running.isEmpty else { return }
        let now = Date()
        menu.addItem(.sectionHeader(title: "Agents"))
        for s in running.prefix(Self.agentsInMenu) {
            let doing = agentDesk.doing(s, now: now), paused = agentDesk.pause.isPaused(s.id)
            let words = AgentBrief.menu(s, doing, now: now)
            let mi = NSMenuItem(title: words.title, action: nil, keyEquivalent: "")
            mi.subtitle = words.subtitle
            mi.toolTip = s.tooltip
            mi.image = paused ? symbol("pause.fill", color: .systemOrange)
                : s.warnings > 0 ? symbol("exclamationmark.triangle.fill", color: .systemOrange)
                : AgentBrief.isWorking(doing) ? symbol("circle.fill", color: .labelColor) : symbol("circle", color: .secondaryLabelColor)
            let sub = NSMenu()
            func add(_ title: String, _ action: Selector, _ symbol: String) -> NSMenuItem {
                let one = item(title, action, symbol: symbol)
                one.representedObject = s.id
                sub.addItem(one)
                return one
            }
            _ = add("Open Session", #selector(openAgentItem(_:)), "sparkles")
            _ = add("Show Changes", #selector(openAgentChangesItem(_:)), AgentPage.changes.symbol)
            sub.addItem(.separator())
            _ = add(paused ? "Resume" : "Pause", #selector(pauseAgentItem(_:)), paused ? "play.fill" : "pause.fill")
            _ = add("Stop…", #selector(stopAgentItem(_:)), "stop.fill")
            mi.submenu = sub
            menu.addItem(mi)
        }
        if running.count > Self.agentsInMenu {
            menu.addItem(item("All \(running.count) Sessions…", #selector(openAllAgents), symbol: "square.grid.2x2"))
        }
        menu.addItem(.separator())
    }

    static let agentsInMenu = 6

    private func agent(_ sender: NSMenuItem) -> AgentSession? { (sender.representedObject as? Int).flatMap { sessions.session($0) } }
    @objc func openAgentItem(_ sender: NSMenuItem) { if let s = agent(sender) { openAgent(s.id) } }
    @objc func openAgentChangesItem(_ sender: NSMenuItem) {
        guard let s = agent(sender) else { return }
        openAgent(s.id)
        agentDesk.wantedPage = .changes
    }
    @objc func pauseAgentItem(_ sender: NSMenuItem) {
        guard let s = agent(sender), s.isLive, !agentDesk.pause.stopping.contains(s.id) else { return }
        agentDesk.pauseOrResume(s)
        // What went wrong shows on the session's page: from the menu it would go unseen.
        if agentDesk.pause.problem[s.id] != nil { openAgent(s.id) }
    }
    @objc func stopAgentItem(_ sender: NSMenuItem) {
        guard let s = agent(sender), s.isLive else { return }
        NSApp.activate(ignoringOtherApps: true)                         // the question needs to be in front
        agentDesk.askToStop(s)
    }
    @objc func openAllAgents() {
        openActivityWindow(fullScreen: false)
        model.windowTab = 0
        running.agentsShowing = true
        agentDesk.wantedAll = true
    }

    var agentsOnScreen: Bool { running.agentsShowing && model.windowTab == 0 && activityWindow?.isKeyWindow == true }

    func validateAgentItem(_ mi: NSMenuItem) -> Bool? {
        switch mi.action {
        case #selector(showAgentPage(_:)):
            // While you type, ⌥1 to ⌥4 are characters on many keyboards (@ and # on a Spanish one).
            return agentsOnScreen && !(activityWindow?.firstResponder is NSText)
        case #selector(goToNeedsALook): return agentsOnScreen
        default: return nil
        }
    }

    @objc func showAgentPage(_ sender: NSMenuItem) { agentDesk.wantedPage = (sender.representedObject as? Int).flatMap(AgentPage.init) }
    @objc func goToNeedsALook() { agentDesk.wantedLook = true }
}
