import Foundation
import Testing
@testable import Hostwatch

/// Work views do once per store revision, and not at all while their tab can't be seen.
@MainActor @Suite struct ViewMemoTests {
    @Test func madeOncePerKeyAndKeptWhileHidden() {
        let memo = ViewMemo<Int>()
        var made = 0
        func ask(_ key: Int, live: Bool) -> Int { memo.value(key, live: live) { made += 1; return key * 10 } }
        #expect(ask(1, live: true) == 10)
        #expect(ask(1, live: true) == 10)
        #expect(made == 1)
        #expect(ask(2, live: false) == 10)              // hidden: the last one, nothing worked out
        #expect(made == 1)
        #expect(ask(2, live: true) == 20)               // seen again: up to date
        #expect(made == 2)
    }

    @Test func aHiddenViewStillGetsAFirstValue() {
        let memo = ViewMemo<String>()
        #expect(memo.value(7, live: false) { "first" } == "first")
    }

    /// The background scans of Needs You read a pattern's status without the store: the same answer as the store's.
    @Test func backgroundStatusMatchesTheStore() throws {
        _ = TestEnv.ready
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hostwatch-memo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = SignatureStore(directory: dir)
        let a = exec("/usr/bin/make", pid: 11, ppid: 1, parent: "/bin/zsh", args: "make")
        let b = exec("/usr/bin/curl", pid: 12, ppid: 1, parent: "/bin/zsh", args: "curl x")
        let c = exec("/bin/ls", pid: 13, ppid: 1, parent: "/bin/zsh", args: "ls")
        for e in [a, b, c] { store.observe(e) }
        store.set(.suspicious, keys: [b.signatureKey])
        store.setProcessRule(.safe, kind: .exec, process: c.signatureProcess)
        for e in store.allEntries {
            #expect(SignatureStore.status(of: e, processRules: store.processRulesByKey) == store.status(forKey: e.id))
        }
    }
}
