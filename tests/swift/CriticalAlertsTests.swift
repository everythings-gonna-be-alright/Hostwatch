import Foundation
import Testing
@testable import Hostwatch

/// Critical notifications: only when protection really stopped, once per outage, gone when it is back.
@MainActor @Suite struct CriticalAlertsRules {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    @Test func theCollectorGetsHalfAMinuteAtLaunchThenNone() {
        var clock = OutageClock(launch: t0)
        #expect(clock.update(down: true, now: t0 + 25) == .none)            // a service still coming up
        #expect(clock.update(down: true, now: t0 + 31) == .alert)
        #expect(clock.update(down: true, now: t0 + 200) == .none)           // once per outage
        #expect(clock.update(down: false, now: t0 + 210) == .recovered)
        #expect(clock.update(down: true, now: t0 + 220) == .alert)          // stopped while connected: at once
        #expect(clock.update(down: false, now: t0 + 222) == .recovered)     // launchd started it again
    }

    /// Every rebuild and update restarted the collector as the new version, and that second was "Hostwatch isn't
    /// watching". Announced, it is quiet unless it lasts. Nothing else gets the grace.
    @Test func anAnnouncedRestartIsQuietUnlessItLasts() {
        var clock = OutageClock(launch: t0)
        #expect(clock.update(down: false, now: t0 + 1) == .none)
        clock.expectRestart(now: t0 + 100)
        #expect(clock.update(down: false, now: t0 + 100.5) == .none)        // the tick before the drop keeps it
        #expect(clock.update(down: true, now: t0 + 101) == .none)
        #expect(clock.update(down: false, now: t0 + 102) == .none)          // the new version, a second later
        #expect(clock.update(down: true, now: t0 + 105) == .alert)          // a stop after that is news at once

        var slow = OutageClock(launch: t0)
        _ = slow.update(down: false, now: t0 + 1)
        slow.expectRestart(now: t0 + 100)
        #expect(slow.update(down: true, now: t0 + 101) == .none)
        #expect(slow.update(down: true, now: t0 + 115) == .none)
        #expect(slow.update(down: true, now: t0 + 121) == .alert)           // didn't come back: an outage
        #expect(slow.downSince == t0 + 101)                                  // from when it went away
    }

    @Test func onlyTheCollectorsOwnLineAnnouncesARestart() {
        let line = AgentEvent(PlannedRestart.fields).jsonLine()
        #expect(line.prefix(24).range(of: PlannedRestart.marker) != nil)
        let event = AgentEvent([("kind", .str("exec")), ("args", .str(#"{"kind":"restarting"}"#))]).jsonLine()
        #expect(event.prefix(24).range(of: PlannedRestart.marker) == nil)
    }

    @Test func noCollectorWantedMeansNoAlert() {
        var clock = OutageClock(launch: t0)
        #expect(clock.update(down: false, now: t0 + 100) == .none)          // stopped by you: not "down"
    }

    @Test func theAlertsGoThroughDeliveryAndRespectTheSwitch() {
        let alerts = CriticalAlerts(defaults: scratchDefaults("hw-crit-alerts"))
        var posted: [CriticalProblem] = [], removed: [CriticalProblem] = []
        alerts.post = { p, _, body in posted.append(p); #expect(!body.contains(";")) }
        alerts.remove = { removed.append($0) }
        alerts.filterStopped(why: "")
        alerts.filterRunning()
        #expect(posted == [.filterStopped] && removed.isEmpty)              // a recovery keeps the notice
        #expect(alerts.active.isEmpty)
        alerts.filterStopped(why: "")
        alerts.filterRunning()
        #expect(alerts.active.isEmpty)
        alerts.choices.on.remove(.protection)                                               // off: nothing posts
        alerts.filterStopped(why: "")
        #expect(posted == [.filterStopped, .filterStopped])
        #expect(alerts.active == [.filterStopped])                           // the menu bar's dot still shows it
        alerts.check(down: false, now: Date())
        #expect(alerts.active == [.filterStopped])                           // the collector being fine doesn't clear it
        alerts.filterRunning()
        #expect(alerts.active.isEmpty)
    }

    @Test func theFilterCountsOnlyWhenItStopsByItself() {
        let fw = FirewallMonitor(defaults: scratchDefaults("hw-crit"),
                                 fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("crit-\(UUID()).json"))
        var stopped: [String] = []
        fw.onFilterStopped = { stopped.append($0) }
        fw.mode = .ask
        fw.relayStatus("on", "")
        fw.relayStatus("off", "")                                            // gone while asking
        fw.relayStatus("on", "")
        fw.mode = .watch                                                     // you chose Watch: the relay goes off
        fw.relayStatus("off", "")
        #expect(stopped == [""])
        fw.mode = .strict
        fw.relayStatus("failed", "pf refused the rules")
        #expect(stopped == ["", "pf refused the rules"])
    }
}
