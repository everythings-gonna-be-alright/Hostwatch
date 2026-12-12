import AppKit
import SwiftUI

/// The Settings window: a glass sidebar of pages and search, the page beside it, Undo at the bottom.
struct SettingsWindowView: View {
    let context: SettingsContext
    @ObservedObject var ui: SettingsState
    @FocusState private var searching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 236)
            VStack(alignment: .leading, spacing: 0) {
                header
                page(ui.page).id(ui.page).transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: ui.page)
        }
        .background { PageBackdrop(accent: ui.page.tint).ignoresSafeArea() }
        .overlay(alignment: .bottom) { toast }
        .animation(reduceMotion ? nil : .snappy, value: ui.toast)
        .background {
            // ⌘F, as in every Mac app with a search field.
            Button("Search Settings") { searching = true }
                .keyboardShortcut("f").opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
        }
        .environmentObject(ui)
        .ignoresSafeArea(edges: .top)
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            searchField
            ScrollView {
                if ui.search.isEmpty { pages } else { results }
            }
            .scrollIndicators(.never)
        }
        .padding(.top, 40)                                    // the traffic lights
        .padding(.horizontal, DS.Space.s)
        .padding(.bottom, DS.Space.s)
        .frame(maxHeight: .infinity, alignment: .top)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
        .padding(DS.Space.s)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.downArrow) { step(1) }
        .onKeyPress(.upArrow) { step(-1) }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Search", text: $ui.search)
                .textFieldStyle(.plain)
                .focused($searching)
                .onSubmit(openPick)
                .onKeyPress(.downArrow) { step(1) }
                .onKeyPress(.upArrow) { step(-1) }
                .onKeyPress(.escape) { ui.search = ""; return .handled }
            if ui.search.isEmpty {
                Text("⌘F").font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
            } else {
                Button { ui.search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.borderless)
                    .help("Clear the search")
                    .accessibilityLabel("Clear the search")
            }
        }
        .padding(.horizontal, DS.Space.s)
        .frame(height: 28)
        .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous))
        .onChange(of: ui.search) { ui.pick = 0 }
    }

    private var pages: some View {
        VStack(alignment: .leading, spacing: 1) {
            row(.overview)
            ForEach(SettingsPage.Group.allCases, id: \.self) { group in
                // A rule and a headline, so a category reads as a break between pages, not as one more row.
                Divider().padding(.top, DS.Space.m).padding(.horizontal, 6)
                Text(group.rawValue)
                    .font(.headline)
                    .padding(.top, DS.Space.s).padding(.bottom, DS.Space.xs).padding(.leading, 6)
                    .accessibilityAddTraits(.isHeader)
                ForEach(SettingsPage.allCases.filter { $0.group == group }) { row($0) }
            }
        }
    }

    private func row(_ page: SettingsPage) -> some View {
        let selected = ui.page == page
        let open = page == .overview ? ui.checks.filter { !$0.ok }.count : 0
        let changed = ui.changedCount(page)
        return Button { ui.open(page) } label: {
            HStack(spacing: DS.Space.s) {
                SettingsTile(page: page)
                Text(page.title).lineLimit(1)
                Spacer(minLength: DS.Space.xs)
                if open > 0 {
                    Text("\(open)").font(.caption2.weight(.bold)).monospacedDigit().foregroundStyle(.white)
                        .padding(.horizontal, 6).frame(minWidth: 18, minHeight: 16)
                        .background(DS.attention, in: Capsule())
                        .help(open == 1 ? "One thing needs you" : "\(open) things need you")
                } else if changed > 0 {
                    Circle().fill(Color.accentColor).frame(width: 6, height: 6)
                        .help(changed == 1 ? "One setting changed from the default" : "\(changed) settings changed from the default")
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
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityValue(open > 0 ? "\(open) need you" : changed > 0 ? "\(changed) changed" : "")
    }

    @ViewBuilder private var results: some View {
        let found = SettingsIndex.search(ui.search)
        if found.isEmpty {
            Text("No settings match “\(ui.search)”.")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(DS.Space.s)
        }
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(found.enumerated()), id: \.offset) { i, item in
                Button { ui.open(item) } label: {
                    HStack(spacing: DS.Space.s) {
                        SettingsTile(page: item.page, size: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(Self.marked(item.title, ui.search)).lineLimit(2)
                            Text(item.breadcrumb).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                    .background {
                        if i == ui.pick { RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).fill(DS.selectionFill) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(i == ui.pick ? [.isSelected] : [])
            }
        }
    }

    /// The words typed, in bold where the title holds them.
    static func marked(_ title: String, _ query: String) -> AttributedString {
        var text = AttributedString(title)
        let q = query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty, let range = text.range(of: q, options: .caseInsensitive) { text[range].inlinePresentationIntent = .stronglyEmphasized }
        return text
    }

    /// Arrows move through the results while searching, through the pages otherwise.
    private func step(_ by: Int) -> KeyPress.Result {
        if ui.search.isEmpty {
            let all = SettingsPage.allCases
            guard let i = all.firstIndex(of: ui.page) else { return .ignored }
            ui.open(all[max(0, min(all.count - 1, i + by))])
        } else {
            let count = SettingsIndex.search(ui.search).count
            guard count > 0 else { return .ignored }
            ui.pick = max(0, min(count - 1, ui.pick + by))
        }
        return .handled
    }

    private func openPick() {
        let found = SettingsIndex.search(ui.search)
        guard found.indices.contains(ui.pick) else { return }
        ui.open(found[ui.pick])
        searching = false
    }

    // MARK: Page

    private var header: some View {
        let changed = ui.changedCount(ui.page)
        return HStack(spacing: DS.Space.m) {
            SettingsTile(page: ui.page, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(ui.page.title).font(.title2.weight(.semibold))
                Text(ui.page.subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: DS.Space.m)
            if changed > 0 {
                Button("Restore Defaults") { ui.restoreDefaults(ui.page) }
                    .buttonStyle(.glass).controlSize(.small)
                    .help(changed == 1 ? "Put the changed setting back to its default" : "Put this page's \(changed) changed settings back to their defaults")
            }
        }
        .padding(.horizontal, DS.Space.xl + DS.Space.xs)
        .padding(.top, DS.Space.xl + DS.Space.s)
        .padding(.bottom, DS.Space.xs)
        .animation(.snappy, value: changed > 0)
    }

    @ViewBuilder private func page(_ page: SettingsPage) -> some View {
        let c = context
        switch page {
        case .overview: SettingsOverviewPage(ui: ui, context: c)
        case .general: GeneralPane(collector: c.collector, updates: c.updates, notices: c.notices, ui: ui,
                                   toggleCollector: c.toggleCollector, reset: c.reset)
        case .notifications: NotificationsPane(alerts: c.criticalAlerts)
        case .hud: HUDPane(model: c.model, signatures: c.signatures, reset: c.resetOverlayFrame)
        case .history: HistoryPane(history: c.history, custom: c.customHistorySize, changeLocation: c.changeHistoryLocation,
                                   clear: c.clearHistory)
        case .holding: HoldingPane(hold: c.hold, ui: ui)
        case .learning: LearningPane(domains: c.domains, stories: c.stories, baseline: c.baseline, openBaseline: c.openBaseline, ui: ui)
        case .threats: Pane { ThreatSections(intel: c.intel, ui: ui) }
        case .models: ModelsPane(classifier: c.classifier, ui: ui)
        case .assistant: Pane { AssistantSettingsSection(); VoiceSettingsSection() }
        case .checks: ChecksPane(classifier: c.classifier, signatures: c.signatures, ui: ui)
        case .agents: CodingAgentsPane(claudeGuard: c.claudeGuard, ui: ui)
        }
    }

    // MARK: Undo

    @ViewBuilder private var toast: some View {
        if let toast = ui.toast {
            HStack(spacing: DS.Space.m) {
                Text(toast.text).lineLimit(1)
                Button("Undo") { ui.undo() }.buttonStyle(.glass).controlSize(.small)
            }
            .padding(.leading, DS.Space.l).padding(.trailing, DS.Space.s).padding(.vertical, 6)
            .glassEffect(.regular, in: Capsule())
            .padding(.bottom, DS.Space.l)
            .padding(.leading, 236)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .contain)
        }
    }
}
