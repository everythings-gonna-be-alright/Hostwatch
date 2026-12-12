import Foundation
import Testing
@testable import Hostwatch

/// ⌘A on Patterns selects every row, groups included. What the selection stands for must stay quick to work out:
/// the window asks for it several times a redraw, and a scan of every pattern per selected group froze it.
@MainActor @Suite struct SelectAllTests {
    func store(programs: Int, each: Int) -> SignatureStore {
        let s = SignatureStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("sel-\(UUID().uuidString)"))
        s.showSeenOnce = true
        for p in 0..<programs {
            let proc = "/opt/tools/p\(p)/bin/tool\(p)"
            for i in 0..<each { _ = s.observe(file(proc, pid: 100 + p, "r", "/Users/me/src/proj\(i)/file.txt")) }
        }
        return s
    }

    @Test func selectingEveryGroupIsQuick() {
        let s = store(programs: 300, each: 40)                      // 12,000 patterns in 300 groups
        let groups = Set((0..<300).map { PatternItem.groupPrefix + "tool\($0)" })
        let start = Date()
        let keys = s.keys(forSelection: groups)
        let first = Date().timeIntervalSince(start)
        for _ in 0..<10 { _ = s.keys(forSelection: groups) }        // a redraw asks again: kept
        let took = Date().timeIntervalSince(start)
        #expect(keys.count == s.entries.count)
        #expect(first < 0.15, "first took \(first) s")
        #expect(took < 0.2, "took \(took) s")
        // A new pattern under a selected program counts at once, though views hear of it later.
        _ = s.observe(file("/opt/tools/p0/bin/tool0", pid: 100, "r", "/Users/me/src/new/file.txt"))
        #expect(s.keys(forSelection: groups).count == keys.count + 1)
    }
}
