import SwiftUI

/// The sidebar's pages, each with its value beside it (HUD On, History 2 GB) or an attention dot where it needs you.
/// Watches what those come from, so the sidebar follows a change made anywhere.
struct SettingsSidebarPages: View {
    let context: SettingsContext
    @ObservedObject var ui: SettingsState
    @ObservedObject var collector: Collector
    @ObservedObject var model: HUDModel
    @ObservedObject var history: HistoryRecorder
    @ObservedObject var intel: ThreatIntel
    @ObservedObject var classifier: PatternClassifier
    @ObservedObject var claudeGuard: ClaudeGuard
    @ObservedObject var assistant = AssistantSettings.shared

    init(context: SettingsContext, ui: SettingsState) {
        self.context = context
        self.ui = ui
        collector = context.collector; model = context.model; history = context.history
        intel = context.intel; classifier = context.classifier; claudeGuard = context.claudeGuard
    }

    var body: some View {
        let facts = SettingsGlance.Facts(
            collectorRunning: collector.isRunning, collectorWaiting: collector.usesDaemon && collector.daemon.needsApproval,
            fullDiskAccess: ui.fullDiskAccess, sealed: Vault.shared.isSealed, hudOn: model.overlayEnabled,
            historyOn: history.enabled, historyLimit: history.maxBytes, historyError: history.lastError,
            threatsOn: intel.enabled, threatsUpdated: intel.states.values.compactMap(\.updated).max(),
            engine: classifier.engine, strongName: AIProvider.current.name, assistantOn: assistant.enabled,
            agentsWatched: claudeGuard.enabled)
        VStack(alignment: .leading, spacing: 1) {
            ForEach(SettingsPage.Group.allCases, id: \.self) { group in
                // A rule and a headline, so a category reads as a break between pages, not as one more row.
                if group != SettingsPage.Group.allCases.first {
                    Divider().padding(.top, DS.Space.m).padding(.horizontal, 6)
                }
                Text(group.rawValue)
                    .font(.headline)
                    .padding(.top, DS.Space.s).padding(.bottom, DS.Space.xs).padding(.leading, 6)
                    .accessibilityAddTraits(.isHeader)
                ForEach(SettingsPage.allCases.filter { $0.group == group }) { page in
                    row(page, value: SettingsGlance.value(page, facts), needs: SettingsGlance.needsYou(page, facts))
                }
            }
        }
    }

    private func row(_ page: SettingsPage, value: String?, needs: String?) -> some View {
        let selected = ui.page == page
        return Button { ui.open(page) } label: {
            HStack(spacing: DS.Space.s) {
                SettingsTile(page: page)
                Text(page.title).lineLimit(1)
                Spacer(minLength: DS.Space.xs)
                if needs != nil {
                    Circle().fill(DS.attention).frame(width: 7, height: 7).accessibilityHidden(true)
                } else if let value {
                    Text(value).font(.caption).foregroundStyle(.secondary).lineLimit(1).monospacedDigit()
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 30)
            .background {
                if selected { RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).fill(DS.selectionFill) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(needs ?? page.subtitle)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityValue(needs ?? value ?? "")
    }
}

/// The top of General: the collector, Full Disk Access, the data's encryption and the version, as facts. One that needs
/// you says so and carries its fix.
struct SettingsHealthStrip: View {
    @ObservedObject var collector: Collector
    @ObservedObject var updates: UpdateChecker
    @ObservedObject var ui: SettingsState
    let toggleCollector: () -> Void

    var body: some View {
        let vault = Vault.shared
        let waiting = collector.usesDaemon && collector.daemon.needsApproval
        HStack(alignment: .top, spacing: DS.Space.s) {
            StatusFactView(fact: StatusFact(symbol: "dot.radiowaves.left.and.right", title: "Collector",
                                            value: waiting ? "Waiting for you" : collector.isRunning ? "Running" : "Stopped",
                                            detail: waiting ? "Allow it in Login Items" : collector.statusText),
                           attention: waiting || !collector.isRunning, detailLines: 2,
                           action: waiting ? ("Open Login Items…", { collector.daemon.openLoginItems() })
                               : collector.isRunning ? nil : ("Start…", toggleCollector))
                .spotlight(.collector)
            StatusFactView(fact: StatusFact(symbol: "externaldrive.badge.checkmark", title: "Full Disk Access",
                                            value: ui.fullDiskAccess ? "Granted" : "Not granted",
                                            detail: ui.fullDiskAccess ? "Processes and files seen" : "Processes and files unseen"),
                           attention: !ui.fullDiskAccess, detailLines: 2,
                           action: ui.fullDiskAccess ? nil : ("Set Up…", { NSApp.sendAction(#selector(AppDelegate.openFDA), to: nil, from: nil) }))
                .help("The collector watches processes and files only when Hostwatch has Full Disk Access. After a rebuild of your own, "
                      + "remove Hostwatch from the list and add it again.")
                .spotlight(.fullDiskAccess)
            StatusFactView(fact: StatusFact(symbol: vault.isSealed ? "lock.fill" : "lock.open", title: "Data on disk",
                                            value: vault.isSealed ? "Encrypted" : "Not encrypted",
                                            detail: vault.isSealed ? vault.backend.keyPlace : (vault.problem ?? "No key found")),
                           attention: !vault.isSealed, detailLines: 2)
                .help(vault.problem ?? "Patterns, stories, history and logs are sealed with a key only Hostwatch's own code can use.")
            StatusFactView(fact: StatusFact(symbol: "arrow.triangle.2.circlepath", title: "Version",
                                            value: updates.currentVersion, detail: updates.statusText), detailLines: 2)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
