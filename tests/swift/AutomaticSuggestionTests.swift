import Testing
@testable import Hostwatch

/// Automatic suggestions spend your Claude plan: one look about every ten minutes, never a steady beat.
@Suite struct AutomaticSuggestionTests {
    @Test func itWaitsTenMinutesPlusOneToThree() {
        #expect(PatternClassifier.automaticDelay(jitter: 60) == 660)
        #expect(PatternClassifier.automaticDelay(jitter: 180) == 780)
        #expect(PatternClassifier.automaticDelay(jitter: 0) == 660)
        #expect(PatternClassifier.automaticDelay(jitter: 999) == 780)
        let delays = (0..<200).map { _ in PatternClassifier.automaticDelay() }
        #expect(delays.allSatisfy { (660...780).contains($0) })
        #expect(Set(delays).count > 1)
    }
}
