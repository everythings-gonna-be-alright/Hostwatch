import Foundation
import Testing
@testable import Hostwatch

/// What isn't watched lives in Protection (ADR 0028): your lines, and a switch on an app's Files and Network cards.
@Suite struct NotWatchedTests {
    static let ncdu = "/opt/homebrew/Cellar/ncdu/2.9.2/bin/ncdu"

    @Test func anAppsFileActivityIsLeftOutButNotItsSensitiveReads() {
        let rules = ExclusionRules(text: "files-of:/opt/homebrew/Cellar/ncdu\nkeep:\(home)/.ssh\n")
        #expect(rules.excludes(file(Self.ncdu, pid: 1, "r", "\(home)/Movies/big.mov")))
        #expect(rules.excludes(file(Self.ncdu, pid: 1, "r", "/Library/Caches")))
        #expect(!rules.excludes(file(Self.ncdu, pid: 1, "r", "\(home)/.ssh/id_ed25519")))          // always watched
        #expect(!rules.excludes(file(Self.ncdu, pid: 1, "r", "\(home)/.ssh")))
        #expect(!rules.excludes(exec(Self.ncdu, pid: 1, ppid: 0, parent: "/bin/zsh")))            // its launch
        #expect(!rules.excludes(net(Self.ncdu, pid: 1, to: "1.2.3.4:443")))                      // its connections
        #expect(!rules.excludes(file("/tmp/ncdu", pid: 2, "r", "\(home)/Movies/big.mov")))       // a namesake
    }

    @Test func anAppsConnectionsAreMutedButNotAThreatListHit() {
        let rules = ExclusionRules(text: "net-of:/Applications/Slack.app\n")
        var e = net("/Applications/Slack.app/Contents/MacOS/Slack", pid: 3, to: "1.2.3.4:443", host: "slack.com")
        #expect(!rules.excludes(e))                         // the collector and the first check let it through
        #expect(rules.mutesConnection(e) && rules.hides(e))
        e.knownBad = "ThreatFox: a command server"
        #expect(!rules.hides(e))
        #expect(!rules.mutesConnection(net("/usr/bin/curl", pid: 4, to: "1.2.3.4:443")))
    }

    @Test func theCollectorAgrees() {
        let rules = Agent.compileRules(["files-of:/opt/homebrew/Cellar/ncdu", "keep:\(home)/.ssh", "net-of:/usr/bin/curl"])
        func ev(_ kind: String, _ proc: String, _ target: String) -> AgentEvent {
            AgentEvent([("kind", .str(kind)), ("name", .str((proc as NSString).lastPathComponent)), ("proc", .str(proc)),
                        ("target", .str(target))])
        }
        #expect(Agent.isExcluded(rules, ev("file", Self.ncdu, "\(home)/Movies/x")))
        #expect(!Agent.isExcluded(rules, ev("file", Self.ncdu, "\(home)/.ssh/config")))
        #expect(!Agent.isExcluded(rules, ev("exec", Self.ncdu, Self.ncdu)))
        #expect(!Agent.isExcluded(rules, ev("net", "/usr/bin/curl", "1.2.3.4:443")))   // the app mutes it, after threat lists
    }

    @Test func cardsCompileToLines() {
        let files = [AppFileRules(app: "/opt/homebrew/Cellar/ncdu/2.9.2/bin/ncdu", notWatched: true), AppFileRules(app: "/x/y")]
        let network = [AppRules(app: "/Applications/Slack.app", notWatched: true), AppRules(app: "curl", notWatched: true)]
        let lines = NotWatched.cardLines(files: files, network: network,
                                         places: [CustomPlace(path: "/Users/me/Secret", isFolder: true)], home: "/Users/me")
        #expect(lines.contains("files-of:/opt/homebrew/Cellar/ncdu"))                 // a brew upgrade keeps it
        #expect(lines.contains("net-of:/Applications/Slack.app"))
        #expect(!lines.contains { $0.hasPrefix("net-of:curl") })                       // a name is chosen by the program
        #expect(lines.contains("keep:/Users/me/.ssh") && lines.contains("keep:/Users/me/Secret"))
        #expect(lines.contains("keep:/Users/me/Library/Keychains"))
        #expect(!lines.contains { $0.hasPrefix("files-of:/x/y") })
        #expect(NotWatched.cardLines(files: [], network: network, places: [], home: "/Users/me")
            .allSatisfy { !$0.hasPrefix("keep:") })
    }

    @Test func savedCardsFromBeforeStillRead() throws {
        let file = try JSONDecoder().decode(AppFileRules.self, from: Data(#"{"app":"/x","everywhere":"decides","places":[]}"#.utf8))
        #expect(file.notWatched == nil && file.ruleCount == 0)
        let net = try JSONDecoder().decode(AppRules.self, from: Data(#"{"app":"/x","everywhere":"firewall","destinations":[]}"#.utf8))
        #expect(net.notWatched == nil)
        #expect(AppRules(app: "/x", notWatched: true).ruleCount == 1)                 // a card with only the switch stays
    }

    @MainActor @Test func yourLinesByWhereTheyAreShown() {
        let defaults = UserDefaults(suiteName: "NotWatchedTests-\(UUID())")!
        defaults.set("file:/dev/*\nnet:127.0.0.1:*\n/opt/tool\nproc:/usr/libexec/*\n", forKey: NotWatchedList.key)
        let list = NotWatchedList(defaults: defaults)
        #expect(list.lines(.files) == ["file:/dev/*"] && list.lines(.network) == ["net:127.0.0.1:*"])
        #expect(list.lines(.programs) == ["/opt/tool", "proc:/usr/libexec/*"])
        list.add("file:/Volumes/Backup/*")
        list.remove("/opt/tool")
        #expect(list.lines(.files).count == 2 && list.lines(.programs) == ["proc:/usr/libexec/*"])
        list.cardLines = ["files-of:/opt/homebrew/Cellar/ncdu"]
        #expect(list.lines(.programs).count == 1 && list.allLines.contains("files-of:/opt/homebrew/Cellar/ncdu"))
        #expect(defaults.string(forKey: NotWatchedList.key)?.contains("files-of") == false)     // cards aren't your lines
        #expect(list.rules.excludes(file(Self.ncdu, pid: 1, "r", "/Volumes/Backup/a")))
    }

    @Test func theMenuNamesAProgramByItsPath() {
        let e = exec(Self.ncdu, pid: 1, ppid: 0, parent: "/bin/zsh")
        #expect(e.exclusionSuggestions.first?.1 == "/opt/homebrew/Cellar/ncdu")
    }

    @Test func linesReadAsPlainWords() {
        #expect(NotWatched.shown("file:/System/*") == .init(title: "System", detail: "/System and everything inside", symbol: "folder"))
        #expect(NotWatched.shown("file:*/Library/Caches/*").detail == "Any Library/Caches folder and everything inside")
        #expect(NotWatched.shown("file:*.dylib").title == "Files ending .dylib")
        #expect(NotWatched.shown("net:127.0.0.1:*").title == "This Mac (127.0.0.1)")
        #expect(NotWatched.shown("net:[::1]:").detail == "Its own connections, any port")
        #expect(NotWatched.shown("net:*.example.com:443") == .init(title: "example.com", detail: "And every address under it, port 443", symbol: "globe"))
        #expect(NotWatched.shown("/opt/homebrew/Cellar/ncdu").title == "ncdu")
        #expect(NotWatched.shown("curl").detail == "Any program called curl")
        #expect(NotWatched.shown("proc:/usr/bin/make").detail == "Only what it starts, /usr/bin/make")
    }

    @Test func everyScopeHasDefaultsToFold() {
        #expect(NotWatchedList.defaults(.files).count == 9)
        #expect(NotWatchedList.defaults(.network).count == 2)
        #expect(NotWatchedList.defaults(.programs).count == 3)
    }
}
