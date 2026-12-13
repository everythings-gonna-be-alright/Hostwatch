import SwiftUI
import Testing
@testable import Hostwatch

/// A table wider than its window widened the whole page, and the window cut the page's left edge: Events' times lost
/// their hour. A scrolling list takes the room it is offered, however wide its table.
@Suite struct ScrollingListFits {
    @Test func aListTakesTheRoomItIsOffered() {
        #expect(ScrollingList.size(ProposedViewSize(width: 700, height: 500)) == CGSize(width: 700, height: 500))
        #expect(ScrollingList.size(.zero) == .zero)                       // as narrow as the page needs
        #expect(ScrollingList.size(.infinity).width == .infinity)         // and as wide as it gives
    }
}
