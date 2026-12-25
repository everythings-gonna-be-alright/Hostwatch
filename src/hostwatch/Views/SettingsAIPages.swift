import AppKit
import SwiftUI

// Settings ▸ Models, Checks and Suggestions, and Coding Agents.

/// Where evidence goes with the engine, local model and strong model chosen now.
@MainActor func currentAIFlow(_ engine: AIEngine) -> [AIFlowNode] {
    let local = LocalModelChoice.current
    let server = CustomAIConfig.load()
    let strong = AIProvider.current
    let strongLeaves = strong != .custom || !CustomAIConfig.load(slot: strong.slot).isLocal
    return AIFlow.nodes(engine: engine, local: local, server: local == .custom ? server.host : nil, serverIsLocal: server.isLocal,
                        strong: strong.name, strongCompany: strong.receiver, strongLeaves: strongLeaves)
}

struct ModelsPane: View {
    @ObservedObject var classifier: PatternClassifier
    @ObservedObject var ui: SettingsState
    @ObservedObject var usage = ClaudeUsage.shared

    var body: some View {
        let status = classifier.localStatus
        let _ = ui.revision
        Pane {
            Section { AIFlowStrip(nodes: currentAIFlow(classifier.engine)) }
            Section {
                Picker("Engine", selection: $classifier.engine) {
                    ForEach(AIEngine.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .radioChoices().spotlight(.aiEngine)
                LabeledContent("Local model") {
                    Label(status.label, systemImage: status.isReady ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .foregroundStyle(status.isReady ? .green : .orange)
                }
                if AIProvider.current == .claudeCode || usage.totals.all.runs > 0 { ClaudeUsageRow(usage: usage) }
            } header: {
                Text("Classifying new patterns and Ask AI")
            } footer: {
                Footnote(classifier.engine.help)
            }
            StrongModelSettings(revision: ui.revision) { ui.objectWillChange.send() }
            AIModelSettings(revision: ui.revision) { ui.objectWillChange.send() }
        }
    }
}

struct ChecksPane: View {
    @ObservedObject var classifier: PatternClassifier
    @ObservedObject var signatures: SignatureStore
    @ObservedObject var ui: SettingsState

    var body: some View {
        let _ = ui.refresh
        Pane {
            AICheckSettingSection()
            Section {
                Toggle("Suggest for new patterns automatically", isOn: $classifier.autoClassify).spotlight(.aiSuggestions)
                Toggle("Accept AI suggestions without asking", isOn: Binding(
                    get: { signatures.autoAcceptAI },
                    set: { on in ProtectionConfirm.guarded(weak: on, "accept AI suggestions without asking") {
                        signatures.autoAcceptAI = on; ui.refresh += 1 } })).spotlight(.acceptAI)
            } header: {
                Text("Suggestions")
            } footer: {
                Footnote("You accept suggestions in Patterns ▸ Needs You.",
                         more: "AI suggests a status for new patterns. You accept it in Patterns ▸ Needs You. Every ten minutes "
                         + "or so it looks at up to 40 new patterns (seen for over a minute). Accepting by itself skips "
                         + "high-risk patterns. By itself, no AI marks Safe a high-risk pattern, or what a shell, interpreter or "
                         + "other run-anything tool launches, connects to or writes (their reads of your own project "
                         + "folders excepted). Classify with AI ▸ Apply the Verdicts is your decision and applies them.")
            }
        }
    }
}

struct CodingAgentsPane: View {
    let claudeGuard: ClaudeGuard
    @ObservedObject var ui: SettingsState

    var body: some View {
        Pane {
            ClaudeGuardSection(claudeGuard: claudeGuard, ui: ui)
            Section {
                Toggle("Let coding agents read Hostwatch data", isOn: Binding(
                    get: { ui.mcpEnabled },
                    set: { on in on ? newToken() : disableMCP() })).spotlight(.mcpAccess)
                if let token = ui.mcpToken {
                    Picker("Agent", selection: $ui.mcpAgent) {
                        ForEach(AgentIntegration.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    let command = ui.mcpAgent.mcpCommand(token: token, executable: MCPAccess.executable)
                    Text(command)
                        .font(DS.Face.data)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    LabeledContent("Run it once in Terminal") {
                        Button(ui.copied ? "Copied" : "Copy Command") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(command, forType: .string)
                            ui.copied = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .onChange(of: ui.mcpAgent) { ui.copied = false }
                } else if ui.mcpEnabled {
                    LabeledContent("Token") {
                        HStack {
                            Text("Issued · shown only once").foregroundStyle(.secondary)
                            Button("New Token…") { newToken() }
                                .help("Creates a new token and commands. Registrations with the old one stop working")
                        }
                    }
                }
                if let error = ui.mcpError { Text(error).foregroundStyle(.red) }
                let sessions = MCPAccess.recentSessions()
                if !sessions.isEmpty {
                    LabeledContent("Recent sessions") {
                        VStack(alignment: .trailing, spacing: 2) {
                            ForEach(Array(sessions.enumerated()), id: \.offset) { _, s in
                                Text("\(s.0.formatted(date: .abbreviated, time: .shortened)) · "
                                     + "\(s.1 == .allowed ? "allowed" : "refused (\(s.1.rawValue))") · "
                                     + (s.2 as NSString).lastPathComponent)
                                    .foregroundStyle(s.1 == .allowed ? Color.secondary : Color.orange)
                            }
                        }
                        .font(.system(size: 11).monospacedDigit())
                    }
                }
            } header: {
                Text("Read Hostwatch data (MCP)")
            } footer: {
                Footnote("Read-only, and off until you allow it. Works with Claude Code, Codex CLI and Gemini CLI.",
                         more: "Read-only access to recorded activity for a coding agent. Off until you allow it. Then the "
                         + "agent must present the token from its command. Hostwatch keeps only the token's hash, so copy "
                         + "the commands you need now. New Token or turning access off cuts off every earlier registration. "
                         + "Secrets are masked. Nothing can be changed through it.")
            }
        }
        .sheet(isPresented: $ui.showGuardLog) {
            ClaudeGuardLogView(claudeGuard: claudeGuard) { ui.showGuardLog = false }
        }
    }
}

/// All-time Claude tokens and cost, one line; per feature in the tooltip.
struct ClaudeUsageRow: View {
    @ObservedObject var usage: ClaudeUsage

    var body: some View {
        let all = usage.totals.all
        LabeledContent {
            HStack(spacing: 8) {
                if all.runs == 0 {
                    Text("None yet").foregroundStyle(.secondary)
                } else {
                    Text("\(ClaudeUsage.short(all.tokens)) tokens · \(ClaudeUsage.dollars(all.cost))").monospacedDigit()
                        .foregroundStyle(.secondary)
                    Button("Reset") { usage.reset() }
                        .controlSize(.small)
                        .help("Start counting from zero")
                }
            }
        } label: {
            Text("Claude usage")
            if all.runs > 0 {
                Text("\(all.runs) \(all.runs == 1 ? "run" : "runs") since \(usage.totals.since.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .help(detail)
    }

    private var detail: String {
        let all = usage.totals.all
        guard all.runs > 0 else { return "Tokens Hostwatch sends to and gets from Claude, over all runs." }
        var lines = ClaudeUsage.Feature.allCases.compactMap { f -> String? in
            let t = usage.tally(f)
            return t.runs == 0 ? nil
                : "\(f.title): \(ClaudeUsage.short(t.tokens)) tokens, \(ClaudeUsage.dollars(t.cost)), \(t.runs) runs"
        }
        lines.append("In \(ClaudeUsage.short(all.input)) (\(ClaudeUsage.short(all.cached)) cached) · out \(ClaudeUsage.short(all.output))")
        return lines.joined(separator: "\n")
    }
}

extension CodingAgentsPane {
    /// A token lets an agent read everything Hostwatch keeps: it waits for Touch ID when you turned it on (ADR 0047).
    fileprivate func newToken() {
        PresenceCheck.then("give a coding agent a key to Hostwatch's records") { issueToken() }
    }

    private func issueToken() {
        do {
            let token = try MCPAccess.issueToken()
            ui.mcpToken = token
            ui.mcpEnabled = true
            ui.mcpError = nil
            ui.copied = false
        } catch {
            ui.mcpError = "Couldn't create a token: \(error.localizedDescription)"
        }
    }

    fileprivate func disableMCP() {
        MCPAccess.disable()
        ui.mcpEnabled = false
        ui.mcpToken = nil
    }
}

/// Settings ▸ Checks and Suggestions: whether a paused launch or file access is checked by AI before you're asked, and how much the
/// notices of those checks show at the top right (`AINoticePreference`).
struct AICheckSettingSection: View {
    @AppStorage(LiveAICheck.settingKey, store: .sealed) private var on = true
    @AppStorage(AINoticePreference.styleKey, store: .sealed) private var style = AINoticePreference.Style.cards.rawValue
    @AppStorage(AINoticePreference.key(.launch), store: .sealed) private var launches = true
    @AppStorage(AINoticePreference.key(.file), store: .sealed) private var files = true
    @AppStorage(AINoticePreference.key(.connection), store: .sealed) private var connections = true

    @ViewBuilder var body: some View {
        Section { AICheckNoticePreview(style: AINoticePreference.Style(rawValue: style) ?? .cards, on: on) }
        Section {
            Toggle("Check new launches, file access and connections with AI first", isOn: ProtectionConfirm.guarded($on, weakWhen: true,
                   "let an AI allow things once before you're asked")).spotlight(.aiCheck)
            Picker("Notices while the AI checks", selection: $style) {
                ForEach(AINoticePreference.Style.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .disabled(!on)
            if style != AINoticePreference.Style.off.rawValue {
                LabeledContent("Show them for") {
                    HStack(spacing: DS.Space.l) {
                        Toggle("Launches", isOn: $launches)
                        Toggle("Files", isOn: $files)
                        Toggle("Connections", isOn: $connections)
                    }
                    .toggleStyle(.checkbox)
                }
                .disabled(!on)
            }
        } header: {
            Text("Before you're asked")
        } footer: {
            Footnote("The AI looks first, and you see its notice while it does.")
        }
    }
}
