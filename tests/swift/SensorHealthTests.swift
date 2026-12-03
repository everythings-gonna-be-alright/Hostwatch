import Foundation
import Testing
@testable import Hostwatch

/// The collector's event source when it can't start (Full Disk Access missing): it waits before trying again, says
/// so once per change, and the app reads it as a blind state, not as events.
@Suite struct SensorBackoffRules {
    @Test func aQuickEndWithNothingDeliveredIsAFailure() {
        #expect(SensorBackoff.outcome(ranFor: 0.2, lines: 0, interrupted: false, notPermitted: true) == .failedFast(.fullDiskAccess))
        #expect(SensorBackoff.outcome(ranFor: 0.2, lines: 0, interrupted: false, notPermitted: false) == .failedFast(.sourceEnded))
        #expect(SensorBackoff.outcome(ranFor: 0.2, lines: 3, interrupted: false, notPermitted: true) == .ran)
        #expect(SensorBackoff.outcome(ranFor: 30, lines: 0, interrupted: false, notPermitted: true) == .ran)   // quiet, but up
        #expect(SensorBackoff.outcome(ranFor: 0.2, lines: 0, interrupted: true, notPermitted: true) == .interrupted)
    }

    @Test func itWaitsTenSecondsThenAMinuteAndSaysItOnce() {
        var b = SensorBackoff()
        #expect(b.record(.failedFast(.fullDiskAccess)) == .init(delay: 10, report: .off(.fullDiskAccess)))
        #expect(b.record(.failedFast(.fullDiskAccess)) == .init(delay: 60, report: nil))
        #expect(b.record(.failedFast(.fullDiskAccess)) == .init(delay: 60, report: nil))
        #expect(b.isOff)
        #expect(b.record(.interrupted) == .init(delay: 0, report: nil))          // idle without a client: no news
        #expect(b.record(.ran) == .init(delay: 0, report: .on))                   // granted: back at once, and said
        #expect(b.record(.ran) == .init(delay: 0, report: nil))
        #expect(b.record(.failedFast(.fullDiskAccess)) == .init(delay: 10, report: .off(.fullDiskAccess)))   // a new outage
    }

    @Test func anotherReasonIsNews() {
        var b = SensorBackoff()
        _ = b.record(.failedFast(.sourceEnded))
        #expect(b.record(.failedFast(.fullDiskAccess)) == .init(delay: 60, report: .off(.fullDiskAccess)))
    }

    @Test func theFirstGoodRunIsNewsToo() {
        var b = SensorBackoff()
        #expect(b.record(.ran).report == .on)                                     // a client connecting later hears it
    }
}

@Suite struct SensorStatusLine {
    @Test func theLineStartsWithItsMarkerAndReadsBack() throws {
        for status in [SensorStatus.on, .off(.fullDiskAccess), .off(.sourceEnded)] {
            let line = AgentEvent(status.fields).jsonLine()
            #expect(line.starts(with: SensorStatus.marker))
            let obj = try #require(try JSONSerialization.jsonObject(with: line) as? [String: Any])
            #expect(SensorStatus.parse(obj) == status)
        }
    }

    @Test func anUnknownReasonStillReadsAsOff() {
        #expect(SensorStatus.parse(["kind": "sensor", "files_and_launches": "off", "why": "later"]) == .off(.sourceEnded))
        #expect(SensorStatus.parse(["kind": "sensor", "files_and_launches": "maybe"]) == nil)
        #expect(SensorStatus.parse(["kind": "exec", "files_and_launches": "off"]) == nil)
    }

    @MainActor @Test func theModelReadsItAsStateNotAnEvent() throws {
        _ = TestEnv.ready
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-sensor-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let model = HUDModel(signatures: SignatureStore(directory: dir), stories: StoryEngine(persistent: false),
                             domains: DomainRegistry(replayLearningUntil: Date()))
        var got: [SensorStatus] = []
        model.onSensor = { got.append($0) }
        model.paused = true                                                       // read even while paused
        model.receive(Data((#"{"kind":"sensor","files_and_launches":"off","why":"full_disk_access","ts":"x"}"# + "\n"
                            + #"{"kind":"sensor","files_and_launches":"on","ts":"x"}"# + "\n").utf8))
        #expect(got == [.off(.fullDiskAccess), .on])
        #expect(model.history.isEmpty)
    }
}

@MainActor @Suite struct SensorBlindAlert {
    @Test func notifiedOncePerOutageAndClearedWhenBack() {
        let alerts = CriticalAlerts(defaults: scratchDefaults("hw-sensor-alerts"))
        var posted: [CriticalProblem] = []
        alerts.post = { p, _, body in posted.append(p); #expect(!body.contains(";")) }
        alerts.remove = { _ in }
        alerts.sensor(.off(.fullDiskAccess))
        #expect(posted == [.sensorBlind] && alerts.active == [.sensorBlind] && alerts.sensorWhy == .fullDiskAccess)
        alerts.sensorUnknown()                                                    // the app reconnects
        #expect(alerts.active.isEmpty)
        alerts.sensor(.off(.fullDiskAccess))                                      // the collector repeats its state
        #expect(posted == [.sensorBlind] && alerts.active == [.sensorBlind])      // the dot, not a second notice
        alerts.sensor(.on)
        #expect(alerts.active.isEmpty && alerts.sensorWhy == nil)
        alerts.sensor(.off(.fullDiskAccess))                                      // a new outage is news again
        #expect(posted == [.sensorBlind, .sensorBlind])
    }
}
