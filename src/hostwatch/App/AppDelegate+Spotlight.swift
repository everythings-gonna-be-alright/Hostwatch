import AppKit
import Darwin

/// The assistant points at something: its page opens, what hid it goes (a search, a filter), and it is lit there.
extension AppDelegate {
    /// What was lit, in words. Nil when none of it is there now.
    func highlight(_ what: AssistantHighlight) -> String? {
        guard let (lit, words) = show(what) else { return nil }
        Spotlight.shared.show(lit)
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: "Highlighted \(words)", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        return words
    }

    private func show(_ what: AssistantHighlight) -> (AssistantHighlight, String)? {
        func count(_ n: Int, _ one: String, _ many: String) -> String { n == 1 ? one : "\(n) \(many)" }
        switch what {
        case .processes(let pids, let by):
            let here = pids.filter { kill(pid_t($0), 0) == 0 || errno == EPERM }
            guard !here.isEmpty else { return nil }
            switch by {
            case "cpu": running.sortOrder = [KeyPathComparator(\RunningRow.cpu, order: .reverse)]
            case "memory": running.sortOrder = [KeyPathComparator(\RunningRow.mem, order: .reverse)]
            case "disk": running.sortOrder = [KeyPathComparator(\RunningRow.writeRate, order: .reverse)]
            default: break
            }
            _ = openPlace(.runningNow, search: "")
            return (.processes(here, by: by), count(here.count, "process \(here[0])", "processes") + " in Running Now")
        case .patterns(let search):
            let q = search.lowercased()
            let keys = signatures.allEntries.filter { "\($0.process) \($0.pattern)".lowercased().contains(q) }.map(\.id)
            return showPatterns(keys, title: "Found by the assistant: \(search)")
        case .patternKeys(let keys):
            return showPatterns(keys.filter { signatures.entry($0) != nil }, title: "Shown by the assistant")
        case .domains(let names):
            let here = names.filter { domains.records[$0] != nil }
            guard !here.isEmpty else { return nil }
            networkState.mode = .list
            networkState.filter = .all
            networkState.selection = Set(here.map { "d:" + $0 })
            _ = openPlace(.network, search: "")
            return (.domains(here), count(here.count, here[0], "domains") + " in Network")
        case .stories(let ids):
            let here = ids.compactMap(assistantStory)
            guard !here.isEmpty else { return nil }
            _ = openPlace(.stories, search: "")
            return (.stories(here.map { $0.id.uuidString.lowercased() }), count(here.count, "the story \(here[0].title)", "stories"))
        case .agents(let pids):
            let here = pids.compactMap { sessions.session($0) }
            guard !here.isEmpty else { return nil }
            _ = openPlace(.agents, search: "")
            agentDesk.wantedAll = true
            return (.agents(here.map(\.id)), count(here.count, "the session \(here[0].topic)", "agent sessions"))
        case .device(let address):
            guard let device = networkMap.device(forIP: address) else { return nil }
            networkState.mode = .map
            _ = openPlace(.network, search: "")
            networkState.mapState.allOf = nil
            networkState.mapState.selection = "dev:" + device.mac
            return (what, "\(device.title) on the network map")
        case .element(let element):
            // On its Settings page, in the toolbar of the window that is open, or on its own page.
            if let page = SettingsPage.of(element) {
                openSettings(page)
                return (what, "\(element.title) in Settings ▸ \(page.title)")
            }
            if let place = element.place { _ = openPlace(place, search: "") } else { openActivityWindow(fullScreen: false) }
            return (what, element.place.map { "\(element.title) in \($0.title)" } ?? "\(element.title) in the toolbar")
        }
    }

    /// Patterns shows exactly these, selected, as its own Show buttons do.
    private func showPatterns(_ keys: [String], title: String) -> (AssistantHighlight, String)? {
        guard !keys.isEmpty else { return nil }
        _ = openPlace(.patterns, search: "")
        signatures.scope = .init(title: title, keys: Set(keys))
        signatures.selection = Set(keys)
        return (.patternKeys(keys), keys.count == 1 ? "1 pattern" : "\(keys.count) patterns")
    }
}
