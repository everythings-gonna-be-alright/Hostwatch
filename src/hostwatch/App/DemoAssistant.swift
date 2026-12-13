#if DEMO
import Foundation

/// The demo's assistant, for screenshots: it looks up what CleanMyDisk did, then answers from what it found.
@MainActor final class DemoAssistantBrain: AssistantBrain {
    var identity = "demo"
    var limits = AssistantLimits.claude
    var problem: String?
    private var calls = 0

    func reply(_ turns: [AssistantTurn], instructions: String, partial: @escaping @MainActor (String) -> Void) async throws -> String {
        try await Task.sleep(for: .milliseconds(400))
        // A lookup first, then the answer from what it found.
        calls += 1
        if calls % 2 == 1 { return "```hostwatch\n{\"tool\": \"trace_process\", \"arguments\": {\"pid\": 4012}}\n```" }
        return """
            **CleanMyDisk is the one to look at.** It came from a download, had its quarantine removed by `xattr`, \
            then read your Safari cookies and the login keychain.

            - It added **a launch agent**, so it starts at every login.
            - It sent data to **update.cleanmydisk-cdn.xyz**, a domain first seen today.

            Stop it from the map, or open the story for every step.
            """
    }

    func stop() {}
}
#endif
