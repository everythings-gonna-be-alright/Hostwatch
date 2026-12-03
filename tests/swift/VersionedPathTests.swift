import Foundation
import Testing
@testable import Hostwatch

/// An upgraded tool is found at its new version, so Needs You doesn't ask about the old one as an unknown developer.
@Suite struct VersionedPathTests {
    let tree: Set<String> = ["/opt", "/opt/homebrew", "/opt/homebrew/Cellar", "/opt/homebrew/Cellar/go",
                             "/opt/homebrew/Cellar/go/1.25.4", "/opt/homebrew/Cellar/go/1.25.10",
                             "/opt/homebrew/Cellar/go/1.25.10/bin", "/opt/homebrew/Cellar/go/1.25.10/bin/go",
                             "/opt/homebrew/Cellar/go/1.25.4/bin", "/opt/homebrew/Cellar/go/1.25.4/bin/go",
                             "/opt/homebrew/Cellar/gox", "/opt/homebrew/Cellar/gox/2.0", "/opt/homebrew/Cellar/gox/2.0/bin",
                             "/opt/homebrew/Cellar/gox/2.0/bin/go"]

    func current(_ path: String) -> String? {
        VersionedPath.current(path, exists: { tree.contains($0) }, children: { dir in
            tree.filter { ($0 as NSString).deletingLastPathComponent == dir }.map { ($0 as NSString).lastPathComponent }
        })
    }

    @Test func upgradedToolIsFoundAtItsNewestVersion() {
        #expect(current("/opt/homebrew/Cellar/go/1.25.1/bin/go") == "/opt/homebrew/Cellar/go/1.25.10/bin/go")
    }

    @Test func existingOrRenamedOrNumberlessPathsAreLeftAlone() {
        #expect(current("/opt/homebrew/Cellar/go/1.25.4/bin/go") == nil)          // exists
        #expect(current("/opt/homebrew/Cellar/go/1.25.1/bin/gofmt") == nil)       // no such program in any version
        #expect(current("/opt/homebrew/Cellar/golang/1.25.1/bin/go") == nil)      // a name without numbers never matches
        #expect(current("relative/1.0/go") == nil)
    }

    @Test func foldWritesDigitRunsAsPatternsDo() {
        #expect(VersionedPath.fold("go1.25.10") == "go#.#.#")
        #expect(VersionedPath.fold("2.1.88-beta3") == "#.#.#-beta#")
        #expect(VersionedPath.fold("ncdu") == "ncdu")
        #expect(VersionedPath.fold("") == "")
    }

    @Test func cachedAnswersAreKeptForAWhile() {
        let path = "/nonexistent-\(UUID().uuidString)/tool/1.2.3/bin/tool"
        let start = Date()
        #expect(VersionedPath.cached(path, now: start) == nil)
        #expect(VersionedPath.cached(path, now: start.addingTimeInterval(VersionedPath.keep - 1)) == nil)
        #expect(VersionedPath.cached(path, now: start.addingTimeInterval(VersionedPath.keep + 1)) == nil)
    }
}
