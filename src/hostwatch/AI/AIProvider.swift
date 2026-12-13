import Foundation

// The cloud model (Settings ▸ Models): who answers Classify with AI, Ask AI, Suggest Rules and the assistant when the
// engine includes it. Claude Code keeps its own path (streaming, file reading). The others answer through
// `StrongAI.complete`: text in, text out. Pattern decisions keep the source "claude" whoever answered: it names the
// strong tier in the precedence (you > rules > strong AI and on-device > automatic), not a vendor.

enum AIProvider: String, CaseIterable, Sendable {
    case claudeCode, codex, geminiCLI, anthropic, openAI, gemini, custom

    var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex CLI"
        case .geminiCLI: "Gemini CLI"
        case .anthropic: "Claude API"
        case .openAI: "OpenAI API"
        case .gemini: "Gemini API"
        case .custom: "Custom Server"
        }
    }

    /// The picker's groups: apps on this Mac you're signed in to, APIs with a key, and any server.
    enum Kind: String, CaseIterable, Sendable { case app = "Apps on This Mac", api = "APIs", server = "Your Own" }
    var kind: Kind { isCLI ? .app : self == .custom ? .server : .api }

    /// The short name in messages: "Classifying 12 patterns with Codex…".
    var name: String {
        switch self {
        case .claudeCode, .anthropic: "Claude"
        case .codex: "Codex"
        case .geminiCLI, .gemini: "Gemini"
        case .openAI: "OpenAI"
        case .custom: CustomAIConfig.load(slot: slot).host
        }
    }

    /// The name with its model: "Claude Haiku", "Codex gpt-5", "Gemini".
    var strongName: String {
        if self == .claudeCode {
            return ClaudeModelChoice.current == .cliDefault ? "Claude" : "Claude \(ClaudeModelChoice.current.rawValue.capitalized)"
        }
        let model = isCLI ? cliModel : apiConfig().model
        return model.isEmpty ? name : "\(name) \(model)"
    }

    /// Who receives the evidence (secrets masked), for Settings.
    var receiver: String {
        switch self {
        case .claudeCode, .anthropic: "Anthropic"
        case .codex, .openAI: "OpenAI"
        case .geminiCLI, .gemini: "Google"
        case .custom: CustomAIConfig.address(slot: slot).host
        }
    }

    var isCLI: Bool { self == .claudeCode || self == .codex || self == .geminiCLI }

    /// The command-line tool's name, for finding it.
    var command: String? {
        switch self {
        case .claudeCode: "claude"
        case .codex: "codex"
        case .geminiCLI: "gemini"
        default: nil
        }
    }

    var installHint: String {
        switch self {
        case .claudeCode: "Get it at claude.com/claude-code."
        case .codex: "Install it with npm install -g @openai/codex, then sign in with codex login."
        case .geminiCLI: "Install it with npm install -g @google/gemini-cli, then sign in by running gemini once."
        default: ""
        }
    }

    /// An API provider's settings live apart from the local model's custom server.
    var slot: String { isCLI ? "" : "." + rawValue }

    var defaultBaseURL: String {
        switch self {
        case .anthropic: "https://api.anthropic.com/v1"
        case .openAI: "https://api.openai.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
        default: ""
        }
    }

    static let key = "aiProvider"
    static var current: AIProvider { saved(UserDefaults.standard) }
    static func saved(_ defaults: UserDefaults) -> AIProvider {
        defaults.string(forKey: key).flatMap(AIProvider.init) ?? .claudeCode
    }

    /// A command-line tool's model, empty for its own default.
    var cliModel: String {
        get { UserDefaults.standard.string(forKey: Self.key + "." + rawValue + ".model") ?? "" }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: Self.key + "." + rawValue + ".model") }
    }

    /// An API provider's address, model and sealed key.
    func apiConfig() -> CustomAIConfig {
        var c = CustomAIConfig.load(slot: slot)
        if self != .custom, !defaultBaseURL.isEmpty { c.baseURL = defaultBaseURL }
        return c
    }

    /// Where the tool is, nil when it isn't installed.
    var path: String? {
        switch self {
        case .claudeCode: ClaudeLocator.path
        case .codex: CLILocator.codex
        case .geminiCLI: CLILocator.gemini
        default: nil
        }
    }

    /// Why it can't answer now, nil when it can.
    var problem: String? {
        if isCLI { return path == nil ? "\(title) isn't installed. \(installHint)" : nil }
        let c = apiConfig()
        if c.endpoint == nil { return "The \(title) address isn't a URL." }
        if c.model.isEmpty { return "Choose a \(title) model in Settings ▸ Models." }
        if self != .custom, c.apiKey.isEmpty { return "Add your \(title) key in Settings ▸ Models." }
        return nil
    }
}

/// Codex and Gemini CLI where their installers put them, else the login shell's answer. Found once.
enum CLILocator {
    static let codex = find("codex")
    static let gemini = find("gemini")

    static func find(_ name: String) -> String? {
        let home = AppPaths.userHome
        let candidates = ["\(home)/.local/bin/\(name)", "/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)",
                          "\(home)/.npm-global/bin/\(name)", "\(home)/.bun/bin/\(name)"]
        if let found = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) { return found }
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let found = LocalCommand.run(shell, ["-l", "-c", "command -v \(name)"], timeout: 8)
            .split(separator: "\n").last.map(String.init) ?? ""
        return FileManager.default.isExecutableFile(atPath: found) ? found : nil
    }
}
