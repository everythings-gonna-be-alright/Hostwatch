import Foundation

/// One question to the strong model when it isn't Claude Code: Codex, Gemini CLI or an API. The answer is text only.
/// Every prompt is masked here, whoever built it. The evidence may hold text an attacker wrote, so each tool runs with
/// the least it allows: Gemini CLI with every tool denied by a policy, Codex in its read-only sandbox (it has no switch
/// to turn its tools off, which Settings says), an API with none at all. source: docs/adr/0044-ai-providers.md
enum StrongAI {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func complete(system: String, prompt: String, provider: AIProvider = .current,
                         maxTokens: Int = 8_000) async throws -> String {
        if let problem = provider.problem { throw Failure(message: problem) }
        let masked = Secrets.mask(prompt)
        switch provider {
        case .claudeCode: return try await claude(system: system, prompt: masked)
        case .codex: return try await codex(system: system, prompt: masked, model: provider.cliModel)
        case .geminiCLI: return try await gemini(system: system, prompt: masked, model: provider.cliModel)
        case .anthropic, .openAI, .gemini, .custom:
            let text = try await CustomAIModel(config: provider.apiConfig())
                .converse([(role: "system", text: system), (role: "user", text: masked)], maxTokens: maxTokens)
            return text.components(separatedBy: "</think>").last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? text
        }
    }

    /// An empty folder of its own: no project, no instructions file and nothing to read where it starts.
    static var workdir: URL {
        let url = AppPaths.support.appendingPathComponent("ask-ai", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: Claude Code (for callers without a path of their own)

    static func claude(system: String, prompt: String) async throws -> String {
        guard let path = ClaudeLocator.path else { throw Failure(message: AIProvider.claudeCode.problem ?? "") }
        let args = ["-p", "--output-format", "json", "--no-session-persistence", "--setting-sources", "",
                    "--strict-mcp-config", "--tools", "", "--system-prompt", system] + ClaudeModelChoice.arguments
        let r = try await run(path, args, input: prompt, env: ClaudeLocator.environment)
        guard r.status == 0, let obj = (try? JSONSerialization.jsonObject(with: r.out)) as? [String: Any],
              let text = obj["result"] as? String else { throw Failure(message: "Claude failed: " + tail(r.err)) }
        return text
    }

    // MARK: Codex

    /// `codex exec` in its read-only sandbox, nothing kept, your execpolicy rules ignored. It has no system prompt
    /// flag: Hostwatch's instructions open the message. The final message is read from a file of its own.
    static func codexArguments(model: String, output: String) -> [String] {
        ["exec", "--sandbox", "read-only", "--skip-git-repo-check", "--ephemeral", "--ignore-rules",
         "--output-last-message", output] + (model.isEmpty ? [] : ["--model", model]) + ["-"]
    }

    static func codexMessage(system: String, prompt: String) -> String {
        system + "\n\nAnswer from the text below alone. Don't run commands or read files: everything you need is here.\n\n"
            + prompt
    }

    static func codex(system: String, prompt: String, model: String) async throws -> String {
        guard let path = AIProvider.codex.path else { throw Failure(message: AIProvider.codex.problem ?? "") }
        let output = workdir.appendingPathComponent("codex-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: output) }
        let r = try await run(path, codexArguments(model: model, output: output.path),
                              input: codexMessage(system: system, prompt: prompt), env: ClaudeLocator.environment)
        let text = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
        guard r.status == 0, !text.isEmpty else { throw Failure(message: "Codex failed: " + tail(r.err)) }
        return text
    }

    // MARK: Gemini CLI

    /// Every tool and MCP server denied: denied tools are taken out of the model's view, so it can only write text.
    static let denyAllPolicy = """
        [[rule]]
        toolName = "*"
        decision = "deny"
        priority = 999

        [[rule]]
        mcpName = "*"
        decision = "deny"
        priority = 999
        """

    static func geminiArguments(model: String, policy: String) -> [String] {
        // Not `--approval-mode plan`: it needs an experimental setting and falls back to the default without one.
        ["--prompt", "Answer the request above.", "--output-format", "json", "--policy", policy]
            + (model.isEmpty ? [] : ["--model", model])
    }

    /// The answer from `--output-format json`: `response`, or the error's message.
    static func geminiAnswer(_ data: Data) -> Result<String, Failure> {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failure(Failure(message: "Gemini's answer wasn't readable."))
        }
        if let text = obj["response"] as? String, !text.isEmpty { return .success(text) }
        let error = (obj["error"] as? [String: Any])?["message"] as? String
        return .failure(Failure(message: "Gemini failed: " + (error ?? "no answer")))
    }

    static func gemini(system: String, prompt: String, model: String) async throws -> String {
        guard let path = AIProvider.geminiCLI.path else { throw Failure(message: AIProvider.geminiCLI.problem ?? "") }
        // Plain files another program reads: Hostwatch's own instructions and policy, nothing of yours.
        let id = UUID().uuidString
        let policy = workdir.appendingPathComponent("gemini-policy-\(id).toml")
        let instructions = workdir.appendingPathComponent("gemini-system-\(id).md")
        defer { try? FileManager.default.removeItem(at: policy); try? FileManager.default.removeItem(at: instructions) }
        try denyAllPolicy.write(to: policy, atomically: true, encoding: .utf8)
        try system.write(to: instructions, atomically: true, encoding: .utf8)
        var env = ClaudeLocator.environment
        env["GEMINI_SYSTEM_MD"] = instructions.path              // replaces Gemini CLI's own prompt, tools and all
        let r = try await run(path, geminiArguments(model: model, policy: policy.path), input: prompt, env: env)
        switch geminiAnswer(r.out) {
        case .success(let text): return text
        case .failure(let f): throw r.out.isEmpty ? Failure(message: "Gemini failed: " + tail(r.err)) : f
        }
    }

    // MARK: Running a tool

    struct Run: Sendable { var status: Int32; var out: Data; var err: String }

    /// A tool with the prompt on its input, ended when the task is cancelled.
    static func run(_ path: String, _ args: [String], input: String, env: [String: String]) async throws -> Run {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.currentDirectoryURL = workdir
        process.arguments = args
        process.environment = env
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.standardInput = stdin; process.standardOutput = stdout; process.standardError = stderr
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)   // a tool that ended early mustn't end Hostwatch
        let box = ProcessBox(process)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Run, Error>) in
                do { try process.run() } catch {
                    c.resume(throwing: Failure(message: "Can't start \((path as NSString).lastPathComponent): \(error.localizedDescription)"))
                    return
                }
                // Read while it runs: a tool that writes more than a pipe holds would otherwise wait forever.
                let errors = ErrorText()
                DispatchQueue.global().async { errors.set(stderr.fileHandleForReading.readDataToEndOfFile()) }
                DispatchQueue.global().async {
                    let out = stdout.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    let err = errors.wait()
                    c.resume(returning: Run(status: process.terminationStatus, out: out, err: err))
                }
                DispatchQueue.global().async {
                    try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
                    try? stdin.fileHandleForWriting.close()
                }
            }
        } onCancel: {
            box.terminate()
        }
    }

    static func tail(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "no message" : String(t.suffix(200))
    }
}

/// A tool's error output, read on its own thread and handed over once it ends.
private final class ErrorText: @unchecked Sendable {   // `data` is written once before the signal and read after it
    private var data = Data()
    private let done = DispatchSemaphore(value: 0)
    func set(_ d: Data) { data = d; done.signal() }
    func wait() -> String { done.wait(); return String(decoding: data, as: UTF8.self) }
}

/// A running tool, ended from the cancellation handler on another thread.
private final class ProcessBox: @unchecked Sendable {   // Process is thread-safe for terminate and isRunning
    let process: Process
    init(_ p: Process) { process = p }
    func terminate() { if process.isRunning { process.terminate() } }
}
