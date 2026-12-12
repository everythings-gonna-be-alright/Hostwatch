import Combine
import Foundation

/// A button, switch or setting the assistant can point at. The raw values are what the model writes. Pointing is all
/// it can do: you press it.
enum AssistantElement: String, CaseIterable, Sendable {
    case timeTravel = "time_travel", pause, hud, settings, ask
    case patternComposer = "pattern_composer"
    case launchProtection = "launch_protection", fileProtection = "file_protection", networkProtection = "network_protection"
    case openAtLogin = "open_at_login", agentsInMenu = "agents_in_menu", collector, fullDiskAccess = "full_disk_access"
    case updates, urgentNotices = "urgent_notices", reset
    case notifications
    case showHUD = "show_hud", hudClickThrough = "hud_click_through", hudTextSize = "hud_text_size"
    case hold, trustDevelopers = "trust_developers", heavyProcesses = "heavy_processes", learningDay = "learning_day"
    case knownThreats = "known_threats", vulnerabilities = "macos_vulnerabilities"
    case aiEngine = "ai_engine", assistant, aiSuggestions = "ai_suggestions", acceptAI = "accept_ai", aiCheck = "ai_check"
    case claudeGuard = "claude_guard", mcpAccess = "mcp_access"
    case recordHistory = "record_history", historySize = "history_size", clearHistory = "clear_history"

    /// The page it is on. Nil for the window's toolbar, which every page has.
    var place: AssistantPlace? {
        switch self {
        case .timeTravel, .pause, .hud, .settings, .ask: nil
        case .patternComposer: .patterns
        case .launchProtection, .fileProtection, .networkProtection: .protection
        case .openAtLogin, .agentsInMenu, .collector, .fullDiskAccess, .updates, .urgentNotices, .reset: .settings
        case .notifications: .settingsNotifications
        case .showHUD, .hudClickThrough, .hudTextSize: .settingsHUD
        case .hold, .trustDevelopers, .heavyProcesses, .learningDay, .knownThreats, .vulnerabilities: .settingsDetection
        case .aiEngine, .assistant, .aiSuggestions, .acceptAI, .aiCheck, .claudeGuard, .mcpAccess: .settingsAI
        case .recordHistory, .historySize, .clearHistory: .settingsHistory
        }
    }

    /// Its name on screen.
    var title: String {
        switch self {
        case .timeTravel: "Time Travel"
        case .pause: "Pause"
        case .hud: "HUD"
        case .settings: "Settings"
        case .ask: "Chat"
        case .patternComposer: "Pattern Composer"
        case .launchProtection: "Launches"
        case .fileProtection: "Files"
        case .networkProtection: "Network"
        case .openAtLogin: "Open Hostwatch at login"
        case .agentsInMenu: "Show agents in the menu bar menu"
        case .collector: "Collector"
        case .fullDiskAccess: "Full Disk Access"
        case .updates: "Check for updates automatically"
        case .urgentNotices: "Show urgent security notices"
        case .reset: "Reset Hostwatch"
        case .notifications: "Allow notifications"
        case .showHUD: "Show HUD"
        case .hudClickThrough: "Click-through"
        case .hudTextSize: "Text size"
        case .hold: "Hold suspicious processes"
        case .trustDevelopers: "Trust new apps from developers you trust"
        case .heavyProcesses: "Highlight heavy processes in Events"
        case .learningDay: "Learning day"
        case .knownThreats: "Check against known threats"
        case .vulnerabilities: "Watch for exploited macOS vulnerabilities"
        case .aiEngine: "Engine"
        case .assistant: "Assistant"
        case .aiSuggestions: "Suggest for new patterns automatically"
        case .acceptAI: "Accept AI suggestions without asking"
        case .aiCheck: "Check new launches, file access and connections with AI first"
        case .claudeGuard: "Check Claude Code's actions before they run"
        case .mcpAccess: "Allow Claude Code to read Hostwatch data"
        case .recordHistory: "Record activity history"
        case .historySize: "Maximum size"
        case .clearHistory: "Clear History"
        }
    }
}

/// What to light up on its own page.
enum AssistantHighlight: Hashable, Sendable {
    case processes([Int], by: String)        // "cpu", "memory" or "disk" also sorts the list
    case patterns(search: String)
    case patternKeys([String])
    case domains([String])
    case stories([String])                   // ids or their starts
    case agents([Int])
    case device(String)                      // an address
    case element(AssistantElement)

    static let most = 50

    /// As the model writes it: the first of these it names. Nil when it names nothing that can exist.
    init?(_ values: [String: Any]) {
        func texts(_ key: String) -> [String] {
            let list = (values[key] as? [Any]) ?? values[key].map { [$0] } ?? []
            return list.prefix(Self.most).compactMap { ($0 as? String) ?? ($0 as? NSNumber)?.stringValue }
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        let pids = texts("processes").compactMap(Int.init).filter { $0 > 0 }
        let agents = texts("agents").compactMap(Int.init).filter { $0 > 0 }
        func known(_ kind: String, _ key: String) -> [AssistantTarget] { texts(key).compactMap { AssistantTarget(kind: kind, value: $0) } }
        let domains = known("domain", "domains").compactMap { if case .domain(let d) = $0 { d } else { nil } }
        let stories = known("story", "stories").compactMap { if case .story(let s) = $0 { s } else { nil } }
        if let raw = texts("element").first {
            guard let e = AssistantElement(rawValue: raw.lowercased()) else { return nil }
            self = .element(e)
        } else if !pids.isEmpty {
            let by = texts("sort").first?.lowercased() ?? ""
            self = .processes(pids, by: ["cpu", "memory", "disk"].contains(by) ? by : "")
        } else if let search = texts("patterns").first { self = .patterns(search: AssistantTools.plain(search, 120))
        } else if !domains.isEmpty { self = .domains(domains)
        } else if !stories.isEmpty { self = .stories(stories)
        } else if !agents.isEmpty { self = .agents(agents)
        } else if let address = texts("device").first, address.count <= 60 { self = .device(address)
        } else { return nil }
    }
}

/// What is lit now, for every view that can be: the rows, cards and controls look here whether it is them. It goes
/// out by itself.
@MainActor final class Spotlight: ObservableObject {
    static let shared = Spotlight()
    /// `at`: when it was lit, so its comet runs one lap from then wherever it is drawn.
    struct Shown: Equatable { var what: AssistantHighlight; var turn: Int; var at = Date() }

    @Published private(set) var shown: Shown?
    private var turn = 0
    private var out: Task<Void, Never>?
    static let lasts: Duration = .seconds(30)

    func show(_ what: AssistantHighlight) {
        turn += 1
        shown = Shown(what: what, turn: turn)
        out?.cancel()
        out = Task { [weak self] in
            try? await Task.sleep(for: Self.lasts)
            if !Task.isCancelled { self?.shown = nil }
        }
    }

    func clear() { out?.cancel(); shown = nil }

    func lights(process pid: Int) -> Bool { if case .processes(let pids, _)? = shown?.what { pids.contains(pid) } else { false } }
    func lights(domain: String) -> Bool { if case .domains(let d)? = shown?.what { d.contains(domain) } else { false } }
    func lights(agent pid: Int) -> Bool { if case .agents(let a)? = shown?.what { a.contains(pid) } else { false } }
    func lights(_ element: AssistantElement) -> Bool { shown?.what == .element(element) }
    func lights(story id: UUID) -> Bool {
        guard case .stories(let ids)? = shown?.what else { return false }
        let mine = id.uuidString.lowercased()
        return ids.contains { mine.hasPrefix($0) }
    }
}
