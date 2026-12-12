import Foundation

/// A page of Settings, in the sidebar's order. The raw value is kept (the last page, `HOSTWATCH_DEMO_PAGE`).
enum SettingsPage: Int, CaseIterable, Identifiable, Sendable {
    case overview, general, notifications, hud, history
    case holding, learning, threats
    case models, assistant, checks, agents

    var id: Int { rawValue }

    enum Group: String, CaseIterable, Sendable {
        case hostwatch = "Hostwatch", protection = "Protection", ai = "AI"
    }

    /// The sidebar heading it sits under. Overview stands alone on top.
    var group: Group? {
        switch self {
        case .overview: nil
        case .general, .notifications, .hud, .history: .hostwatch
        case .holding, .learning, .threats: .protection
        case .models, .assistant, .checks, .agents: .ai
        }
    }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .general: "General"
        case .notifications: "Notifications"
        case .hud: "HUD"
        case .history: "History"
        case .holding: "Holding and Alerts"
        case .learning: "Learning This Mac"
        case .threats: "Threat Lists"
        case .models: "Models"
        case .assistant: "Assistant and Voice"
        case .checks: "Checks and Suggestions"
        case .agents: "Coding Agents"
        }
    }

    /// One line under the page's name: what it covers.
    var subtitle: String {
        switch self {
        case .overview: "Whether this Mac is protected, and what needs you."
        case .general: "Startup, the collector, permissions and updates."
        case .notifications: "What Hostwatch tells you about, and how."
        case .hud: "The live strip of activity over your desktop."
        case .history: "What is recorded, how much, and where."
        case .holding: "Freezing what looks dangerous, and spotting heavy processes."
        case .learning: "How Hostwatch learns what is usual on this Mac."
        case .threats: "Known bad domains, servers, files and macOS flaws."
        case .models: "Who reads the evidence, and where it goes."
        case .assistant: "Ask Hostwatch in words, typed or spoken."
        case .checks: "AI checks before you're asked, and suggestions for new patterns."
        case .agents: "Claude Code's actions, and its read-only access to Hostwatch."
        }
    }

    var symbol: String {
        switch self {
        case .overview: "checkmark.shield.fill"
        case .general: "gearshape.fill"
        case .notifications: "bell.badge.fill"
        case .hud: "rectangle.inset.topright.filled"
        case .history: "clock.arrow.circlepath"
        case .holding: "hand.raised.fill"
        case .learning: "graduationcap.fill"
        case .threats: "exclamationmark.shield.fill"
        case .models: "cpu.fill"
        case .assistant: "bubble.left.and.text.bubble.right.fill"
        case .checks: "checklist"
        case .agents: "terminal.fill"
        }
    }

    static let savedKey = "settingsPage"
    static var saved: SettingsPage {
        SettingsPage(rawValue: UserDefaults.standard.integer(forKey: savedKey)) ?? .overview
    }

    /// The page a control the assistant points at is on. Nil when it isn't in Settings.
    static func of(_ element: AssistantElement) -> SettingsPage? {
        switch element {
        case .openAtLogin, .agentsInMenu, .collector, .fullDiskAccess, .updates, .urgentNotices, .reset: .general
        case .notifications: .notifications
        case .showHUD, .hudClickThrough, .hudTextSize: .hud
        case .hold, .heavyProcesses: .holding
        case .trustDevelopers, .learningDay: .learning
        case .knownThreats, .vulnerabilities: .threats
        case .aiEngine: .models
        case .assistant: .assistant
        case .aiSuggestions, .acceptAI, .aiCheck: .checks
        case .claudeGuard, .mcpAccess: .agents
        case .recordHistory, .historySize, .clearHistory: .history
        case .timeTravel, .pause, .hud, .settings, .ask, .patternComposer,
             .launchProtection, .fileProtection, .networkProtection: nil
        }
    }

    /// The assistant's older page names, kept so what it writes still opens a page.
    static func of(_ place: AssistantPlace) -> SettingsPage? {
        switch place {
        case .settings: .general
        case .settingsNotifications: .notifications
        case .settingsHUD: .hud
        case .settingsDetection: .holding
        case .settingsAI: .models
        case .settingsHistory: .history
        default: nil
        }
    }
}

// MARK: - Search

/// Something Settings search can find: a page, or one setting on it. `element` lights the setting when it opens.
struct SettingsSearchItem: Hashable, Sendable {
    let title: String
    let page: SettingsPage
    var element: AssistantElement? = nil
    /// Other words people use for it ("password" for the abuse.ch key, "dark" for Contrast).
    var words: [String] = []

    /// "Protection ▸ Holding and Alerts".
    var breadcrumb: String { [page.group?.rawValue, page.title].compactMap { $0 }.joined(separator: " ▸ ") }
}

enum SettingsIndex {
    static let items: [SettingsSearchItem] = pages + elements + extras

    private static let pages = SettingsPage.allCases.map { SettingsSearchItem(title: $0.title, page: $0, words: [$0.subtitle]) }

    private static let elements: [SettingsSearchItem] = AssistantElement.allCases.compactMap { e in
        SettingsPage.of(e).map { SettingsSearchItem(title: e.title, page: $0, element: e, words: synonyms[e] ?? []) }
    }

    private static let synonyms: [AssistantElement: [String]] = [
        .openAtLogin: ["startup", "boot", "launch", "login items"],
        .agentsInMenu: ["menu bar", "status bar", "coding agents"],
        .collector: ["daemon", "service", "endpoint security", "root"],
        .fullDiskAccess: ["permission", "privacy", "fda", "access"],
        .updates: ["version", "upgrade", "release", "new version"],
        .urgentNotices: ["security notice", "warning", "alert"],
        .reset: ["erase", "wipe", "delete everything", "start over", "factory"],
        .notifications: ["alert", "banner", "notify", "sound"],
        .showHUD: ["overlay", "floating", "heads-up"],
        .hudClickThrough: ["mouse", "click", "pass through"],
        .hudTextSize: ["font", "bigger", "smaller", "scale"],
        .hold: ["freeze", "pause", "suspend", "stop", "block"],
        .heavyProcesses: ["cpu", "memory", "ram", "fan", "slow", "miner", "battery"],
        .trustDevelopers: ["baseline", "signed", "developer", "auto rules"],
        .learningDay: ["learn", "baseline", "first day", "training"],
        .knownThreats: ["threat", "malware", "blocklist", "blacklist", "hagezi", "feodo", "abuse.ch", "threatfox"],
        .vulnerabilities: ["cve", "kev", "cisa", "exploit", "patch", "macos update"],
        .aiEngine: ["model", "llm", "local", "on-device", "hybrid"],
        .assistant: ["chat", "ask", "question"],
        .aiSuggestions: ["classify", "suggest", "auto"],
        .acceptAI: ["auto accept", "approve", "verdict"],
        .aiCheck: ["ai check", "notice", "before asking", "triage"],
        .claudeGuard: ["claude code", "guard", "hook", "agent"],
        .mcpAccess: ["mcp", "claude code", "token", "integration"],
        .recordHistory: ["time travel", "record", "log"],
        .historySize: ["disk", "storage", "space", "gigabytes", "size"],
        .clearHistory: ["delete", "erase", "wipe"],
    ]

    /// Settings with no control the assistant points at, still worth finding.
    private static let extras: [SettingsSearchItem] = [
        .init(title: "Background", page: .hud, words: ["glass", "clear", "solid", "transparency"]),
        .init(title: "Contrast", page: .hud, words: ["dark", "darker", "lighter", "opacity", "readable"]),
        .init(title: "Size and position", page: .hud, words: ["move", "resize", "reset"]),
        .init(title: "Sounds", page: .notifications, words: ["sound", "audio", "mute", "quiet"]),
        .init(title: "Leave out of history what isn't watched", page: .history, words: ["exclusions", "not watched"]),
        .init(title: "Location", page: .history, words: ["folder", "path", "move", "finder"]),
        .init(title: "If you don't answer", page: .holding, words: ["timeout", "resume", "kill", "seconds"]),
        .init(title: "Domain learning", page: .learning, words: ["domains", "websites", "new domain"]),
        .init(title: "Marked not a threat", page: .learning, words: ["ignored", "stories", "not a threat"]),
        .init(title: "ThreatFox and MalwareBazaar", page: .threats, words: ["key", "api key", "password", "abuse.ch", "hashes"]),
        .init(title: "Local provider", page: .models, words: ["local model", "ollama", "lm studio", "llama", "server", "apple intelligence", "foundation"]),
        .init(title: "Cloud provider", page: .models, words: ["cloud model", "strong model", "claude", "anthropic", "claude code", "codex", "gemini", "openai", "chatgpt", "google", "api", "provider", "gpt"]),
        .init(title: "Claude model", page: .models, words: ["opus", "sonnet", "haiku"]),
        .init(title: "Plain words for agent commands", page: .models, words: ["explain", "agent commands"]),
        .init(title: "Claude usage", page: .models, words: ["tokens", "cost", "dollars", "price", "spend"]),
        .init(title: "Voice", page: .assistant, words: ["microphone", "mic", "speak", "speech", "dictation"]),
        .init(title: "Notices while the AI checks", page: .checks, words: ["cards", "one line", "top right"]),
        .init(title: "Data on disk", page: .general, words: ["encryption", "encrypted", "secure enclave", "keychain"]),
    ]

    /// Every word typed must be found in the title, the page or the other words. Titles that start with the
    /// question come first, then titles that hold it, then the rest. At most `limit`.
    static func search(_ query: String, limit: Int = 12) -> [SettingsSearchItem] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        let terms = q.split(separator: " ").map(String.init)
        func rank(_ item: SettingsSearchItem) -> Int? {
            let title = item.title.lowercased()
            let all = ([title, item.page.title.lowercased()] + item.words.map { $0.lowercased() }).joined(separator: " ")
            guard terms.allSatisfy({ all.contains($0) }) else { return nil }
            // A setting before a page of the same rank: "hold" means the switch more than the page it is on.
            let page = item.element == nil && item.title == item.page.title ? 1 : 0
            return (title.hasPrefix(q) ? 0 : title.contains(q) ? 2 : 4) + page
        }
        var seen = Set<String>()
        return items.compactMap { item in rank(item).map { (item, $0) } }
            .enumerated()
            .sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }
            .map(\.element.0)
            .filter { seen.insert("\($0.page.rawValue)|\($0.title)").inserted }
            .prefix(limit).map { $0 }
    }
}

// MARK: - Where evidence goes

/// One stop on the way evidence travels when an AI looks at it, drawn at the top of the AI pages.
struct AIFlowNode: Equatable, Sendable {
    let title: String
    let detail: String
    /// It goes off this Mac: outlined in the attention colour.
    let leavesMac: Bool
}

enum AIFlow {
    /// This Mac, then the local model when the engine uses it, then the strong model when it does.
    static func nodes(engine: AIEngine, local: LocalModelChoice, server: String?, serverIsLocal: Bool,
                      strong: String = "Claude", strongCompany: String = "Anthropic", strongLeaves: Bool = true) -> [AIFlowNode] {
        var nodes = [AIFlowNode(title: "This Mac", detail: "secrets masked", leavesMac: false)]
        if engine.usesOnDevice {
            nodes.append(local == .apple
                ? AIFlowNode(title: "Apple On-Device", detail: engine.usesClaude ? "first look, stays here" : "stays here", leavesMac: false)
                : AIFlowNode(title: server ?? "Your server", detail: serverIsLocal ? "on this Mac" : "your server, off this Mac",
                             leavesMac: !serverIsLocal))
        }
        if engine.usesClaude {
            let to = strongLeaves ? "sent to \(strongCompany)" : "on this Mac"
            nodes.append(AIFlowNode(title: strong, detail: engine.usesOnDevice ? "the rest, \(to)" : to, leavesMac: strongLeaves))
        }
        return nodes
    }
}
