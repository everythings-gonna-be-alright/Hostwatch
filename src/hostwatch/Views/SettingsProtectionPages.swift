import SwiftUI

// Settings ▸ Holding and Alerts, Learning This Mac and Threat Lists.

struct HoldingPane: View {
    @ObservedObject var hold: ProcessHold
    @ObservedObject var ui: SettingsState

    var body: some View {
        Pane {
            Section {
                Toggle("Hold suspicious processes", isOn: $hold.enabled).spotlight(.hold).changedMark("holding.hold")
                Picker("If you don't answer in \(Int(hold.timeout)) s", selection: $hold.timeoutAction) {
                    ForEach(HoldTimeoutAction.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .disabled(!hold.enabled)
                .changedMark("holding.timeout")
            } header: {
                Text("Hold")
            } footer: {
                Footnote("Freezes a process that does something dangerous, and asks you.",
                         more: "Freezes your own process the moment it pipes a download into a shell, reads saved "
                         + "passwords, installs a login item or removes the download quarantine, and asks you. "
                         + "Best effort: very quick commands can finish first. If Hostwatch quits, held "
                         + "processes continue.")
            }
            Section {
                Toggle("Highlight heavy processes in Events", isOn: $ui.heavyHighlight).spotlight(.heavyProcesses).changedMark("holding.heavy")
                Picker("CPU (average over 30 s)", selection: $ui.heavyCPU) {
                    Text("25% of a core").tag(25.0); Text("50% of a core").tag(50.0)
                    Text("1 full core").tag(100.0); Text("2 cores").tag(200.0)
                }
                .disabled(!ui.heavyHighlight)
                .changedMark("holding.cpu")
                Picker("Memory", selection: $ui.heavyMemory) {
                    Text("500 MB").tag(0.5); Text("1 GB").tag(1.0); Text("2 GB").tag(2.0); Text("4 GB").tag(4.0)
                }
                .disabled(!ui.heavyHighlight)
                .changedMark("holding.memory")
            } header: {
                Text("Heavy processes")
            } footer: {
                Footnote("A 🔥 badge on what keeps using this much.",
                         more: "A process Hostwatch saw start that keeps using this much gets a 🔥 badge on its launch in "
                         + "Events, the HUD and a strip above the list. Unsigned or downloaded ones also count toward a story "
                         + "(the cryptominer pattern).")
            }
        }
    }
}

struct LearningPane: View {
    @ObservedObject var domains: DomainRegistry
    @ObservedObject var stories: StoryEngine
    @ObservedObject var baseline: BaselineLearner
    let openBaseline: () -> Void
    @ObservedObject var ui: SettingsState

    var body: some View {
        let _ = ui.refresh
        Pane {
            Section {
                Toggle("Trust new apps from developers you trust", isOn: $ui.baselineAutoRules).spotlight(.trustDevelopers).changedMark("learning.trust")
            } header: {
                Text("Baseline")
            } footer: {
                Footnote("A new app from a developer you trust gets its own baseline rule.",
                         more: "A new app signed by a developer you already trust (valid, not quarantined, not in Downloads) "
                         + "gets its own baseline rule by itself. Each rule trusts only the kinds of behaviour the app "
                         + "showed in its first week. Anything new for it comes to Needs You. macOS's own tools are always "
                         + "trusted. A rule you delete isn't made again by itself.")
            }
            Section {
                LabeledContent("Patterns") {
                    HStack {
                        Text(baseline.statusText).foregroundStyle(.secondary).lineLimit(1)
                        Button("Show in Patterns", action: openBaseline)
                        Button(baseline.running ? "Updating…" : "Update Baseline") { Task { await baseline.buildNow() } }
                            .disabled(baseline.running)
                    }
                }
                LabeledContent("Learning day") {
                    HStack {
                        Picker("Learning day", selection: Binding(get: { baseline.duration }, set: { baseline.setDuration($0); ui.refresh += 1 })) {
                            Text("1 day").tag(24 * 3600.0)
                            Text("3 days").tag(3 * 24 * 3600.0)
                            Text("7 days").tag(7 * 24 * 3600.0)
                            if ![24 * 3600.0, 3 * 24 * 3600.0, 7 * 24 * 3600.0].contains(baseline.duration) {
                                Text("\(Int(baseline.duration / 86_400)) days").tag(baseline.duration)
                            }
                        }
                        .labelsHidden().fixedSize()
                        if baseline.learningEnds != nil {
                            Button("Extend by a Day") { baseline.extend(); ui.refresh += 1 }
                            Button("End Now") { Task { await baseline.buildNow(); ui.refresh += 1 } }
                        } else {
                            Button("Learn This Mac Again") { baseline.learnAgain(); ui.refresh += 1 }
                        }
                    }
                }.spotlight(.learningDay)
                LabeledContent("Domain learning") {
                    HStack {
                        Text(domains.isLearning
                             ? "Learning until \(domains.learningUntil.formatted(date: .omitted, time: .shortened))"
                             : "Finished").foregroundStyle(.secondary)
                        if domains.isLearning { Button("End Now") { domains.endLearning(); ui.refresh += 1 } }
                    }
                }
                LabeledContent("Marked not a threat") {
                    HStack {
                        Text("\(stories.ignoredCount)").foregroundStyle(.secondary).monospacedDigit()
                        Button("Reset") { stories.clearIgnored(); ui.refresh += 1 }
                            .disabled(stories.ignoredCount == 0)
                    }
                }
            } header: {
                Text("Baselines")
            } footer: {
                Footnote("What Hostwatch learned in its first days, and how to learn again.",
                         more: "Learning day: for its first day (or 3 or 7), Hostwatch learns this Mac. Ordinary activity of "
                         + "signed apps is trusted, and what other signed programs do again and again is decided by the "
                         + "on-device AI, so few patterns are left for you. Shells, your sensitive files and anything "
                         + "unsigned, downloaded or high-risk are never learned. Undo a learned app in Patterns ▸ Rules. "
                         + "Domains: while learning, "
                         + "what trusted software reaches becomes usual instead of new. "
                         + "Ignored stories are chains you chose to never be alerted about again.")
            }
        }
    }
}

/// Threat lists (downloaded daily, matched on this Mac) and the exploited-vulnerabilities check: Settings ▸ Threat Lists.
struct ThreatSections: View {
    @ObservedObject var intel: ThreatIntel
    @ObservedObject var ui: SettingsState

    var body: some View {
        let _ = intel.revision
        Group {
            Section {
                Toggle("Check against known threats", isOn: $intel.enabled).spotlight(.knownThreats).changedMark("threats.known")
                ForEach([ThreatIntel.Feed.hagezi, .feodo]) { feed in feedRow(feed) }
                keyedListsRow
                LabeledContent("Lists") {
                    HStack(spacing: 8) {
                        Text(updatedText).foregroundStyle(.secondary)
                        if intel.updating { ProgressView().controlSize(.small) }
                        Button("Update Now") { Task { await intel.update() } }.disabled(intel.updating)
                    }
                }
            } header: {
                Text("Known threats")
            } footer: {
                Footnote("Checked on this Mac. Nothing about it is sent.",
                         more: "Lists are downloaded once a day and every connection's domain and IP, and the SHA-256 of new "
                         + "unsigned or downloaded programs (with the key), are checked on this Mac. Nothing about your Mac "
                         + "is sent. A match is a red KNOWN BAD tag and risk 100 for the domain. A malware tracker's match "
                         + "is a Dangerous story by itself, a HaGeZi or address-only match needs one more sign.")
            }
            Section {
                Toggle("Watch for exploited macOS vulnerabilities", isOn: $intel.vulnerabilitiesEnabled).spotlight(.vulnerabilities).changedMark("threats.vulnerabilities")
                feedRow(.kev)
                LabeledContent("This Mac") {
                    Text(intel.pendingUpdate.map { "\(intel.osVersion) · \($0) is waiting" } ?? intel.osVersion)
                        .foregroundStyle(.secondary).lineLimit(1)
                }
            } header: {
                Text("macOS vulnerabilities")
            } footer: {
                Footnote("Apple flaws that CISA lists as exploited in the wild, compared with your last macOS update and "
                         + "any update waiting in Software Update. Shown in Overview.")
            }
        }
    }

    /// ThreatFox and MalwareBazaar share the one abuse.ch key: one row, with Add Key… (a sheet, like
    /// System Settings' "Set Password…") or, once added, their status and a menu.
    private var keyedListsRow: some View {
        let states = [ThreatIntel.Feed.threatfox, .bazaar].compactMap { intel.states[$0.rawValue] }
        let error = states.compactMap(\.error).first
        let updated = states.compactMap(\.updated).max()
        let count = states.reduce(0) { $0 + $1.count }
        return LabeledContent {
            HStack(spacing: 8) {
                if intel.apiKey == nil {
                    Button("Add Key…") { ui.showKeySheet = true }
                } else {
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).lineLimit(1)
                    } else if let updated {
                        Text("\(count.formatted()) entries · \(StoryEngine.ago(updated))").foregroundStyle(.secondary)
                    } else {
                        Text("not downloaded yet").foregroundStyle(.secondary)
                    }
                    Menu {
                        Button("Replace Key…") { ui.showKeySheet = true }
                        Button("Remove Key", role: .destructive) { intel.apiKey = nil }
                    } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .help("abuse.ch key")
                }
            }
            .font(.callout)
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text("ThreatFox and MalwareBazaar")
                Text(intel.apiKey == nil ? "Malware families, C2 servers and file hashes · needs a free abuse.ch key"
                     : "Malware families, C2 servers and file hashes · abuse.ch key in the Keychain")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $ui.showKeySheet) { AbuseKeySheet(intel: intel, ui: ui) }
    }

    private var updatedText: String {
        let dates = ThreatIntel.Feed.allCases.compactMap { intel.states[$0.rawValue]?.updated }
        return intel.updating ? "Updating…" : dates.max().map { "Updated \(StoryEngine.ago($0))" } ?? "Not downloaded yet"
    }

    private func feedRow(_ feed: ThreatIntel.Feed) -> some View {
        let state = intel.states[feed.rawValue]
        let missingKey = feed.needsKey && intel.apiKey == nil
        return LabeledContent {
            Group {
                if missingKey {
                    Text("needs the free abuse.ch key").foregroundStyle(.secondary)
                } else if let error = state?.error {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).lineLimit(1)
                } else if let updated = state?.updated {
                    Text("\((state?.count ?? 0).formatted()) \(feed == .kev ? "Apple flaws" : "entries") · \(StoryEngine.ago(updated))")
                        .foregroundStyle(.secondary)
                } else {
                    Text("not downloaded yet").foregroundStyle(.secondary)
                }
            }
            .font(.callout)
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(feed.title)
                Text(feed.detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// "Add Key…": the abuse.ch key in a small sheet (Return saves, Esc cancels).
private struct AbuseKeySheet: View {
    @ObservedObject var intel: ThreatIntel
    @ObservedObject var ui: SettingsState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(intel.apiKey == nil ? "Add abuse.ch Key" : "Replace abuse.ch Key").font(.headline)
            Text("A free key adds ThreatFox and MalwareBazaar: malware families, C2 servers and file hashes. It's kept "
                 + "in your Keychain and only sent to abuse.ch to download the lists.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            SecureField("Key", text: $ui.abuseKeyDraft, prompt: Text("Paste your key"))
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .onSubmit(save)
            HStack {
                Link("Get a free key", destination: URL(string: "https://auth.abuse.ch/")!)
                Spacer()
                Button("Cancel", role: .cancel) { close() }.keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(ui.abuseKeyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func save() {
        let key = ui.abuseKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        intel.apiKey = key
        close()
        Task { await intel.update() }
    }

    private func close() {
        ui.abuseKeyDraft = ""
        ui.showKeySheet = false
    }
}
