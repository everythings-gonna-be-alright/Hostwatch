import Foundation
import Testing
@testable import Hostwatch

/// Codex, Gemini CLI and the APIs in Claude's place: each runs with the least it allows, and answers as text.
@Suite struct AIProviders {
    @Test func codexRunsReadOnlyAndKeepsNothing() {
        let args = StrongAI.codexArguments(model: "gpt-5", output: "/tmp/out.txt")
        #expect(args.first == "exec" && args.last == "-")
        #expect(args.contains("--ephemeral") && args.contains("--ignore-rules") && args.contains("--skip-git-repo-check"))
        let sandbox = args.firstIndex(of: "--sandbox").map { args[$0 + 1] }
        #expect(sandbox == "read-only")
        #expect(!args.contains { $0.contains("danger") || $0 == "--yolo" || $0.contains("full-auto") })
        #expect(StrongAI.codexArguments(model: "", output: "/x").contains("--model") == false)
        // No system prompt flag: Hostwatch's instructions open the message.
        #expect(StrongAI.codexMessage(system: "RULES", prompt: "EVIDENCE").hasPrefix("RULES"))
    }

    @Test func geminiDeniesEveryToolAndAnswersInJSON() throws {
        let args = StrongAI.geminiArguments(model: "", policy: "/p.toml")
        #expect(args.firstIndex(of: "--policy").map { args[$0 + 1] } == "/p.toml")
        #expect(args.firstIndex(of: "--output-format").map { args[$0 + 1] } == "json")
        #expect(!args.contains("--yolo") && !args.contains("yolo"))
        #expect(StrongAI.denyAllPolicy.contains("toolName = \"*\"") && StrongAI.denyAllPolicy.contains("mcpName = \"*\""))
        #expect(StrongAI.denyAllPolicy.components(separatedBy: "decision = \"deny\"").count == 3)
        #expect(!StrongAI.denyAllPolicy.contains("allow"))
        #expect(try StrongAI.geminiAnswer(Data(#"{"response":"SAFE","stats":{}}"#.utf8)).get() == "SAFE")
        if case .failure(let f) = StrongAI.geminiAnswer(Data(#"{"error":{"message":"quota"}}"#.utf8)) {
            #expect(f.message.contains("quota"))
        } else { Issue.record("an error answer read as success") }
    }

    @Test func openAIsOwnAPIGetsItsOwnParameters() {
        let openAI = CustomAIConfig(baseURL: "https://api.openai.com/v1", model: "gpt-5")
        let body = CustomAIModel.body(openAI, [(role: "user", text: "hi")], maxTokens: 100)
        #expect(body["max_completion_tokens"] as? Int == 100 && body["max_tokens"] == nil && body["temperature"] == nil)
        let gemini = CustomAIConfig(baseURL: AIProvider.gemini.defaultBaseURL, model: "gemini-2.5-pro")
        let other = CustomAIModel.body(gemini, [(role: "user", text: "hi")], maxTokens: 100)
        #expect(other["max_tokens"] as? Int == 100 && other["temperature"] as? Int == 0)
    }

    @Test func theClaudeAPISpeaksMessagesNotChatCompletions() throws {
        let config = CustomAIConfig(baseURL: AIProvider.anthropic.defaultBaseURL, model: "claude-opus-5-5")
        #expect(config.anthropicStyle && !config.openAIStyle)
        let secret = "ghp_" + String(repeating: "b", count: 36)
        let body = AnthropicMessages.body(config, [(role: "system", text: "rules"), (role: "user", text: secret)], maxTokens: 100)
        #expect(body["system"] as? String == "rules" && body["temperature"] == nil)
        #expect(body["max_tokens"] as? Int == AnthropicMessages.leastTokens, "thinking needs room before the answer")
        let messages = body["messages"] as? [[String: String]] ?? []
        #expect(messages.count == 1 && messages[0]["role"] == "user" && messages[0]["content"]?.contains(String(repeating: "b", count: 36)) == false)
        let reply = #"{"content":[{"type":"thinking","thinking":""},{"type":"text","text":"SAFE"}],"stop_reason":"end_turn"}"#
        #expect(try AnthropicMessages.answer(Data(reply.utf8)) == "SAFE")
        #expect(throws: CustomAIError.self) { try AnthropicMessages.answer(Data(#"{"content":[],"stop_reason":"refusal"}"#.utf8)) }
    }

    @Test func thePickerGroupsAppsAPIsAndYourOwnServer() {
        #expect(AIProvider.allCases.filter { $0.kind == .app } == [.claudeCode, .codex, .geminiCLI])
        #expect(AIProvider.allCases.filter { $0.kind == .api } == [.anthropic, .openAI, .gemini])
        #expect(AIProvider.allCases.filter { $0.kind == .server } == [.custom])
        #expect(AIProvider.anthropic.receiver == "Anthropic" && AIProvider.anthropic.name == "Claude")
    }

    @Test func secretsAreMaskedWhoeverAnswers() {
        let body = CustomAIModel.body(CustomAIConfig(), [(role: "system", text: "rules"), (role: "user", text: "ghp_" + String(repeating: "a", count: 36))],
                                      maxTokens: 10)
        let messages = body["messages"] as? [[String: String]] ?? []
        #expect(messages.last?["content"]?.contains(String(repeating: "a", count: 36)) == false)
    }

    @Test func eachProviderSaysWhereEvidenceGoes() {
        #expect(AIProvider.claudeCode.receiver == "Anthropic")
        #expect(AIProvider.codex.receiver == "OpenAI" && AIProvider.openAI.receiver == "OpenAI")
        #expect(AIProvider.geminiCLI.receiver == "Google" && AIProvider.gemini.receiver == "Google")
        #expect(AIProvider.allCases.filter(\.isCLI) == [.claudeCode, .codex, .geminiCLI])
        #expect(AIProvider.saved(UserDefaults(suiteName: "hw-provider-\(UUID().uuidString)")!) == .claudeCode)
    }

    @Test func aToolGetsThePromptOnItsInputAndEndsWhenCancelled() async throws {
        let echoed = try await StrongAI.run("/bin/cat", [], input: "evidence", env: [:])
        #expect(echoed.status == 0 && String(decoding: echoed.out, as: UTF8.self) == "evidence")
        let start = Date()
        let task = Task { try await StrongAI.run("/bin/sleep", ["30"], input: "", env: [:]) }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        _ = try? await task.value
        #expect(Date().timeIntervalSince(start) < 10)
    }
}
