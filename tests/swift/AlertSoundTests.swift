import Foundation
import Testing
@testable import Hostwatch

/// A burst of questions or stories chimes once, not once per event.
@Suite struct AlertSoundBursts {
    @Test func theFirstPlaysAndRepeatsWaitForTheGap() {
        let t = Date(timeIntervalSinceReferenceDate: 1_000)
        #expect(AlertSound.shouldPlay(last: nil, now: t))
        #expect(!AlertSound.shouldPlay(last: t, now: t.addingTimeInterval(0.2)))
        #expect(!AlertSound.shouldPlay(last: t, now: t.addingTimeInterval(AlertSound.gap - 0.1)))
        #expect(AlertSound.shouldPlay(last: t, now: t.addingTimeInterval(AlertSound.gap)))
    }
}
