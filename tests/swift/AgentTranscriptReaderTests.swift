import Foundation
import Testing
@testable import Hostwatch

/// A long session opens at once: its end first, then the rest, and nothing is read twice.
@MainActor @Suite struct TranscriptOpensFast {
    func line(_ i: Int, pad: Int = 0) -> String {
        #"{"type":"user","uuid":"p\#(i)","timestamp":"2026-12-10T01:00:00.000Z","pad":"\#(String(repeating: "x", count: pad))","message":{"role":"user","content":"Step \#(i)"}}"# + "\n"
    }
    func file(_ lines: ClosedRange<Int>, pad: Int) throws -> URL {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("transcript-\(UUID().uuidString).jsonl")
        try lines.map { line($0, pad: pad) }.joined().write(to: f, atomically: true, encoding: .utf8)
        return f
    }
    func wait(_ r: TranscriptReader, _ done: () -> Bool) async throws {
        let until = Date().addingTimeInterval(20)
        while !done(), Date() < until { try await Task.sleep(for: .milliseconds(1)) }
        #expect(done())
    }

    @Test func goingBackToASessionShowsItAtOnceAndReadsOnlyWhatWasAdded() async throws {
        let a = try file(1...40, pad: 100_000), b = try file(1...3, pad: 10)         // a: 4 MB, glimpsed first
        defer { for f in [a, b] { try? FileManager.default.removeItem(at: f) } }
        let r = TranscriptReader()
        r.follow(a.path, live: false)
        try await wait(r) { r.entries.count == 40 }
        #expect(!r.skipped && r.entries.map(\.text) == (1...40).map { "Step \($0)" })
        r.follow(b.path, live: false)
        #expect(r.entries.isEmpty)
        try await wait(r) { r.entries.count == 3 }
        let h = try FileHandle(forWritingTo: a)
        try h.seekToEnd(); try h.write(contentsOf: Data(line(41).utf8)); try h.close()
        r.follow(a.path, live: false)
        #expect(r.entries.count == 40)                                              // there before any reading
        try await wait(r) { r.entries.count == 41 }
        #expect(r.entries.last?.text == "Step 41")
    }

    /// Switching faster than a file is read: the last one wins, whole.
    @Test func switchingQuicklyNeverMixesTwoSessions() async throws {
        let a = try file(1...40, pad: 100_000), b = try file(101...140, pad: 100_000)
        defer { for f in [a, b] { try? FileManager.default.removeItem(at: f) } }
        let r = TranscriptReader()
        for _ in 0..<5 { r.follow(a.path, live: false); r.follow(b.path, live: false) }
        r.follow(a.path, live: false)
        try await wait(r) { r.entries.count == 40 }
        try await Task.sleep(for: .milliseconds(200))
        #expect(r.entries.map(\.text) == (1...40).map { "Step \($0)" })
    }

    /// A result's start is masked as the whole would be, wherever the cut falls.
    @Test func aLongResultNeverShowsASecret() {
        let filler = String(repeating: "word ", count: 2_000), token = "ghp_" + String(repeating: "a1B2", count: 9)
        #expect(!AgentTranscript.preview("x " + token + " " + filler).contains("a1B2"))
        #expect(!AgentTranscript.preview(String(filler.prefix(595)) + token + " " + filler).contains("a1B2"))
        let key = "-----BEGIN PRIVATE KEY-----\n" + String(repeating: "QUJDREVG\n", count: 1_000) + "-----END PRIVATE KEY-----"
        #expect(!AgentTranscript.preview("head\n" + key).contains("QUJD"))
        #expect(AgentTranscript.preview("head\n" + key).hasPrefix("head"))
        #expect(AgentTranscript.preview(filler).count == AgentTranscript.resultLimit)
    }
}
