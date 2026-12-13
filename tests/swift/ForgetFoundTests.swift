import Foundation
import Testing
@testable import Hostwatch

/// "Clear everything in Found" from the chat: the model only puts a card up, and the entries leave Found after Touch ID.
@MainActor @Suite struct ForgetFoundChat {
    private final class Brain: AssistantBrain {
        var identity = "test", limits = AssistantLimits.claude, problem: String?, script: [String], got: [String] = []
        init(_ script: [String]) { self.script = script }
        func reply(_ turns: [AssistantTurn], instructions: String, partial: @escaping @MainActor (String) -> Void) async throws -> String {
            got.append(turns.last?.text ?? ""); return script.isEmpty ? "ok" : script.removeFirst()
        }
        func stop() {}
    }
    private final class Box { var asked: [String] = [], findings: [String] = [], connections: [String] = [] }
    private static let now = Date()
    private static let entries = [
        Assistant.Forget.Entry(id: "f1", connection: false, program: "/usr/bin/curl", name: "curl", blocks: true, lastSeen: now),
        Assistant.Forget.Entry(id: "f2", connection: false, program: "/opt/homebrew/bin/node", name: "node", blocks: false, lastSeen: now.addingTimeInterval(-200_000)),
        Assistant.Forget.Entry(id: "n1", connection: true, program: "/opt/homebrew/bin/node", name: "node", blocks: false, lastSeen: now),
    ]
    private static func call(_ args: String) -> String { "```hostwatch\n{\"tool\": \"forget_found\", \"arguments\": {\(args)}}\n```" }

    private func make(yes: Bool, args: String = "") -> (Assistant, Brain, Box) {
        let settings = AssistantSettings(defaults: scratchDefaults("hw-forget-\(UUID().uuidString)"))
        settings.engine = .claude
        let a = Assistant(settings: settings), b = Brain([Self.call(args), "It is on the card."]), box = Box()
        a.makeBrain = { _ in b }
        a.forgetting = .init(entries: { Self.entries }, isItYou: { box.asked.append($0); return yes },
                             forget: { box.findings += $0; box.connections += $1 })
        return (a, b, box)
    }
    private func ask(_ a: Assistant, _ q: String) async { a.send(q); while a.working { await Task.yield() } }
    private func until(_ done: () -> Bool) async { for _ in 0..<400 where !done() { try? await Task.sleep(for: .milliseconds(5)) } }

    @Test func theModelOnlyAsksAndYouForget() async throws {
        let (a, b, box) = make(yes: true)
        await ask(a, "Clear all found results")
        let m = try #require(a.messages.last), card = try #require(m.forget)
        #expect(card.entries.count == 3 && card.phase == .waiting && card.groups.first == .init(name: "node", count: 2))
        #expect(box.asked.isEmpty && box.findings.isEmpty && b.got.last?.contains("Nothing has left the list yet") == true)
        a.forget(m.id)
        await until { a.messages.last?.forget?.phase == .done }
        #expect(box.asked == ["forget 3 Found entries"] && box.findings == ["f1", "f2"] && box.connections == ["n1"])
    }

    @Test func withoutYouNothingIsForgotten() async throws {
        let (a, _, box) = make(yes: false)
        await ask(a, "Empty the Found list")
        let m = try #require(a.messages.last)
        a.forget(m.id)
        await until { a.messages.last?.forget?.note != nil }
        #expect(box.findings.isEmpty && box.connections.isEmpty && a.messages.last?.forget?.phase == .waiting)
    }

    @Test func aRequestNamesWhichEntries() {
        let all = Self.entries
        #expect(Assistant.forgetChoice(all, which: "questions", program: nil, now: Self.now).map(\.id) == ["f2", "n1"])
        #expect(Assistant.forgetChoice(all, which: "stops", program: nil, now: Self.now).map(\.id) == ["f1"])
        #expect(Assistant.forgetChoice(all, which: "older", program: nil, now: Self.now).map(\.id) == ["f2"])
        #expect(Assistant.forgetChoice(all, which: "all", program: "NODE", now: Self.now).map(\.id) == ["f2", "n1"])
    }
}
