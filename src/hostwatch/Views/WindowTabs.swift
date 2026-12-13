import SwiftUI

/// Tabs shown at least once (kept alive, see the window body).
final class VisitedTabs: ObservableObject {
    @Published var tabs: Set<Int> = []
    /// The tab that follows its data: the one on screen, from the frame after the switch.
    @Published var live = -1
    /// Each tab's size when last on screen. Not published: a hidden tab reads it at the next redraw, nothing waits on it.
    var sizes: [Int: CGSize] = [:]
}

/// A tab that isn't shown skips the window's updates: every tab stays alive in the strip, and the window's body runs
/// again for any change, the current tab included, so each switch rebuilt every hidden tab too (the network map's
/// graph alone took about 150 ms of a switch). It catches up when it's shown again. What a tab observes itself
/// (its own stores) still updates it as before.
struct HiddenTabGate<Content: View>: View, @MainActor Equatable {
    let shown: Bool
    @ViewBuilder let content: () -> Content

    var body: some View { content() }

    static func == (a: Self, b: Self) -> Bool { !a.shown && !b.shown }
}
