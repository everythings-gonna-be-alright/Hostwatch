import Foundation
import Testing
@testable import Hostwatch

/// The Rules tab's counts come from an index built once per revision: it must follow every decision at once.
@MainActor @Suite struct PatternIndexTests {
    @Test func theIndexFollowsDecisions() throws {
        _ = TestEnv.ready
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-index-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = SignatureStore(directory: dir)
        store.observe(ActivityEvent(kind: .net, time: "", pid: 3, ppid: 1, name: "App", proc: "/Applications/App.app/Contents/MacOS/App",
                                    target: "1.2.3.4:8443", extra: "TCP", parent: "/sbin/launchd"))
        let key = try #require(store.allEntries.first?.id)
        #expect(store.decided(noted: "Baseline: App").isEmpty && store.yourDecisionCount == 0)
        store.set(.safe, keys: [key], source: "baseline", note: "Baseline: App")
        #expect(store.decided(noted: "Baseline: App").map(\.id) == [key])
        store.set(.suspicious, keys: [key], source: "you", note: "Marked by you")
        #expect(store.decided(noted: "Baseline: App").isEmpty)
        #expect(store.yourDecisionCount == 1)
    }
}
