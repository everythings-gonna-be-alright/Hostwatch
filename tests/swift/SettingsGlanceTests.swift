import Foundation
import Testing
@testable import Hostwatch

/// Settings at a glance: the value beside a page, and an attention dot only where something waits for you.
@Suite struct SettingsGlanceTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func allWellMeansNoDots() {
        let f = SettingsGlance.Facts(threatsUpdated: now.addingTimeInterval(-7_200))
        #expect(SettingsPage.allCases.allSatisfy { SettingsGlance.needsYou($0, f, now: now) == nil })
    }

    @Test func eachPageShowsItsValue() {
        let f = SettingsGlance.Facts(hudOn: false, historyLimit: 2_000_000_000, threatsUpdated: now.addingTimeInterval(-7_200),
                                     engine: .claude, strongName: "Codex", assistantOn: true, agentsWatched: false)
        #expect(SettingsGlance.value(.hud, f, now: now) == "Off")
        #expect(SettingsGlance.value(.history, f, now: now) == "2 GB")
        #expect(SettingsGlance.value(.threats, f, now: now) == "2 h ago")
        #expect(SettingsGlance.value(.models, f, now: now) == "Codex")
        #expect(SettingsGlance.value(.agents, f, now: now) == "Off")
        #expect(SettingsGlance.value(.notifications, f, now: now) == nil)
        #expect(SettingsGlance.value(.models, .init(engine: .hybrid), now: now) == "Both")
    }

    @Test func whatNeedsYouIsNamed() {
        #expect(SettingsGlance.needsYou(.general, .init(fullDiskAccess: false), now: now)?.contains("Full Disk Access") == true)
        #expect(SettingsGlance.needsYou(.general, .init(collectorRunning: false), now: now) == "The collector isn't running")
        #expect(SettingsGlance.needsYou(.general, .init(collectorWaiting: true), now: now)?.contains("Login Items") == true)
        #expect(SettingsGlance.needsYou(.history, .init(historyError: "disk full"), now: now)?.contains("disk full") == true)
        #expect(SettingsGlance.needsYou(.history, .init(historyOn: false, historyError: "disk full"), now: now) == nil)
        let stale = SettingsGlance.Facts(threatsUpdated: now.addingTimeInterval(-4 * 86_400))
        #expect(SettingsGlance.needsYou(.threats, stale, now: now) == "Threat lists haven't updated for 4 days")
        #expect(SettingsGlance.needsYou(.threats, .init(threatsOn: false, threatsUpdated: stale.threatsUpdated), now: now) == nil)
    }
}
