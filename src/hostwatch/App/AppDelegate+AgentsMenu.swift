import AppKit

/// The agents in the menus: View ▸ Agent View, where the keys of Events ▸ Agents can be found.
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

    private var agentsOnScreen: Bool { running.agentsShowing && model.windowTab == 0 && activityWindow?.isKeyWindow == true }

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
