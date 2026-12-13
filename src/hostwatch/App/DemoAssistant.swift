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

    /// What tracing CleanMyDisk finds, in trace_process's shape, so the chat draws its map. The demo writes no
    /// history for a real trace to read.
    static func cleanerTrace() -> Assistant.Found {
        let now = Date(), home = AppPaths.userHome
        func stamp(_ d: Date) -> String { d.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true)) }
        let trace: [String: Any] = [
            "process": ["pid": 4012, "name": "CleanMyDisk", "path": home + "/Downloads/CleanMyDisk.app/Contents/MacOS/CleanMyDisk",
                        "started": stamp(now.addingTimeInterval(-1500)), "running": true, "cpu_seconds": 42.0, "peak_memory_bytes": 182e6],
            "ancestors": [["pid": 1, "name": "launchd"]],
            "child_count": 7,
            "children": [["pid": 4050, "name": "sh", "depth": 1]] + (4060...4065).map { ["pid": $0, "name": "curl", "depth": 2] },
            "usage": [3.0, 9, 14, 6, 11, 4].enumerated().map { ["time": stamp(now.addingTimeInterval(Double($0.offset * 240 - 1440))), "cpu_percent": $0.element, "memory_bytes": 182e6] },
            "file_opens": 5,
            "folders": [["name": home + "/Library/Keychains", "count": 1], ["name": home + "/Library/Safari", "count": 1],
                        ["name": home + "/Library/LaunchAgents", "count": 1], ["name": home + "/Downloads", "count": 2]],
            "connections": 9,
            "hosts": [["name": "update.cleanmydisk-cdn.xyz", "count": 8], ["name": "91.215.85.17", "count": 1]],
        ]
        let data = try? JSONSerialization.data(withJSONObject: trace)
        return Assistant.Found(text: data.flatMap { String(data: $0, encoding: .utf8) } ?? "",
                               result: data.flatMap { AssistantResult(tool: "trace_process", data: $0) })
    }
}
#endif
