import AppKit
import Testing
@testable import Hostwatch

/// The comet round an AI check: a tail in fine steps (no colour bands), each shorter, wider and stronger towards the
/// head, and dashes measured on the true outline so it runs at one speed all the way round.
@MainActor @Suite struct AIWorkingComet {
    @Test func theTailTapersTowardsTheHead() {
        let tail = AIWorkingGlow.tail(head: .white)
        #expect(tail.count > 20)                                              // fine enough that no band shows
        for (a, b) in zip(tail, tail.dropFirst()) {
            #expect(b.length < a.length && b.width >= a.width && b.alpha >= a.alpha)
        }
        #expect(tail.last?.color == .white && tail.last?.alpha == 1)          // the white-hot point on top
    }

    @Test func theOutlineIsMeasuredRoundTheCorners() {
        let r = CGRect(x: 0, y: 0, width: 360, height: 120)
        #expect(abs(AIWorkingGlow.CometView.perimeter(r, radius: 0) - 960) < 0.001)
        #expect(abs(AIWorkingGlow.CometView.perimeter(r, radius: 60) - (2 * 240 + 2 * .pi * 60)) < 0.001)   // a capsule
        let path = AIWorkingGlow.CometView.clockwise(r, radius: 24)
        #expect(path.boundingBox.insetBy(dx: -0.5, dy: -0.5).contains(r.insetBy(dx: 0.5, dy: 0.5)))
    }
}
