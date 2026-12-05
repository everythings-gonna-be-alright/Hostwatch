import Foundation
import Testing
@testable import Hostwatch

/// A connection question warns in words when Always Allow covers far more than this destination ("TCP internet:443"
/// is any website), and says nothing under everyday answers.
@Suite struct AnswerScopeWords {
    @Test func webPatternsAreAnyWebsiteAndWide() {
        #expect(AnswerScope.place("TCP internet:443") == ("any website", true))
        #expect(AnswerScope.place("TCP internet:80") == ("any website without encryption (port 80)", true))
        #expect(AnswerScope.place("UDP internet:53") == ("any DNS server", true))
        #expect(AnswerScope.place("UDP internet:123") == ("any time server", true))
    }

    @Test func aNamedDestinationIsItselfAndNarrow() {
        #expect(AnswerScope.place("TCP testua.com:80") == ("testua.com on port 80", false))
        #expect(AnswerScope.place("TCP github.com:443") == ("github.com", false))           // the web's own port goes unsaid
        #expect(AnswerScope.place("TCP name lan:443") == ("lan", false))                    // a name that reads like a bucket
        #expect(AnswerScope.place("TCP loopback:registered") == ("other programs on this Mac on ports 1024 to 49151", false))
    }

    @Test func rangesAndLocalPlacesAreWide() {
        #expect(AnswerScope.place("TCP 52.12.*.*:8443") == ("any address starting 52.12 on port 8443", true))
        #expect(AnswerScope.place("TCP 2606:4700::*:8443") == ("any address starting 2606:4700: on port 8443", true))
        #expect(AnswerScope.place("TCP lan:5432") == ("any device on your network on port 5432", true))
        #expect(AnswerScope.place("TCP internet:ephemeral") == ("any internet address on a high port", true))
    }

    @Test func anEverydayAnswerCarriesNoLine() {
        let l = AnswerScope.lines(program: "curl", unknown: false, pattern: "TCP testua.com:80")
        #expect(l == AnswerScope.Lines(allow: nil, allowIsWide: false, allowOffered: true))
    }

    @Test func aWideAlwaysAllowIsAWarning() {
        let l = AnswerScope.lines(program: "Slack", unknown: false, pattern: "TCP internet:443")
        #expect(l.allow == "Slack may reach any website" && l.allowIsWide && l.allowOffered)
    }

    @Test func anUnknownProgramIsNeverOfferedAlwaysAllow() {
        let l = AnswerScope.lines(program: "Unknown program", unknown: true, pattern: "TCP internet:443")
        #expect(!l.allowOffered && l.allow == AnswerScope.unknownAllow && !l.allowIsWide)
    }
}

/// Always Allow on a connection no program could be named for would mark "? → any website" Safe: every unnamed
/// connection from then on. The firewall lets it through this once instead, whatever the window offered.
@MainActor @Suite struct UnknownProgramAllow {
    @Test func alwaysAllowOnAnUnknownProgramIsOnce() throws {
        _ = TestEnv.ready
        let fw = FirewallMonitor(defaults: scratchDefaults("hw-unk"), fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("unk-\(UUID()).json"))
        var marked: [(String, SignatureStatus)] = []
        var answers: [(String, Bool, TimeInterval)] = []
        fw.markPattern = { marked.append(($0, $1)) }
        fw.answer = { answers.append(($0, $1, $2)) }
        fw.mode = .ask
        fw.handleAsk(key: "u1", event: net("?", pid: 0, to: "17.248.213.69:443", host: "api.apple-cloudkit.fe2.apple-dns.net"))
        let prompt = try #require(fw.prompts.first)
        #expect(prompt.isUnknownProgram && prompt.who == "Unknown program")
        fw.resolve(prompt.id, allow: true)
        #expect(marked.isEmpty)                                                   // nothing decided for good
        #expect(answers.last?.0 == "u1" && answers.last?.1 == true && answers.last?.2 == 0)   // this connection, once
        #expect(fw.prompts.isEmpty)
    }

    @Test func aNamedProgramIsStillAllowedForGood() throws {
        _ = TestEnv.ready
        let fw = FirewallMonitor(defaults: scratchDefaults("hw-unk2"), fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("unk2-\(UUID()).json"))
        var marked: [(String, SignatureStatus)] = []
        fw.markPattern = { marked.append(($0, $1)) }
        fw.answer = { _, _, _ in }
        fw.mode = .ask
        fw.handleAsk(key: "n1", event: net("/usr/bin/curl", pid: 9, to: "54.243.117.197:80", host: "testua.com"))
        let prompt = try #require(fw.prompts.first)
        #expect(!prompt.isUnknownProgram)
        fw.resolve(prompt.id, allow: true)
        #expect(marked.count == 1 && marked.first?.1 == .safe)
    }
}
