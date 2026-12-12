import SwiftUI

/// Settings ▸ Models: the local model (Apple's or a custom server) and the agents' plain words. A custom server is
/// tested from here before it classifies anything. The strong model is `StrongModelSettings`.
struct AIModelSettings: View {
    @StateObject private var state = AIModelSettingsState()
    var revision = 0
    /// The assistant can use the server while patterns stay with Apple's model, so its fields show for either.
    @ObservedObject private var assistant = AssistantSettings.shared
    private var serverUsed: Bool { state.local == .custom || assistantOnServer }
    private var assistantOnServer: Bool { assistant.enabled && assistant.engine == .server }

    private var sentThere: String {
        guard state.local == .custom else { return "What you ask the assistant and what it looks up" }
        return "Pattern facts and Ask AI evidence" + (assistantOnServer ? ", and what the assistant looks up," : "")
    }

    var body: some View {
        Section {
            Picker("Provider", selection: $state.local) {
                ForEach(LocalModelChoice.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .changedMark("models.local")
            .onChange(of: revision) { state.reload() }
            if state.local == .apple {
                Picker("Model", selection: $state.apple) {
                    ForEach(AppleModelChoice.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            if serverUsed {
                TextField("Server", text: $state.config.baseURL, prompt: Text("http://127.0.0.1:11434/v1"))
                    .font(.system(.body, design: .monospaced))
                HStack {
                    if state.models.isEmpty {
                        TextField("Model", text: $state.config.model, prompt: Text("e.g. foundation-sec-8b"))
                    } else {
                        Picker("Model", selection: $state.config.model) {
                            if !state.models.contains(state.config.model) {
                                Text(state.config.model.isEmpty ? "Choose…" : state.config.model).tag(state.config.model)
                            }
                            ForEach(state.models, id: \.self) { Text($0).tag($0) }
                        }
                    }
                    Button("Load Models") { state.loadModels() }
                }
                SecureField("API key", text: $state.config.apiKey, prompt: Text("only if the server needs one"))
                HStack {
                    Button(state.testing ? "Testing…" : "Test") { state.test() }.disabled(state.testing)
                    if !state.result.isEmpty {
                        Text(state.result).font(.callout).foregroundStyle(state.ok ? .green : .orange)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        } header: {
            Text("Local provider and model")
        } footer: {
            Footnote(!serverUsed ? state.apple.help
                     : state.config.isLocal
                        ? "A server on this Mac (Ollama, LM Studio, llama.cpp): nothing leaves it. Secrets are masked anyway."
                        : "This server isn't on this Mac. \(sentThere) (secrets masked) are sent to \(state.config.host).")
        }
        Section {
            Toggle("Plain words for agent commands", isOn: $state.plainWords)
        } header: {
            Text("Agents")
        } footer: {
            Footnote(state.local == .custom && !state.config.isLocal
                     ? "A short sentence under each command in the agent graph and timeline. Claude Code's own come first. The rest are written by the server at \(state.config.host): the commands are sent there, secrets masked."
                     : "A short sentence under each command in the agent graph and timeline. Claude Code's own come first. The rest are written by the local model, on this Mac.")
        }
    }

    /// What it's used for, where the evidence goes, and what the model can do besides writing text.
    static func strongNote(_ p: AIProvider) -> String {
        let use = "Ask AI, the assistant, classifying new patterns and Suggest Rules use it when the engine includes it. "
            + "Evidence goes to \(p.receiver), secrets masked."
        switch p {
        case .claudeCode: return use + " Claude Code runs with no tools, unless Ask AI may read files."
        case .codex: return use + " Codex runs in its read-only sandbox. It has no switch to turn its tools off, so it could still read files on this Mac while it answers."
        case .geminiCLI: return use + " Gemini CLI runs with every tool and MCP server denied."
        case .anthropic, .openAI, .gemini, .custom: return use + " An API only writes text back. Ask AI can't read files with it."
        }
    }
}

/// Settings ▸ Models: who answers when the engine includes the cloud model, right under the engine's choice.
/// `changed` lets the page name the new model at once (the flow says who it is). `revision` reads the saved
/// choice again after Restore Defaults or Undo. Modifiers go on rows, never on the Section: a Section with one
/// lost its place in the form and spilled its header and footer into the section above.
struct StrongModelSettings: View {
    @StateObject private var state = AIModelSettingsState()
    var revision = 0
    var changed: () -> Void = {}

    var body: some View {
        Section {
            CloudProviderPicker(selection: $state.provider)
            .changedMark("models.provider")
            .onChange(of: state.provider) { changed() }
            .onChange(of: revision) { state.reload() }
            switch state.provider {
            case .claudeCode:
                Picker("Model", selection: $state.claude) {
                    ForEach(ClaudeModelChoice.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            case .codex, .geminiCLI:
                LabeledContent("Program") {
                    Text(state.provider.path ?? "Not installed").foregroundStyle(state.provider.path == nil ? .orange : .secondary)
                        .font(.system(.callout, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                }
                TextField("Model", text: $state.cliModel, prompt: Text("its own default"))
            case .anthropic, .openAI, .gemini, .custom:
                if state.provider == .custom {
                    TextField("Server", text: $state.strong.baseURL, prompt: Text("https://example.com/v1"))
                        .font(.system(.body, design: .monospaced))
                }
                HStack {
                    if state.strongModels.isEmpty {
                        TextField("Model", text: $state.strong.model, prompt: Text(Self.modelHint(state.provider)))
                    } else {
                        Picker("Model", selection: $state.strong.model) {
                            if !state.strongModels.contains(state.strong.model) {
                                Text(state.strong.model.isEmpty ? "Choose…" : state.strong.model).tag(state.strong.model)
                            }
                            ForEach(state.strongModels, id: \.self) { Text($0).tag($0) }
                        }
                    }
                    Button("Load Models") { state.loadStrongModels() }
                }
                SecureField("API key", text: $state.strong.apiKey)
            }
            if state.provider != .claudeCode {
                HStack {
                    Button(state.strongTesting ? "Testing…" : "Test") { state.testStrong() }.disabled(state.strongTesting)
                    if !state.strongResult.isEmpty {
                        Text(state.strongResult).font(.callout).foregroundStyle(state.strongOK ? .green : .orange)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        } header: {
            Text("Cloud provider and model")
        } footer: {
            Footnote(AIModelSettings.strongNote(state.provider))
        }
    }

    static func modelHint(_ p: AIProvider) -> String {
        switch p {
        case .anthropic: "e.g. claude-opus-5-5"
        case .gemini: "e.g. gemini-2.5-pro"
        default: "e.g. gpt-5"
        }
    }
}

/// Who the cloud model is, grouped: apps on this Mac, APIs, your own server. Settings ▸ Models and the assistant
/// share it, so both always name the same one.
struct CloudProviderPicker: View {
    @Binding var selection: AIProvider
    var body: some View {
        Picker("Provider", selection: $selection) {
            ForEach(AIProvider.Kind.allCases, id: \.self) { kind in
                Section(kind.rawValue) {
                    ForEach(AIProvider.allCases.filter { $0.kind == kind }, id: \.self) { Text($0.title).tag($0) }
                }
            }
        }
    }
}

/// Settings state: every change is saved at once (the key sealed through the Vault).
@MainActor
final class AIModelSettingsState: ObservableObject {
    @Published var local = LocalModelChoice.current { didSet { UserDefaults.standard.set(local.rawValue, forKey: LocalModelChoice.key) } }
    @Published var apple = AppleModelChoice.current { didSet { UserDefaults.standard.set(apple.rawValue, forKey: AppleModelChoice.key) } }
    @Published var claude = ClaudeModelChoice.current { didSet { UserDefaults.standard.set(claude.rawValue, forKey: ClaudeModelChoice.key) } }
    @Published var provider = AIProvider.current {
        didSet {
            UserDefaults.standard.set(provider.rawValue, forKey: AIProvider.key)
            strong = provider.apiConfig(); cliModel = provider.cliModel; strongModels = []; strongResult = ""
        }
    }
    @Published var strong = AIProvider.current.apiConfig() {
        didSet { if strong != oldValue, !provider.isCLI { strong.save(); strongResult = "" } }
    }
    @Published var cliModel = AIProvider.current.cliModel { didSet { provider.cliModel = cliModel } }
    @Published var strongModels: [String] = []
    @Published var strongResult = ""
    @Published var strongOK = false
    @Published var strongTesting = false
    @Published var config = CustomAIConfig.load() { didSet { if config != oldValue { config.save(); result = "" } } }
    @Published var plainWords = CommandExplainer.isOn { didSet { CommandExplainer.isOn = plainWords } }
    @Published var models: [String] = []
    @Published var result = ""
    @Published var ok = false
    @Published var testing = false

    /// Reads the saved choices again: Restore Defaults and Undo change them behind this view.
    func reload() {
        if local != LocalModelChoice.current { local = LocalModelChoice.current }
        if apple != AppleModelChoice.current { apple = AppleModelChoice.current }
        if claude != ClaudeModelChoice.current { claude = ClaudeModelChoice.current }
        if provider != AIProvider.current { provider = AIProvider.current }
    }

    /// A harmless, obviously ordinary pattern: a working model calls it Safe.
    static let testPattern = "Program: Finder (/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder)\n"
        + "Activity: opened files: r ~/Documents/*\nSigner of the program it concerns: Apple, trusted\n"
        + "Local risk heuristic: routine\nSeen 120 times. Example target: ~/Documents/notes.txt"

    func loadModels() {
        let config = self.config
        Task {
            do {
                let list = try await CustomAIModel.models(config)
                models = list
                if config.model.isEmpty, let first = list.first { self.config.model = first }
                result = list.isEmpty ? "The server lists no models." : "\(list.count) models"
                ok = !list.isEmpty
            } catch {
                result = "Can't reach the server: \(error.localizedDescription)"
                ok = false
            }
        }
    }

    func loadStrongModels() {
        let config = strong
        Task {
            do {
                strongModels = try await CustomAIModel.models(config)
                if strong.model.isEmpty, let first = strongModels.first { strong.model = first }
                strongResult = strongModels.isEmpty ? "No models listed." : "\(strongModels.count) models"
                strongOK = !strongModels.isEmpty
            } catch {
                strongResult = "Can't reach it: \(error.localizedDescription)"
                strongOK = false
            }
        }
    }

    /// One short real question: proves the program or key, the model and that an answer comes back.
    func testStrong() {
        let provider = self.provider
        strongTesting = true
        Task {
            let start = Date()
            do {
                let text = try await StrongAI.complete(system: "Answer with one word.", prompt: "Reply with the word OK.",
                                                       provider: provider, maxTokens: 200)
                strongOK = !text.isEmpty
                strongResult = String(format: "Works: answered in %.1f s", Date().timeIntervalSince(start))
            } catch {
                strongOK = false
                strongResult = error.localizedDescription
            }
            strongTesting = false
        }
    }

    /// One real triage: proves the address, the model and the answer format together.
    func test() {
        let model = CustomAIModel(config: config)
        testing = true
        Task {
            let start = Date()
            do {
                let v = try await model.triage(Self.testPattern)
                ok = v.verdict != .unknown
                result = ok ? String(format: "Works: %@ in %.1f s", v.verdict.rawValue.capitalized, Date().timeIntervalSince(start))
                    : "It answered, but not in the expected form."
            } catch {
                ok = false
                result = error.localizedDescription
            }
            testing = false
        }
    }
}
