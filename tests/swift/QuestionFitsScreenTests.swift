import AppKit
import SwiftUI
import Testing
@testable import Hostwatch

/// After Ask Claude the advice grew the card past the screen: its header and its answers were out of reach. The
/// card stops at the screen's height with its middle scrolling, and the window stays whole on the screen.
@Suite struct QuestionFitsScreen {
    let screen = NSRect(x: 0, y: 0, width: 1512, height: 944)

    @Test func aWindowThatFitsStaysCentred() {
        let f = QuestionPanel.frame(NSSize(width: 548, height: 600), centre: NSPoint(x: screen.midX, y: screen.midY), in: screen)
        #expect(f == NSRect(x: 482, y: 172, width: 548, height: 600))
    }

    @Test func aGrownWindowMovesBackOnScreen() {
        // Centred where it opened, low on the screen: it grew past the bottom edge.
        let f = QuestionPanel.frame(NSSize(width: 548, height: 700), centre: NSPoint(x: 756, y: 200), in: screen)
        #expect(f.minY == screen.minY && f.maxY <= screen.maxY)
        let right = QuestionPanel.frame(NSSize(width: 888, height: 300), centre: NSPoint(x: 1400, y: 472), in: screen)
        #expect(right.maxX == screen.maxX)
    }

    @Test func tallerThanTheScreenKeepsItsTopInView() {
        let f = QuestionPanel.frame(NSSize(width: 548, height: 1200), centre: NSPoint(x: screen.midX, y: screen.midY), in: screen)
        #expect(f.maxY == screen.maxY)
    }

    @MainActor func cardHeight(_ lines: Int, max: CGFloat) -> CGFloat {
        let card = VStack(alignment: .leading, spacing: 12) {
            Text("curl wants to connect to testua.com").font(.title3)
            QuestionMiddle { Text(Array(repeating: "Claude says a line of advice.", count: lines).joined(separator: "\n")) }
            QuestionAnswers(alwaysBlock: {}, blockOnce: {}, allowOnce: {}, alwaysAllow: {}, help: ("", "", "", ""))
        }
        .frame(width: QuestionCard.width)
        .frame(maxHeight: max)
        return NSHostingView(rootView: card).fittingSize.height
    }

    @MainActor @Test func aLongMiddleScrollsInsideTheLimit() {
        _ = TestEnv.ready
        let short = cardHeight(3, max: 500), long = cardHeight(200, max: 500)
        #expect(short < 500)                                   // a card that fits keeps its own height
        #expect(long <= 500 && long > 400, "\(long)")          // a long one stops at the limit, the middle scrolls
    }
}
