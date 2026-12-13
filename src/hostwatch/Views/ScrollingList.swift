import SwiftUI

/// A scrolling list takes the room it is offered. Left to AppKit, SwiftUI sized it to its table, so a table wider than
/// the window widened the whole page and the window cut its left edge: Events' times lost their hour.
enum ScrollingList {
    static func size(_ proposal: ProposedViewSize) -> CGSize {
        CGSize(width: proposal.width ?? 400, height: proposal.height ?? 300)
    }
}
