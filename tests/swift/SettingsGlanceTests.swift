import Foundation
import SwiftUI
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

/// The facts on top of General stand in one row: one with a button must not be the only tall one.
@MainActor @Suite struct StatusFactCardTests {
    private func card(_ detail: String, lines: Int) -> StatusFactView {
        StatusFactView(fact: StatusFact(symbol: "lock", title: "Collector", value: "Running", detail: detail), detailLines: lines)
    }

    @Test func aCardFillsItsRow() {
        #expect(NSHostingController(rootView: card("On", lines: 1)).sizeThatFits(in: CGSize(width: 150, height: 140)).height == 140)
    }

    /// In a row as tall as its tallest card, as on General.
    @Test func aLongDetailTakesASecondLine() {
        func height(_ lines: Int) -> CGFloat {
            let row = HStack(alignment: .top) { card("Up to date · checked 23 hours ago", lines: lines); card("On", lines: lines) }
                .fixedSize(horizontal: false, vertical: true)
            return NSHostingController(rootView: row).sizeThatFits(in: CGSize(width: 308, height: 400)).height
        }
        #expect(height(2) > height(1) + 8 && height(2) < 110)
    }
}
