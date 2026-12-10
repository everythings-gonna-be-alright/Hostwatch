import Foundation
import Testing
@testable import Hostwatch

/// A new story is one notification, unless what happened already has its own.
@MainActor @Suite struct StoryAlertTests {
    private func alerts(_ posted: @escaping (String, String, String) -> Void) -> CriticalAlerts {
        let a = CriticalAlerts(defaults: scratchDefaults("hw-story-alerts"))
        a.postSilent = posted
        a.postAny = { _, _, _ in Issue.record("a story must not post with the default sound") }
        return a
    }

    @Test func aNewStoryNotifiesOnceAndOpensByItsID() throws {
        var posted: [(id: String, title: String, body: String)] = []
        let alerts = alerts { posted.append(($0, $1, $2)) }
        let engine = StoryEngine(persistent: false)
        engine.onFired = { alerts.storyAlert($0) }
        engine.raise(.packageSign, origin: "left-pad", note: "published today", target: "npm install left-pad")
        let story = try #require(engine.stories.first)
        #expect(posted.count == 1)
        #expect(posted.first?.id == CriticalAlerts.storyPrefix + story.id.uuidString)
        #expect(posted.first?.title == "Suspicious story")
        #expect(posted.first?.body == "left-pad\n\(StoryStage.packageSign.title)")
        #expect(alerts.active.isEmpty)                                   // no red dot: protection is fine
    }

    @Test func theSwitchTurnsItOffAndOthersKeepTheirs() {
        var posted = 0
        let alerts = alerts { _, _, _ in posted += 1 }
        let engine = StoryEngine(persistent: false)
        engine.onFired = { alerts.storyAlert($0) }
        // Each of these posts its own notification elsewhere.
        for stage in StoryAlert.ownNotification { engine.raise(stage, origin: "left-pad", note: "n", target: "t") }
        #expect(posted == 0)
        alerts.choices.on.remove(.stories)
        engine.raise(.packageSign, origin: "a", note: "n", target: "t")
        #expect(posted == 0)
        alerts.choices.on.remove(.protection)                            // the other switch isn't this one
        alerts.choices.on.insert(.stories)
        engine.raise(.packageSign, origin: "b", note: "n", target: "t")
        #expect(posted == 1)
    }
}
