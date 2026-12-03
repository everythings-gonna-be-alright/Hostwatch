import Foundation
import Testing
@testable import Hostwatch

/// Display-only announcements wait while no window shows them, and slow down while Hostwatch isn't in front.
@MainActor @Suite struct UIPresenceTests {
    final class Owner {}

    @Test func heldWhileNoWindowShowsThenOnceWhenOneDoes() {
        let p = UIPresence()
        let a = Owner(), b = Owner()
        var said: [String] = []
        p.set(visible: false, active: false)
        p.whenSeen(a) { said.append("a1") }
        p.whenSeen(a) { said.append("a2") }            // the latest per owner
        p.whenSeen(b) { said.append("b") }
        #expect(said.isEmpty)
        p.set(visible: true, active: true)
        #expect(said.sorted() == ["a2", "b"])
        p.whenSeen(a) { said.append("now") }
        #expect(said.last == "now")
    }

    @Test func inAnotherAppTheyWaitForThePace() async throws {
        let p = UIPresence()
        let a = Owner()
        var said = 0
        p.set(visible: true, active: false)
        p.whenSeen(a) { said += 1 }
        #expect(said == 0)
        p.set(visible: true, active: true)              // back in front: at once
        #expect(said == 1)
    }

    @Test func shownAndInFrontByDefault() {
        let p = UIPresence()
        var said = false
        p.whenSeen(Owner()) { said = true }
        #expect(said)
    }
}
