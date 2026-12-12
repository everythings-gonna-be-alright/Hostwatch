import AppKit
import SwiftUI

extension GuardPrompt {
    var title: String {
        switch tool {
        case "Bash": "\(agent.title) wants to run a command"
        case "Read", "Grep": "\(agent.title) wants to read a file"
        case "WebFetch": "\(agent.title) wants to open a web page"
        default: "\(agent.title) wants to change a file"
        }
    }
}

/// The question when the agent won't ask you itself (Claude Code with permissions skipped, Codex and Gemini always), in the style of macOS's
/// permission alerts. Block is the default (Return); Escape blocks too; no answer blocks it.
struct GuardPromptView: View {
    @ObservedObject var claudeGuard: ClaudeGuard

    var body: some View {
        if let prompt = claudeGuard.prompts.first {
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.orange)
                    .symbolRenderingMode(.hierarchical)
                    .accessibilityHidden(true)
                VStack(spacing: 5) {
                    Text(prompt.title).font(.headline).multilineTextAlignment(.center)
                    Text("It " + prompt.reason + ".")
                        .font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
                ScrollView {
                    Text(prompt.subject)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(maxHeight: 120)
                .fixedSize(horizontal: false, vertical: true)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
                Text("In \(Self.short(prompt.cwd)). " + (prompt.agent.canAsk
                     ? "Claude Code runs without asking for permission, so Hostwatch asks."
                     : "\(prompt.agent.title) can't ask in its own window, so Hostwatch asks."))
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        Button { claudeGuard.answer(prompt.id, true) } label: { Text("Allow Once").frame(maxWidth: .infinity) }
                            .buttonStyle(.glass)
                        Button { claudeGuard.answer(prompt.id, false) } label: { Text("Block").frame(maxWidth: .infinity) }
                            .buttonStyle(.glassProminent)
                            .keyboardShortcut(.defaultAction)
                    }
                    .controlSize(.large)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let left = max(0, Int(prompt.deadline.timeIntervalSince(context.date).rounded()))
                        Text("Blocked in \(left) s if you don't answer"
                             + (claudeGuard.prompts.count > 1 ? " · \(claudeGuard.prompts.count - 1) more waiting" : ""))
                            .font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                    }
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 22)
            .padding(.top, 26)
            .padding(.bottom, 16)
            .frame(width: 400)
            .onExitCommand { claudeGuard.answer(prompt.id, false) }
        }
    }

    static func short(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}

/// Settings ▸ Coding Agents: a guard switch per agent, its state, and the log.
struct ClaudeGuardSection: View {
    @ObservedObject var claudeGuard: ClaudeGuard
    @ObservedObject var ui: SettingsState

    var body: some View {
        Section {
            ForEach(AgentIntegration.allCases, id: \.self) { agent in
                if agent == .claudeCode { toggle(agent).spotlight(.claudeGuard) } else { toggle(agent) }
            }
            if let agent = AgentIntegration.allCases.first(where: { claudeGuard.isOn($0) }) {
                LabeledContent("Hook for another settings file") {
                    Button(ui.guardCopied ? "Copied" : "Copy \(agent.title) Hook") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(claudeGuard.configFragment(agent), forType: .string)
                        ui.guardCopied = true
                    }
                    .controlSize(.small)
                    .help("For a project's settings, or a managed settings file only an admin can change, so the agent can't remove it")
                }
            }
            LabeledContent {
                HStack(spacing: 8) {
                    Text(summary).foregroundStyle(.secondary).monospacedDigit()
                    Button("Show Log…") { ui.showGuardLog = true }.controlSize(.small)
                }
            } label: {
                Text("Last 24 hours")
            }
        } header: {
            Text("Check actions before they run")
        } footer: {
            Footnote("Before an agent runs a command or touches a file, Hostwatch checks it. Dangerous ones are blocked, "
                     + "risky ones need your OK. Hostwatch never approves anything itself.",
                     more: "The hook goes into ~/.claude/settings.json, ~/.codex/hooks.json or ~/.gemini/settings.json. Start a new "
                     + "session of the agent to load it. Codex asks you to trust a new hook once: run /hooks in Codex. Claude Code "
                     + "asks in its own window. Codex and Gemini can't, so Hostwatch asks in a panel, as it does when Claude Code "
                     + "runs without asking.")
        }
    }

    private func toggle(_ agent: AgentIntegration) -> some View {
        Toggle(isOn: Binding(get: { claudeGuard.isOn(agent) }, set: { claudeGuard.setEnabled($0, for: agent) })) {
            Text(agent.title)
            if claudeGuard.isOn(agent) || claudeGuard.status(agent) != .off { statusView(agent) }
        }
    }

    private var summary: String {
        let recent = claudeGuard.log.filter { $0.date > Date().addingTimeInterval(-86400) }
        let blocked = recent.filter { [.blocked, .declinedHere, .noAnswer].contains($0.outcome) }.count
        return "\(recent.count - blocked) asked · \(blocked) blocked"
    }

    @ViewBuilder private func statusView(_ agent: AgentIntegration) -> some View {
        switch claudeGuard.status(agent) {
        case .off:
            Text("Off").foregroundStyle(.secondary)
        case .active:
            Label("Active", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .missing:
            HStack {
                Label("Removed from \(agent.title)'s settings", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Button("Restore") { claudeGuard.setEnabled(true, for: agent) }.controlSize(.small)
            }
        case .hooksDisabled:
            Label("Off: Claude Code's settings turn all hooks off (disableAllHooks)", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        case .failed(let why):
            Label(why, systemImage: "xmark.octagon.fill").foregroundStyle(.red)
        }
    }
}

/// What the guard blocked or asked about, newest first.
struct ClaudeGuardLogView: View {
    @ObservedObject var claudeGuard: ClaudeGuard
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Coding agent guard").font(.title3.weight(.semibold))
                Text("What Hostwatch blocked or asked you about. \(claudeGuard.checked) actions checked in all.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(20)
            Divider()
            if claudeGuard.log.isEmpty {
                ContentUnavailableView("Nothing blocked or asked yet", systemImage: "checkmark.shield",
                                       description: Text("Everyday commands pass without a word."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(claudeGuard.log) { entry in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: Self.symbol(entry.outcome))
                            .foregroundStyle(Self.color(entry.outcome))
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(Self.title(entry.outcome)).font(.callout.weight(.semibold))
                                Text((entry.agent ?? .claudeCode).title + " · " + entry.tool).font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Text(entry.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                            }
                            Text(entry.subject).font(.system(size: 11, design: .monospaced)).lineLimit(3).textSelection(.enabled)
                            Text("It \(entry.reason) · in \(GuardPromptView.short(entry.cwd))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 3)
                }
            }
            Divider()
            HStack {
                Button("Clear Log") { claudeGuard.clearLog() }.disabled(claudeGuard.log.isEmpty)
                Spacer()
                Button("Done", action: close).keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 680, height: 520)
    }

    static func title(_ o: GuardLogEntry.Outcome) -> String {
        switch o {
        case .blocked: "Blocked"
        case .asked: "Asked in Claude Code"
        case .allowedHere: "Allowed by you in Hostwatch"
        case .declinedHere: "Blocked by you in Hostwatch"
        case .noAnswer: "Blocked: no answer"
        }
    }

    static func symbol(_ o: GuardLogEntry.Outcome) -> String {
        switch o {
        case .blocked, .declinedHere, .noAnswer: "xmark.octagon.fill"
        case .asked: "questionmark.circle.fill"
        case .allowedHere: "checkmark.circle.fill"
        }
    }

    static func color(_ o: GuardLogEntry.Outcome) -> Color {
        switch o {
        case .blocked, .declinedHere, .noAnswer: .red
        case .asked: .orange
        case .allowedHere: .green
        }
    }
}
