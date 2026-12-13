import Foundation

/// A coding agent Hostwatch can guard (a hook before each tool call) and serve read-only data to (MCP). Each speaks
/// its own dialect: where its hooks live, what the event and tools are called, how a hook says no.
enum AgentIntegration: String, CaseIterable, Codable, Sendable {
    case claudeCode, codex, gemini

    var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex CLI"
        case .gemini: "Gemini CLI"
        }
    }

    /// The file its user-wide hooks live in, relative to home.
    var settingsPath: String {
        switch self {
        case .claudeCode: ".claude/settings.json"
        case .codex: ".codex/hooks.json"
        case .gemini: ".gemini/settings.json"
        }
    }

    var hookEvent: String { self == .gemini ? "BeforeTool" : "PreToolUse" }

    /// The tools the hook is installed for, in the agent's names. Codex reports every file edit as `apply_patch`.
    var matcher: String {
        switch self {
        case .claudeCode: CommandGuard.tools.joined(separator: "|")
        case .codex: "Bash|apply_patch"
        case .gemini: "run_shell_command|write_file|replace|read_file|web_fetch"
        }
    }

    /// One hook entry. Gemini counts its timeout in milliseconds, the others in seconds.
    func hookEntry(_ command: String) -> [String: Any] {
        switch self {
        case .gemini: ["name": "hostwatch", "type": "command", "command": command, "timeout": ClaudeHook.timeout * 1000]
        default: ["type": "command", "command": command, "timeout": ClaudeHook.timeout]
        }
    }

    /// Only Claude Code can show its own permission prompt for "ask". For the others Hostwatch asks in its panel.
    var canAsk: Bool { self == .claudeCode }

    /// The UserDefaults key of its guard switch. Claude Code keeps the key it always had.
    var guardKey: String { self == .claudeCode ? "claudeGuard" : "guard.\(rawValue)" }

    /// What the hook prints for a reply: nothing (the agent's own permissions) or the agent's way of saying no.
    func hookOutput(_ reply: GuardReply) -> Data? {
        guard reply.decision != .none else { return nil }
        let out: [String: Any] = self == .gemini
            ? ["decision": "deny", "reason": reply.reason]
            : ["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": reply.decision.rawValue,
                                      "permissionDecisionReason": reply.reason]]
        return try? JSONSerialization.data(withJSONObject: out)
    }

    /// The Terminal command that registers Hostwatch's MCP server with this agent, replacing an older registration.
    func mcpCommand(token: String, executable: String) -> String {
        let key = MCPAccess.environmentKey
        return switch self {
        case .claudeCode:
            "claude mcp remove --scope user hostwatch >/dev/null 2>&1; "
                + "claude mcp add --scope user hostwatch -e \(key)=\(token) -- \"\(executable)\" --mcp"
        case .codex:
            "codex mcp remove hostwatch >/dev/null 2>&1; codex mcp add hostwatch --env \(key)=\(token) -- \"\(executable)\" --mcp"
        case .gemini:
            "gemini mcp remove -s user hostwatch >/dev/null 2>&1; "
                + "gemini mcp add -s user -e \(key)=\(token) hostwatch \"\(executable)\" -- --mcp"
        }
    }
}
