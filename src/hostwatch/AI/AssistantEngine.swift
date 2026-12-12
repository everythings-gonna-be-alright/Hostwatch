import Foundation
import FoundationModels

// Who answers in the assistant. All three get the same instructions and the same plain-text requests, so what the
// assistant may do is decided in one place, by Hostwatch, whichever model it is (ADR 0035).

/// The person's choice of who answers in the assistant, apart from the engine that classifies patterns.
enum AssistantEngine: String, CaseIterable, Sendable {
    case claude, onDevice, server

    var title: String {
        switch self {
        case .claude: AIProvider.current.name
        case .onDevice: "On-Device Model"
        case .server: "Your Server"
        }
    }
    var symbol: String {
        switch self {
        case .claude: "sparkles"
        case .onDevice: "laptopcomputer"
        case .server: "server.rack"
        }
    }
    var help: String {
        switch self {
        case .claude: AIProvider.current == .claudeCode ? "The best answers, through Claude Code on this Mac."
            : "The strong model you chose in Settings ▸ Models: \(AIProvider.current.title)."
        case .onDevice: "Apple's model. Nothing leaves this Mac. Fine for opening pages and simple questions. It is small, so check what it says."
        case .server: "Any OpenAI-compatible server: Ollama or LM Studio on this Mac, or one elsewhere."
        }
    }

    /// Where questions and lookups go, said under the chat all the time.
    func privacy(_ config: CustomAIConfig) -> String {
        switch self {
        case .claude: "Questions and what it looks up go to \(AIProvider.current.receiver), secrets masked."
        case .onDevice: "Nothing leaves this Mac."
        case .server where config.isLocal: "Your server runs on this Mac. Nothing leaves it."
        case .server: "Questions and what it looks up go to \(config.host), secrets masked."
        }
    }
}

/// One side of the conversation as a model gets it.
struct AssistantTurn: Equatable, Sendable {
    enum Role: String, Sendable { case user, assistant }
    var role: Role
    var text: String
    /// The person's own words, not the results of a lookup.
    var isQuestion = false
}

/// How much a model can take.
struct AssistantLimits: Equatable, Sendable {
    var result: Int           // characters of one lookup's result
    var conversation: Int     // characters of the conversation in all
    var rounds: Int           // lookups in a row for one question
    var brief = false         // the short instructions

    static let claude = AssistantLimits(result: 24_000, conversation: 400_000, rounds: 8)
    static let server = AssistantLimits(result: 10_000, conversation: 40_000, rounds: 6)
    static let onDevice = AssistantLimits(result: 2_200, conversation: 5_000, rounds: 3, brief: true)

    /// The newest turns that fit. The question being answered and the last turn always stay.
    func fit(_ turns: [AssistantTurn]) -> [AssistantTurn] {
        guard let last = turns.indices.last else { return [] }
        let question = turns.lastIndex { $0.isQuestion } ?? last
        var keep: Set<Int> = [question, last]
        var room = conversation - keep.reduce(0) { $0 + turns[$1].text.count }
        for i in turns.indices.reversed() where !keep.contains(i) {
            room -= turns[i].text.count
            guard room >= 0 else { break }
            keep.insert(i)
        }
        return keep.sorted().map { turns[$0] }
    }
}

@MainActor protocol AssistantBrain: AnyObject {
    /// Which model and where. Another one starts without the earlier conversation.
    var identity: String { get }
    var limits: AssistantLimits { get }
    /// Why it can't answer now, nil when it can.
    var problem: String? { get }
    func reply(_ turns: [AssistantTurn], instructions: String, partial: @escaping @MainActor (String) -> Void) async throws -> String
    func stop()
}

struct AssistantError: LocalizedError, Equatable {
    var errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

extension AssistantTurn {
    /// A whole conversation as one prompt, for a model that takes only one.
    static func flat(_ turns: [AssistantTurn]) -> String {
        guard turns.count > 1 else { return turns.first?.text ?? "" }
        return "The conversation so far:\n\n" + turns.map { ($0.role == .user ? "PERSON OR HOSTWATCH:\n" : "YOU:\n") + $0.text }.joined(separator: "\n\n")
            + "\n\nWrite your next reply."
    }
}

// MARK: - On-device

@MainActor final class OnDeviceBrain: AssistantBrain {
    let identity = "on-device"
    let limits = AssistantLimits.onDevice
    var problem: String? {
        let status = AppleOnDeviceModel().status()
        return status.isReady ? nil : status.label + "."
    }

    func reply(_ turns: [AssistantTurn], instructions: String, partial: @escaping @MainActor (String) -> Void) async throws -> String {
        do {
            return try await AppleOnDeviceModel().explain(AssistantTurn.flat(limits.fit(turns)), instructions: instructions)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AssistantError(Self.describe(error))
        }
    }

    static func describe(_ error: Error) -> String {
        switch error as? LanguageModelSession.GenerationError {
        case .guardrailViolation?: "Apple's model declined this: its safety filter flags security content. Ask Claude instead."
        case .exceededContextWindowSize?: "That is more than Apple's model can read at once. Ask something narrower, or ask Claude."
        default: "Apple's model didn't answer: \(error.localizedDescription) Try again, or ask Claude."
        }
    }

    func stop() {}
}

// MARK: - Your server

@MainActor final class ServerBrain: AssistantBrain {
    let config: CustomAIConfig
    init(_ config: CustomAIConfig) { self.config = config }

    var identity: String { "server \(config.baseURL) \(config.model)" }
    let limits = AssistantLimits.server
    var problem: String? {
        if case .unavailable(let why) = CustomAIModel(config: config).status() { return "Your server isn't set up: \(why)." }
        return nil
    }

    func reply(_ turns: [AssistantTurn], instructions: String, partial: @escaping @MainActor (String) -> Void) async throws -> String {
        try await CustomAIModel(config: config).converse(
            [(role: "system", text: instructions)] + limits.fit(turns).map { (role: $0.role.rawValue, text: $0.text) }, maxTokens: 2_000)
    }

    func stop() {}
}

// MARK: - Another strong model

/// Codex, Gemini or an API in Claude's place. An API keeps the conversation as turns. A command-line tool gets the
/// whole story each time: it keeps nothing between runs.
@MainActor final class ProviderBrain: AssistantBrain {
    let provider: AIProvider
    init(_ provider: AIProvider) { self.provider = provider }

    var identity: String { "provider \(provider.rawValue) \(provider.strongName)" }
    let limits = AssistantLimits.claude
    var problem: String? { provider.problem }

    func reply(_ turns: [AssistantTurn], instructions: String, partial: @escaping @MainActor (String) -> Void) async throws -> String {
        if let problem { throw AssistantError(problem) }
        do {
            if provider.isCLI {
                return try await StrongAI.complete(system: instructions, prompt: AssistantTurn.flat(limits.fit(turns)), provider: provider)
            }
            return try await CustomAIModel(config: provider.apiConfig()).converse(
                [(role: "system", text: instructions)] + limits.fit(turns).map { (role: $0.role.rawValue, text: $0.text) }, maxTokens: 4_000)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AssistantError(error.localizedDescription)
        }
    }

    func stop() {}
}

// MARK: - Claude

/// Claude Code kept running for one conversation, so a follow-up is quick and the instructions are cached. It gets no
/// tools, no MCP server and no settings of yours: it can only write text back. It ends after ten quiet minutes.
@MainActor final class ClaudeBrain: AssistantBrain {
    var identity: String { "claude \(ClaudeModelChoice.current.rawValue)" }
    let limits = AssistantLimits.claude
    var problem: String? { ClaudeLocator.path == nil ? "Claude Code isn't installed. Get it at claude.com/claude-code, or choose another model." : nil }

    /// The turns the running process already has.
    private var sent: [AssistantTurn] = []
    private var process: Process?
    private var input: FileHandle?
    private var waiting: CheckedContinuation<String, Error>?
    private var partial: (@MainActor (String) -> Void)?
    private var text = ""
    private var spent = 0.0
    private var idle: Task<Void, Never>?
    static let quiet: Duration = .seconds(600), patience: Duration = .seconds(180)

    static func arguments(instructions: String) -> [String] {
        ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
         "--no-session-persistence", "--setting-sources", "", "--strict-mcp-config", "--tools", "",
         "--system-prompt", instructions] + ClaudeModelChoice.arguments
    }

    /// One message as Claude Code reads it. The text always starts with Hostwatch's own words, so a question that
    /// begins with a slash is never taken for one of Claude Code's commands.
    static func line(_ text: String) -> Data {
        let message: [String: Any] = ["type": "user", "message": ["role": "user", "content": "Message:\n" + Secrets.mask(text)]]
        return ((try? JSONSerialization.data(withJSONObject: message)) ?? Data()) + Data("\n".utf8)
    }

    func reply(_ turns: [AssistantTurn], instructions: String, partial: @escaping @MainActor (String) -> Void) async throws -> String {
        guard let path = ClaudeLocator.path else { throw AssistantError(problem ?? "") }
        idle?.cancel()
        // The process has everything but the last turn: send only that. Otherwise start again with the whole story.
        let continues = process?.isRunning == true && !sent.isEmpty && Array(turns.dropLast()) == sent
        if !continues { try start(path, instructions: instructions) }
        let prompt = continues ? turns.last?.text ?? "" : AssistantTurn.flat(limits.fit(turns))
        text = ""
        self.partial = partial
        let data = Self.line(prompt), handle = input
        let answer = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<String, Error>) in
                waiting = c
                if Task.isCancelled { return finish(.failure(CancellationError())) }
                DispatchQueue.global(qos: .userInitiated).async { try? handle?.write(contentsOf: data) }   // more than a pipe holds would block
                idle = Task { [weak self] in
                    try? await Task.sleep(for: Self.patience)
                    if !Task.isCancelled { self?.finish(.failure(AssistantError("Claude didn't answer in three minutes."))); self?.stop() }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.stop() }
        }
        idle?.cancel()
        sent = turns + [AssistantTurn(role: .assistant, text: answer)]
        idle = Task { [weak self] in
            try? await Task.sleep(for: Self.quiet)
            if !Task.isCancelled { self?.stop() }
        }
        return answer
    }

    private func start(_ path: String, instructions: String) throws {
        stop()
        let workdir = AppPaths.support.appendingPathComponent("ask-claude", isDirectory: true)
        try? FileManager.default.createDirectory(at: workdir, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.currentDirectoryURL = workdir
        p.arguments = Self.arguments(instructions: instructions)
        p.environment = ClaudeLocator.environment
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        p.standardInput = stdin; p.standardOutput = stdout; p.standardError = stderr
        // Writing to a Claude that has just ended must fail, not end Hostwatch.
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let parser = StreamParser { [weak self, weak p] update in
            DispatchQueue.main.async { if let self, let p, self.process === p { self.take(update) } }
        }
        stdout.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { parser.feed(data) }
        }
        p.terminationHandler = { [weak self] ended in
            let said = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile().suffix(400), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                guard let self, self.process === ended else { return }
                self.process = nil
                self.finish(.failure(AssistantError(said.isEmpty ? "Claude Code ended before it answered." : said)))
            }
        }
        do { try p.run() } catch { throw AssistantError("Can't start Claude Code: \(error.localizedDescription)") }
        process = p
        input = stdin.fileHandleForWriting
        spent = 0
    }

    private func take(_ update: StreamParser.Update) {
        switch update {
        case .text(let delta):
            text += delta
            partial?(text)
        case .result(let result, let isError, _, _, let run):
            // One process reports its cost as a running total: count only what this answer added.
            if var run {
                (run.cost, spent) = (max(0, run.cost - spent), max(spent, run.cost))
                ClaudeUsage.shared.add(run, .assistant)
            }
            if isError { finish(.failure(AssistantError(result ?? "Claude returned an error."))) }
            else { finish(.success(text.isEmpty ? result ?? "" : text)) }
        }
    }

    private func finish(_ result: Result<String, Error>) {
        let c = waiting
        waiting = nil
        partial = nil
        c?.resume(with: result)
    }

    func stop() {
        idle?.cancel()
        let p = process
        process = nil
        sent = []
        try? input?.close()
        input = nil
        p?.terminate()
        finish(.failure(CancellationError()))
    }
}
