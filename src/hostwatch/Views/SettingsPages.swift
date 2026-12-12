import AppKit
import SwiftUI

// Settings ▸ General, HUD and History.

struct GeneralPane: View {
    @ObservedObject var collector: Collector
    @ObservedObject var updates: UpdateChecker
    @ObservedObject var notices: NoticeChecker
    @ObservedObject var ui: SettingsState
    let toggleCollector: () -> Void
    let reset: (ResetPlan) -> Void
    private var fullDiskAccess: Bool { ui.fullDiskAccess }
    @StateObject private var loginItem = LoginItem()

    var body: some View {
        Pane {
            Section {
                Toggle("Open Hostwatch at login", isOn: Binding(get: { loginItem.isOn }, set: { loginItem.set($0) })).spotlight(.openAtLogin)
                if loginItem.needsApproval {
                    LabeledContent("Waiting for your approval") {
                        Button("Open Login Items…") { loginItem.openLoginItems() }
                    }
                }
                if let problem = loginItem.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
                }
            } header: {
                Text("Startup")
            } footer: {
                Footnote("Off by default.", more: "When on, Hostwatch is listed in System Settings ▸ General ▸ Login Items, "
                         + "where you can also remove it.")
            }
            Section {
                Toggle("Show agents in the menu bar menu", isOn: $ui.agentsInMenuBar).spotlight(.agentsInMenu).changedMark("general.agentsInMenu")
            } header: {
                Text("Agents")
            } footer: {
                Footnote("Off by default. When on, the menu lists each running agent with its state, Pause and Stop.")
            }
            Section {
                LabeledContent("Status") {
                    HStack {
                        Text(collector.statusText).foregroundStyle(.secondary)
                        if collector.usesDaemon, collector.daemon.needsApproval {
                            Button("Open Login Items…") { collector.daemon.openLoginItems() }
                        } else {
                            Button(collector.isRunning ? (collector.usesDaemon ? "Remove…" : "Stop") : "Start…", action: toggleCollector)
                                .disabled(collector.state == .starting && !collector.usesDaemon)
                        }
                    }
                }.spotlight(.collector)
                Toggle(collector.usesDaemon ? "Register the collector when Hostwatch opens" : "Start collector when Hostwatch opens",
                       isOn: $collector.startAtLaunch)
                LabeledContent("Log") { Button("Show Collector Log") { collector.openLog() } }
            } header: {
                Text("Collector")
            } footer: {
                if collector.usesDaemon {
                    Footnote("A background service macOS starts at boot.",
                             more: "The collector runs as a background service: registered once with your password, approved once "
                             + "in Login Items, then started by macOS at boot. Remove… unregisters it (your password again).")
                }
            }
            Section {
                LabeledContent("Full Disk Access") {
                    HStack {
                        Label(fullDiskAccess ? "Granted" : "Not granted",
                              systemImage: fullDiskAccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(fullDiskAccess ? .green : .orange)
                        Button("Open Settings…") { Collector.openFullDiskAccessSettings() }
                    }
                }.spotlight(.fullDiskAccess)
                LabeledContent("Data on disk") {
                    let v = Vault.shared
                    Label(v.isSealed ? "Encrypted, key in the \(v.backend.rawValue)" : "Not encrypted",
                          systemImage: v.isSealed ? "lock.fill" : "lock.open")
                        .foregroundStyle(v.isSealed ? .green : .orange)
                        .help(v.problem ?? "Patterns, stories, history and logs are sealed with a key only Hostwatch's own code can use.")
                }
            } header: {
                Text("Permissions")
            } footer: {
                Footnote("Needed to watch processes and files.",
                         more: "The collector watches processes and files only when Hostwatch has Full Disk Access. "
                         + "After a rebuild, remove Hostwatch from the list and add it again.")
            }
            Section {
                LabeledContent("Version \(updates.currentVersion)") {
                    HStack {
                        Text(updates.statusText).foregroundStyle(.secondary).lineLimit(1)
                        if let release = updates.available {
                            Button("Open Release Page") { NSWorkspace.shared.open(release.url) }
                        } else {
                            Button("Check Now") { updates.checkAndReport() }.disabled(updates.checking)
                        }
                    }
                }
                Toggle("Check for updates automatically", isOn: $updates.automatic).spotlight(.updates).changedMark("general.updates")
                Toggle("Show urgent security notices", isOn: $notices.enabled).spotlight(.urgentNotices).changedMark("general.notices")
            } header: {
                Text("Updates")
            } footer: {
                Footnote("Nothing about this Mac is sent, and nothing installs by itself.",
                         more: "Once a day Hostwatch asks GitHub (api.github.com) for the latest release, and every 3 hours "
                         + "for an urgent notice from its developer, shown only when signed. Nothing about this Mac is "
                         + "sent, and nothing is downloaded or installed by itself.")
            }
            DangerZone(footer: "Erase patterns, the baseline, settings or history, then restart as on the first launch.") {
                LabeledContent("Start over") {
                    Button("Reset Hostwatch…", role: .destructive) { ui.resetPlan = ResetPlan(); ui.showReset = true }
                }.spotlight(.reset)
            }
        }
        .onAppear { loginItem.refresh() }             // changed in System Settings meanwhile
        .sheet(isPresented: $ui.showReset) {
            ResetSheet(plan: $ui.resetPlan,
                       cancel: { ui.showReset = false },
                       reset: { ui.showReset = false; reset(ui.resetPlan) })
        }
    }
}

/// Choose what to erase. The default erases everything, like a fresh install.
private struct ResetSheet: View {
    @Binding var plan: ResetPlan
    let cancel: () -> Void
    let reset: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "arrow.counterclockwise.circle.fill")
                    .font(.system(size: 34)).foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Reset Hostwatch?").font(.headline)
                    Text("Hostwatch stops the collector, erases what you choose and opens again, as on the first "
                         + "launch. This can't be undone.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                option($plan.data, "Patterns, decisions and baseline",
                       "Patterns and what you marked, stories, domains, your rules, baseline rules and review, "
                       + "signing facts, the MCP token.")
                option($plan.settings, "Settings",
                       "HUD, window, detection, AI, exclusions and history options.")
                option($plan.history, "Event history and logs",
                       "Recorded events (Time Travel), resource history and the collector log.")
            }
            Text("Full Disk Access stays granted. Remove it in System Settings if you want.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Reset and Restart", role: .destructive, action: reset)
                    .keyboardShortcut(.defaultAction)
                    .disabled(plan.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func option(_ on: Binding<Bool>, _ title: String, _ detail: String) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.checkbox)
    }
}

struct HUDPane: View {
    @ObservedObject var model: HUDModel
    let signatures: SignatureStore
    let reset: () -> Void

    var body: some View {
        Pane {
            Section { HUDPreview(model: model, signatures: signatures) }
            Section {
                Toggle("Show HUD", isOn: $model.overlayEnabled).spotlight(.showHUD).changedMark("hud.show")
                Toggle("Click-through", isOn: $model.overlayClickThrough).spotlight(.hudClickThrough).changedMark("hud.clickThrough")
                Toggle("Show CPU, memory, network and events per second", isOn: $model.overlayShowResources).changedMark("hud.resources")
            } footer: {
                Footnote("Show or hide it from anywhere with ⌃⌥⌘H.",
                         more: "Turn off click-through to move it by its header, "
                         + "resize it from the left edge (width), the bottom edge (height) or the ◣ corner (both), "
                         + "double-click rows and right-click to exclude.")
            }
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Background")
                    HStack(spacing: 14) {
                        ForEach(OverlayBackground.allCases, id: \.self) { style in
                            HUDBackgroundTile(style: style, tint: model.overlayOpacity,
                                              selected: model.overlayBackground == style)
                                .onTapGesture { withAnimation(.snappy) { model.overlayBackground = style } }
                        }
                    }
                    Text(model.overlayBackground.detail).font(.callout).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .changedMark("hud.background")
                LabeledContent("Contrast") {
                    Slider(value: $model.overlayOpacity, in: 0...1) {
                        EmptyView()
                    } minimumValueLabel: {
                        Text("Lighter").font(.caption).foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Text("Darker").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(width: 260)
                }
                .help("How dark the background is under the HUD's white text")
                .changedMark("hud.contrast")
                if model.overlayOpacity < 0.25 {
                    Label("Low contrast: white text can be hard to read over bright windows.", systemImage: "eye")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Picker("Text size", selection: $model.overlayScale) {
                    ForEach(HUDModel.scaleOptions, id: \.1) { Text($0.0).tag($0.1) }
                }.spotlight(.hudTextSize).changedMark("hud.textSize")
                LabeledContent("Size and position") { Button("Reset", action: reset) }
            } header: {
                Text("Appearance")
            } footer: {
                Footnote("Contrast darkens the background under the white text.",
                         more: "With Reduce Transparency on (System Settings ▸ Accessibility ▸ Display), glass shows as Solid.")
            }
        }
    }
}

struct HistoryPane: View {
    @ObservedObject var history: HistoryRecorder
    let custom: () -> Void
    let changeLocation: () -> Void
    let clear: () -> Void

    var body: some View {
        Pane {
            Section {
                Toggle("Record activity history", isOn: $history.enabled).spotlight(.recordHistory).changedMark("history.record")
                Toggle("Leave out of history what isn't watched", isOn: $history.applyExclusions).changedMark("history.exclusions")
                Picker("Maximum size", selection: Binding(
                    get: { history.maxBytes },
                    set: { if $0 < 0 { custom() } else { history.maxBytes = $0 } })) {
                    ForEach(HistoryRecorder.sizePresets, id: \.self) { Text(HistoryRecorder.format($0)).tag($0) }
                    if !HistoryRecorder.sizePresets.contains(history.maxBytes) {
                        Text(HistoryRecorder.format(history.maxBytes)).tag(history.maxBytes)
                    }
                    Divider()
                    Text("Custom…").tag(Int64(-1))
                }.spotlight(.historySize).changedMark("history.size")
            } footer: {
                Footnote("Exclusions off: record everything the collector sees. Oldest files are removed past the "
                         + "maximum size. " + history.statusText)
            }
            Section("Location") {
                Text(history.directory.path)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .truncationMode(.middle)
                    .lineLimit(1)
                HStack {
                    Button("Change…", action: changeLocation)
                    Button("Show in Finder") { history.revealInFinder() }
                }
            }
            DangerZone(footer: "Erases recorded activity, resource and process history. Patterns and decisions stay.") {
                LabeledContent("Recorded events") {
                    Button("Clear History…", role: .destructive, action: clear).spotlight(.clearHistory)
                }
            }
        }
    }
}
