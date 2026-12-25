import Foundation
import Testing
@testable import Hostwatch

/// The AI's repeated allows stick (ADR 0051): the third clear Safe in a row makes it the AI's decision, below yours.
@MainActor @Suite struct AIAllowsStick {
    func store() -> SignatureStore {
        let s = SignatureStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("aistick-\(UUID().uuidString)"))
        let signed = CodeIdentity(signed: true, teamID: "ABCDE12345", organization: "Some Developer")
        s.aiRefusalCode = { _ in CodeOrigin(identity: signed) }
        return s
    }

    /// Docker's backend to GitHub over SSH: the AI let it through nine times yesterday.
    func connection(_ s: SignatureStore) -> String {
        let e = ActivityEvent(kind: .net, time: "12:00:00", pid: 70, ppid: 1, name: "com.docker.backend",
                              proc: "/Applications/Docker.app/Contents/MacOS/com.docker.backend",
                              target: "140.82.121.4:22", extra: "tcp", parent: "/sbin/launchd", host: "github.com")
        _ = s.observe(e)
        return s.resolve(e.signatureKey)
    }

    @Test func theThirdAllowInARowIsTheAIsDecision() {
        let s = store(), key = connection(s)
        #expect(!s.aiAllowed(key, note: "GitHub") && !s.aiAllowed(key, note: "GitHub"))
        #expect(s.status(forKey: key) == .unclassified)
        #expect(s.aiAllowed(key, note: "GitHub"))
        #expect(s.status(forKey: key) == .safe && s.entry(key)?.source == "on-device")
        #expect(s.entry(key)?.note?.hasPrefix("allowed 3 times in a row by AI") == true)
    }

    @Test func aDoubtStartsTheCountAgain() {
        let s = store(), key = connection(s)
        s.aiAllowed(key, note: "x"); s.aiAllowed(key, note: "x")
        s.aiDoubted(key)
        s.aiAllowed(key, note: "x"); s.aiAllowed(key, note: "x")
        #expect(s.status(forKey: key) == .unclassified)
    }

    @Test func yourDecisionStaysAboveIt() {
        let s = store(), key = connection(s)
        s.set(.dangerous, keys: [key])
        for _ in 0..<3 { s.aiAllowed(key, note: "x") }
        #expect(s.status(forKey: key) == .dangerous && s.entry(key)?.source == "you")
        s.set(.unclassified, keys: [key])
        for _ in 0..<3 { s.aiAllowed(key, note: "x") }
        s.set(.dangerous, keys: [key])                              // overturned
        #expect(s.status(forKey: key) == .dangerous)
    }

    @Test func neverWhatNoAIMayAllowAlone() {
        let s = store()
        let curl = ActivityEvent(kind: .net, time: "12:00:00", pid: 71, ppid: 1, name: "curl", proc: "/usr/bin/curl",
                                 target: "140.82.121.4:443", extra: "tcp", parent: "/bin/zsh", host: "github.com")
        _ = s.observe(curl)
        let key = s.resolve(curl.signatureKey)
        for _ in 0..<5 { s.aiAllowed(key, note: "x") }
        #expect(s.status(forKey: key) == .unclassified)            // curl fetches and runs anything: yours
    }

    @Test func savedPatternsWithoutTheCountStillRead() throws {
        let s = store(), key = connection(s)
        var e = try #require(s.entry(key))
        e.aiAllows = nil
        let data = try JSONEncoder().encode(e)
        #expect(!String(decoding: data, as: UTF8.self).contains("aiAllows"))
        #expect(try JSONDecoder().decode(SignatureEntry.self, from: data).aiAllows == nil)
    }
}
