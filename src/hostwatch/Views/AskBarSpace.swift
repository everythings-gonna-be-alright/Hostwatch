import SwiftUI

/// How the ask bar floats over a page without hiding anything for good: lists get room to scroll their last rows clear
/// of it, and what stands at the window's bottom (the timeline, a details panel) lifts it.
enum AskBarSpace {
    static let height: CGFloat = 40
    /// From the window's bottom edge: over the content, clear of a page's status line.
    static let gap: CGFloat = 36
    /// What a list keeps free under its last row.
    static let room = gap + height + DS.Space.m
}

private struct AskBarRoomKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Room a list keeps under its last row. 0 with no bar over it: other windows, the assistant off, its panel open.
    var askBarRoom: CGFloat {
        get { self[AskBarRoomKey.self] }
        set { self[AskBarRoomKey.self] = newValue }
    }
}

/// How much stands under the bar, added up: the timeline and a details panel can both be there.
struct AskBarLift: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value += nextValue() }
}

extension View {
    /// On a page's scroll view, list or table itself: its last rows scroll clear of the ask bar.
    func clearsAskBar() -> some View { modifier(ClearsAskBar()) }
    /// On what is docked at the window's bottom: the ask bar floats above it.
    func liftsAskBar() -> some View { modifier(LiftsAskBar()) }
}

private struct ClearsAskBar: ViewModifier {
    @Environment(\.askBarRoom) private var room
    // Not `contentMargins`: on macOS it moves a table's scroller and leaves its rows where they were.
    func body(content: Content) -> some View { content.safeAreaPadding(.bottom, room) }
}

private struct LiftsAskBar: ViewModifier {
    /// Every visited tab stays in the window: only the one you see may move the bar.
    @Environment(\.tabOnScreen) private var onScreen
    func body(content: Content) -> some View {
        content.background {
            GeometryReader { g in Color.clear.preference(key: AskBarLift.self, value: onScreen ? g.size.height : 0) }
        }
    }
}
