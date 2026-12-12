import Foundation

/// A setting with a default: how to read it, change it and put it back. Restore Defaults, the changed-from-default
/// dots and Undo all work through these, so a store keeps saving its own way.
@MainActor
struct SettingValue {
    /// "hud.background": the key a row's dot looks for.
    let id: String
    let page: SettingsPage
    let title: String
    let initial: AnyHashable
    let current: () -> AnyHashable
    let apply: (AnyHashable) -> Void

    static func make<T: Hashable>(_ id: String, _ page: SettingsPage, _ title: String, default initial: T,
                                  get: @escaping () -> T, set: @escaping (T) -> Void) -> SettingValue {
        SettingValue(id: id, page: page, title: title, initial: AnyHashable(initial), current: { AnyHashable(get()) },
                     apply: { if let v = $0.base as? T { set(v) } })
    }

    /// A plain switch kept in UserDefaults (the views read it with @AppStorage, which follows the change).
    static func stored(_ id: String, _ page: SettingsPage, _ title: String, key: String, default initial: Bool) -> SettingValue {
        make(id, page, title, default: initial,
             get: { UserDefaults.standard.object(forKey: key) as? Bool ?? initial },
             set: { UserDefaults.standard.set($0, forKey: key) })
    }
}

/// "Text size changed · Undo" at the bottom of the window, for ten seconds.
struct SettingsToast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    /// What Undo puts back, by `SettingValue.id`.
    let undo: [String: AnyHashable]

    static func == (a: SettingsToast, b: SettingsToast) -> Bool { a.id == b.id }
}

@MainActor
enum SettingsDefaults {
    static func all(_ c: SettingsContext, ui: SettingsState) -> [SettingValue] {
        let m = c.model, d = UserDefaults.standard
        var list: [SettingValue] = [
            .make("general.agentsInMenu", .general, "Show agents in the menu bar menu", default: false,
                  get: { [weak ui] in ui?.agentsInMenuBar ?? false }, set: { [weak ui] in ui?.agentsInMenuBar = $0 }),
            .make("general.updates", .general, "Check for updates automatically", default: true,
                  get: { c.updates.automatic }, set: { c.updates.automatic = $0 }),
            .make("general.notices", .general, "Show urgent security notices", default: true,
                  get: { c.notices.enabled }, set: { c.notices.enabled = $0 }),

            .make("notifications.allowed", .notifications, "Allow notifications", default: true,
                  get: { c.criticalAlerts.choices.allowed }, set: { c.criticalAlerts.choices.allowed = $0 }),
            .stored("notifications.sounds", .notifications, "Sounds", key: AlertSound.key, default: true),

            .make("hud.show", .hud, "Show HUD", default: false, get: { m.overlayEnabled }, set: { m.overlayEnabled = $0 }),
            .make("hud.clickThrough", .hud, "Click-through", default: false,
                  get: { m.overlayClickThrough }, set: { m.overlayClickThrough = $0 }),
            .make("hud.resources", .hud, "Resource line", default: true,
                  get: { m.overlayShowResources }, set: { m.overlayShowResources = $0 }),
            .make("hud.background", .hud, "Background", default: OverlayBackground.glass,
                  get: { m.overlayBackground }, set: { m.overlayBackground = $0 }),
            .make("hud.contrast", .hud, "Contrast", default: 0.45, get: { m.overlayOpacity }, set: { m.overlayOpacity = $0 }),
            .make("hud.textSize", .hud, "Text size", default: CGFloat(1.0), get: { m.overlayScale }, set: { m.overlayScale = $0 }),

            .make("history.record", .history, "Record activity history", default: true,
                  get: { c.history.enabled }, set: { c.history.enabled = $0 }),
            .make("history.exclusions", .history, "Leave out what isn't watched", default: false,
                  get: { c.history.applyExclusions }, set: { c.history.applyExclusions = $0 }),
            .make("history.size", .history, "Maximum size", default: HistoryRecorder.defaultMaxBytes,
                  get: { c.history.maxBytes }, set: { c.history.maxBytes = $0 }),

            .make("holding.hold", .holding, "Hold suspicious processes", default: false,
                  get: { c.hold.enabled }, set: { c.hold.enabled = $0 }),
            .make("holding.timeout", .holding, "If you don't answer", default: HoldTimeoutAction.resume,
                  get: { c.hold.timeoutAction }, set: { c.hold.timeoutAction = $0 }),
            .make("holding.heavy", .holding, "Highlight heavy processes", default: true,
                  get: { [weak ui] in ui?.heavyHighlight ?? true }, set: { [weak ui] in ui?.heavyHighlight = $0 }),
            .make("holding.cpu", .holding, "CPU", default: 50.0,
                  get: { [weak ui] in ui?.heavyCPU ?? 50 }, set: { [weak ui] in ui?.heavyCPU = $0 }),
            .make("holding.memory", .holding, "Memory", default: 1.0,
                  get: { [weak ui] in ui?.heavyMemory ?? 1 }, set: { [weak ui] in ui?.heavyMemory = $0 }),

            .make("learning.trust", .learning, "Trust new apps from developers you trust", default: true,
                  get: { [weak ui] in ui?.baselineAutoRules ?? true }, set: { [weak ui] in ui?.baselineAutoRules = $0 }),

            .make("threats.known", .threats, "Check against known threats", default: true,
                  get: { c.intel.enabled }, set: { c.intel.enabled = $0 }),
            .make("threats.vulnerabilities", .threats, "Watch for exploited macOS vulnerabilities", default: true,
                  get: { c.intel.vulnerabilitiesEnabled }, set: { c.intel.vulnerabilitiesEnabled = $0 }),

            .make("models.engine", .models, "Engine", default: AIEngine.hybrid,
                  get: { c.classifier.engine }, set: { c.classifier.engine = $0 }),
            .make("models.local", .models, "Local provider", default: LocalModelChoice.apple,
                  get: { LocalModelChoice.current }, set: { d.set($0.rawValue, forKey: LocalModelChoice.key) }),
            .make("models.provider", .models, "Cloud provider", default: AIProvider.claudeCode,
                  get: { AIProvider.current }, set: { d.set($0.rawValue, forKey: AIProvider.key) }),
            .make("models.claude", .models, "Claude model", default: ClaudeModelChoice.cliDefault,
                  get: { ClaudeModelChoice.current }, set: { d.set($0.rawValue, forKey: ClaudeModelChoice.key) }),

            .make("checks.suggest", .checks, "Suggest for new patterns automatically", default: false,
                  get: { c.classifier.autoClassify }, set: { c.classifier.autoClassify = $0 }),
            .make("checks.accept", .checks, "Accept AI suggestions without asking", default: false,
                  get: { c.signatures.autoAcceptAI }, set: { [weak ui] in c.signatures.autoAcceptAI = $0; ui?.refresh += 1 }),
            .stored("checks.aiCheck", .checks, "Check with AI first", key: LiveAICheck.settingKey, default: true),
            .make("checks.style", .checks, "Notices while the AI checks", default: AINoticePreference.Style.cards.rawValue,
                  get: { d.string(forKey: AINoticePreference.styleKey) ?? AINoticePreference.Style.cards.rawValue },
                  set: { d.set($0, forKey: AINoticePreference.styleKey) }),
        ]
        for kind in NotificationKind.allCases {
            list.append(.make("notifications.\(kind.key)", .notifications, kind.title, default: true,
                              get: { c.criticalAlerts.choices.on.contains(kind) },
                              set: { if $0 { c.criticalAlerts.choices.on.insert(kind) } else { c.criticalAlerts.choices.on.remove(kind) } }))
        }
        for kind in AINoticePreference.Kind.allCases {
            list.append(.stored("checks.notice.\(kind.rawValue)", .checks, "Notices for \(kind.rawValue)s",
                                key: AINoticePreference.key(kind), default: true))
        }
        return list
    }
}

// MARK: - The window's state

extension SettingsState {
    func open(_ page: SettingsPage) {
        search = ""
        self.page = page
    }

    /// Overview while something there needs you, else the page you left.
    func openFirst() {
        if checks.contains(where: { !$0.ok }) { page = .overview }
    }

    /// Opens a search result, and lights the setting it names as the assistant does.
    func open(_ item: SettingsSearchItem) {
        open(item.page)
        if let e = item.element { Spotlight.shared.show(.element(e)) }
    }

    func changedCount(_ page: SettingsPage) -> Int { values.filter { $0.page == page && changed.contains($0.id) }.count }
    func isChanged(_ id: String) -> Bool { changed.contains(id) }

    /// Looks at every setting: marks those off their default, and offers Undo for the one you just changed. A drag
    /// (Contrast) keeps the value it started from, so Undo puts back where you began.
    func tick() {
        var now: [String: AnyHashable] = [:]
        for v in values { now[v.id] = v.current() }
        let off = Set(values.filter { now[$0.id] != $0.initial }.map(\.id))
        if off != changed { changed = off }
        if !last.isEmpty {
            let moved = values.filter { now[$0.id] != last[$0.id] }
            if moved.count == 1, let v = moved.first, let before = last[v.id] {
                let start = toast?.undo.count == 1 ? toast?.undo[v.id] : nil
                show(SettingsToast(text: "\(v.title) changed", undo: [v.id: start ?? before]))
            }
        }
        last = now
        if let facts = facts() {
            let fresh = SettingsChecks.checks(facts)
            if fresh != checks { checks = fresh }
        }
    }

    /// Restore Defaults: every changed setting of the page back to its default, with Undo.
    func restoreDefaults(_ page: SettingsPage) {
        let mine = values.filter { $0.page == page && changed.contains($0.id) }
        guard !mine.isEmpty else { return }
        var before: [String: AnyHashable] = [:]
        for v in mine { before[v.id] = v.current(); v.apply(v.initial) }
        settle()
        show(SettingsToast(text: mine.count == 1 ? "\(mine[0].title) restored" : "\(mine.count) settings restored", undo: before))
    }

    func undo() {
        guard let toast else { return }
        for v in values { if let old = toast.undo[v.id] { v.apply(old) } }
        self.toast = nil
        settle()
    }

    /// After a change made here: what was read once reads again, and the next look sees no change of yours.
    private func settle() {
        revision += 1
        last = [:]
        tick()
    }

    private func show(_ toast: SettingsToast) {
        self.toast = toast
        let id = toast.id
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            if self?.toast?.id == id { self?.toast = nil }
        }
    }
}
