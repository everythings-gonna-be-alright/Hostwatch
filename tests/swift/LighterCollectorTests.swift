import Foundation
import Testing
@testable import Hostwatch

/// Shortcuts that must never change an answer, only what it costs.
@Suite struct LighterCollector {
    /// The question asked before a message is unpacked agrees with `normalize`, whatever came before it.
    @Test func aRepeatIsOnlyWhatNormalizeWouldDrop() {
        let agent = Agent()
        let shell = ESShape.Process(path: "/bin/zsh", pid: 900, ppid: 1, generation: 5)
        var again = shell; again.generation = 6                          // the same pid, a new program
        let id = ExecID(pid: 900, generation: 5), next = ExecID(pid: 900, generation: 6)
        #expect(!agent.isRepeatedOpen(id, path: "/tmp/hw-a"))
        #expect(!agent.isRepeatedOpen(id, path: "/tmp/hw-a"))            // asking remembers nothing
        #expect(agent.normalize(ESShape.open(caller: shell, path: "/tmp/hw-a", fflag: 1)) != nil)
        #expect(agent.isRepeatedOpen(id, path: "/tmp/hw-a"))
        #expect(agent.normalize(ESShape.open(caller: shell, path: "/tmp/hw-a", fflag: 1)) == nil)
        #expect(!agent.isRepeatedOpen(id, path: "/tmp/hw-b"))
        #expect(!agent.isRepeatedOpen(next, path: "/tmp/hw-a"))          // not in the lineage yet: unpacked, so it is learned
        _ = agent.normalize(ESShape.open(caller: again, path: "/tmp/hw-b", fflag: 1))
        #expect(agent.lineage.execution(ofPid: 900) == next)
        #expect(!agent.isRepeatedOpen(id, path: "/tmp/hw-a"))
    }

    @Test func aRepeatRunsOut() {
        let recent = RecentSet<String>(ttl: 120)
        #expect(!recent.seen("a", now: 0))
        #expect(recent.has("a", now: 119) && !recent.has("a", now: 120) && !recent.has("b", now: 1))
    }

    @Test func newlinesAreFoundInASliceToo() {
        let whole = Data("xx\nab\ncd\nef".utf8)
        for data in [whole, whole.dropFirst(2), whole.dropFirst(3), Data(), Data("none".utf8)] {
            for i in data.startIndex...data.endIndex {
                #expect(HUDModel.newline(in: data, from: i) == data[i...].firstIndex(of: 0x0A))
                #expect(HUDModel.lastNewline(in: data, before: i) == data[..<i].lastIndex(of: 0x0A))
            }
        }
    }

    @Test func oneProgramIsIdentifiedOncePerPass() {
        let asked = MemoCache<String, Int>(limit: 10)
        let identify = BaselinePolicy.once { path in
            asked.set(path, (asked.get(path) ?? 0) + 1)
            return (nil, path == "/a")
        }
        #expect(identify("/a").trusted && identify("/a").trusted && !identify("/b").trusted)
        #expect(asked.get("/a") == 1 && asked.get("/b") == 1)
    }

    @Test func anUnknownFlagNeverOpensTheApp() {
        #expect(CommandLineHelp.answer(["Hostwatch"]) == nil)
        #expect(CommandLineHelp.answer(["Hostwatch", "-psn_0_123", "-AppleLanguages", "(en)"]) == nil)
        #expect(CommandLineHelp.answer(["Hostwatch", "--help"])?.code == 0)
        #expect(CommandLineHelp.answer(["Hostwatch", "--exprot-history"])?.code == 64)
        #expect(CommandLineHelp.answer(["Hostwatch", "--signing-check"])?.text.contains("--signing-check") == true)
    }
}
