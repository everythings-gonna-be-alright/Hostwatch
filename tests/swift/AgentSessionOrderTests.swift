import Foundation
import Testing
@testable import Hostwatch

/// The Agents sidebar's order: newest started first by default, the others on request, ties always the same way.
@Suite struct AgentSessionOrderTests {
    @Test func sessionsSortByWhenTheyStarted() throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        func session(_ id: Int, _ topic: String, at minutes: Double, live: Bool) -> AgentSession {
            let at = t0.addingTimeInterval(minutes * 60)
            var s = AgentSession(id: id, agent: .claude, started: at, lastSeen: at, pids: [id])
            s.title = topic
            if !live { s.ended = t0.addingTimeInterval(3600) }
            return s
        }
        let list = [session(1, "Beta", at: 0, live: true), session(2, "alpha", at: 30, live: false),
                    session(3, "Gamma", at: 10, live: true)]
        #expect(AgentSessionOrder.newest.sorted(list).map(\.id) == [2, 3, 1])
        #expect(AgentSessionOrder.oldest.sorted(list).map(\.id) == [1, 3, 2])
        // Who works, then who waits, then who ended: all running ones used to tie, so it looked like Newest First.
        #expect(AgentSessionOrder.live.sorted(list) { $0.id == 1 }.map(\.id) == [1, 3, 2])
        #expect(AgentSessionOrder.live.sorted(list) { _ in false }.map(\.id) == [3, 1, 2])
        #expect(AgentSessionOrder.name.sorted(list).map(\.id) == [2, 1, 3])
    }
}
