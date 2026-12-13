import Foundation

/// The Claude API in Claude Code's place: Anthropic's Messages endpoint over plain HTTP (Swift has no official SDK).
/// Text in, text out, secrets masked in everything but Hostwatch's own instructions.
enum AnthropicMessages {
    static let version = "2026-10-21"
    /// Current models think before they answer, inside the same limit: a small one ran out before any text.
    static let leastTokens = 16_000

    static func converse(_ config: CustomAIConfig, _ turns: [(role: String, text: String)], maxTokens: Int) async throws -> String {
        guard let base = config.endpoint else { throw URLError(.badURL) }
        var request = request(base.appendingPathComponent("messages"), key: config.apiKey)
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body(config, turns, maxTokens: maxTokens))
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw CustomAIError.server(http.statusCode, String(decoding: data.prefix(300), as: UTF8.self))
        }
        return try answer(data)
    }

    /// No temperature: the API refuses one from version 2026-10-21.
    static func body(_ config: CustomAIConfig, _ turns: [(role: String, text: String)], maxTokens: Int) -> [String: Any] {
        let system = turns.filter { $0.role == "system" }.map(\.text).joined(separator: "\n\n")
        var body: [String: Any] = [
            "model": config.model, "max_tokens": max(maxTokens, leastTokens),
            "messages": turns.filter { $0.role != "system" }.map { ["role": $0.role, "content": Secrets.mask($0.text)] },
        ]
        if !system.isEmpty { body["system"] = system }
        return body
    }

    /// The text blocks of a reply. A refusal or a reply cut short says so instead of passing for an answer.
    static func answer(_ data: Data) throws -> String {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let content = obj["content"] as? [[String: Any]]
        else { throw CustomAIError.unreadable(String(decoding: data.prefix(200), as: UTF8.self)) }
        let text = content.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        switch obj["stop_reason"] as? String {
        case "refusal": throw CustomAIError.server(200, "Claude declined to answer this one.")
        case "max_tokens" where text.isEmpty: throw CustomAIError.server(200, "Claude ran out of room before answering.")
        default: return text
        }
    }

    static func models(_ config: CustomAIConfig) async throws -> [String] {
        guard let base = config.endpoint else { throw URLError(.badURL) }
        var request = request(base.appendingPathComponent("models"), key: config.apiKey)
        request.timeoutInterval = 10
        let (data, _) = try await URLSession.shared.data(for: request)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return ((obj?["data"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }
    }

    private static func request(_ url: URL, key: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue(version, forHTTPHeaderField: "anthropic-version")
        return request
    }
}
