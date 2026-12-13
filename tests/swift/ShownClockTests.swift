import Foundation
import Testing
@testable import Hostwatch

/// Clock-driven words tick on whole periods, together, and not at all off screen.
@Suite struct ShownClockTicks {
    @Test func ticksNowThenOnWholePeriods() {
        let start = Date(timeIntervalSinceReferenceDate: 1003.4)
        let times = Array(ShownSchedule(period: 5, running: true).entries(from: start, mode: .normal).prefix(3))
        #expect(times.map(\.timeIntervalSinceReferenceDate) == [1003.4, 1005, 1010])
    }

    @Test func viewsThatAppearedApartTickTogether() {
        let a = ShownSchedule(period: 5, running: true).entries(from: Date(timeIntervalSinceReferenceDate: 1001), mode: .normal)
        let b = ShownSchedule(period: 5, running: true).entries(from: Date(timeIntervalSinceReferenceDate: 1003.9), mode: .normal)
        #expect(Array(a.prefix(3)).dropFirst() == Array(b.prefix(3)).dropFirst())
    }

    @Test func offScreenItDrawsOnceAndStops() {
        let start = Date(timeIntervalSinceReferenceDate: 7)
        #expect(Array(ShownSchedule(period: 1, running: false).entries(from: start, mode: .normal)) == [start])
    }
}
