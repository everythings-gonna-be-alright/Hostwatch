import AppKit
import SwiftUI

/// Everything the Settings panes read or change.
@MainActor
struct SettingsContext {
    let model: HUDModel
    let collector: Collector
    let history: HistoryRecorder
    let domains: DomainRegistry
    let stories: StoryEngine
    let signatures: SignatureStore
    let classifier: PatternClassifier
    let updates: UpdateChecker
    let notices: NoticeChecker
    let baseline: BaselineLearner
    let intel: ThreatIntel
    let claudeGuard: ClaudeGuard
    let firewall: FirewallMonitor
    let criticalAlerts: CriticalAlerts
    let openBaseline: () -> Void
    let showNetwork: () -> Void
    // Actions that need the app (alerts, panels, window frames).
    let toggleCollector: () -> Void
    let resetOverlayFrame: () -> Void
    let customHistorySize: () -> Void
    let changeHistoryLocation: () -> Void
    let clearHistory: () -> Void
    let reset: (ResetPlan) -> Void
}

/// Small view state for the panes (SwiftUI's @State needs a macro plugin the CLT lacks).
@MainActor
final class SettingsState: ObservableObject {
    @Published var fullDiskAccess = Collector.appearsToHaveFullDiskAccess
    @Published var copied = false
    @Published var mcpEnabled = MCPAccess.isEnabled()
    /// The registration command with a fresh token: shown once (only its hash is kept).
    /// The new MCP token, while it can still be shown: each agent's command is made from it.
    @Published var mcpToken: String?
    @Published var mcpAgent = AgentIntegration.claudeCode
    @Published var mcpError: String?
    @Published var refresh = 0
    @Published var showReset = false
    @Published var showGuardLog = false
    @Published var guardCopied = false
    @Published var heavyHighlight = UserDefaults.sealed.object(forKey: "heavyHighlight") as? Bool ?? true {
        didSet { UserDefaults.sealed.set(heavyHighlight, forKey: "heavyHighlight") }
    }
    @Published var agentsInMenuBar = AgentsInMenuBar.isOn() {
        didSet { UserDefaults.sealed.set(agentsInMenuBar, forKey: AgentsInMenuBar.key) }
    }
    @Published var heavyCPU: Double = { let v = UserDefaults.sealed.double(forKey: "heavyCPUPercent"); return v > 0 ? v : 50 }() {
        didSet { UserDefaults.sealed.set(heavyCPU, forKey: "heavyCPUPercent") }
    }
    @Published var heavyMemory: Double = { let v = UserDefaults.sealed.double(forKey: "heavyMemoryGB"); return v > 0 ? v : 1 }() {
        didSet { UserDefaults.sealed.set(heavyMemory, forKey: "heavyMemoryGB") }
    }
    @Published var resetPlan = ResetPlan()
    /// Shown only: `PresenceCheck.set` changes it, after Touch ID.
    @Published var confirmWithTouchID = PresenceCheck.isOn
    /// Asked when the window opens, never while a page draws: it asks a system service.
    @Published var hasTouch = true
    @Published var abuseKeyDraft = ""
    @Published var showKeySheet = false
    @Published var baselineAutoRules = UserDefaults.sealed.object(forKey: "baselineAutoRules") as? Bool ?? true {
        didSet { UserDefaults.sealed.set(baselineAutoRules, forKey: "baselineAutoRules") }
    }

    // The window: where you are, what you search for, what changed.
    @Published var page = SettingsPage.saved { didSet { UserDefaults.sealed.set(page.rawValue, forKey: SettingsPage.savedKey) } }
    @Published var search = ""
    /// The search result the arrow keys are on.
    @Published var pick = 0
    @Published var visible = false
    /// Settings that differ from their default, by `SettingValue.id`: a dot beside each and on its page in the sidebar.
    @Published var changed: Set<String> = []
    @Published var toast: SettingsToast?
    /// Bumped when a restore or undo changes what a view read only once (the model pickers), so it reads again.
    @Published var revision = 0
    var values: [SettingValue] = []
    /// What each setting was at the last look, to see which one you just changed.
    var last: [String: AnyHashable] = [:]
}

/// The Settings window (⌘,): a glass sidebar of pages with search, the page beside it. Resizable, and it opens on
/// the page you left.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    let state: SettingsState
    private var timer: Timer?

    init(context c: SettingsContext) {
        let state = SettingsState()
        self.state = state
        let window = SecondaryWindow.make(title: "Settings", size: NSSize(width: 920, height: 660),
                                          minSize: NSSize(width: 780, height: 520), showsTitle: false, titleBlur: false, sidebar: true,
                                          root: SettingsWindowView(context: c, ui: state))
        window.setFrameAutosaveName("HostwatchSettingsWindow")
        super.init(window: window)
        window.delegate = self
        state.values = SettingsDefaults.all(c, ui: state)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Settings ▸ Coding Agents with the Claude Code guard's log open.
    func showGuardLog() {
        show(.agents)
        state.showGuardLog = true
    }

    func show(_ page: SettingsPage? = nil) {
        state.fullDiskAccess = Collector.appearsToHaveFullDiskAccess
        state.copied = false
        state.mcpEnabled = MCPAccess.isEnabled()
        state.hasTouch = PresenceCheck.hasTouch
        state.tick()
        if let page { state.open(page) }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        state.visible = true
        // Changed-from-default marks and Undo follow every store, so they look twice a second while the window is open.
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.tick() }
        }
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        state.visible = false
        state.toast = nil
    }
}
