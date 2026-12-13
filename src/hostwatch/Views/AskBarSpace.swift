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

/// How much stands under the bar, added up: the timeline and a details panel can both be there. Each reports its
/// height here. Not a preference: read at the window's root, it was combined again across every list of every page
/// kept alive on each update (about 100 ms of each chat open and close in the demo).
@MainActor final class AskBarLifts: ObservableObject {
    private var heights: [ObjectIdentifier: CGFloat] = [:]
    var total: CGFloat { heights.values.reduce(0, +) }
    /// The dock moves the bar: set once it is on screen.
    var changed: (CGFloat) -> Void = { _ in }

    func set(_ who: AnyObject, _ height: CGFloat) {
        let id = ObjectIdentifier(who)
        guard heights[id, default: 0] != height else { return }
        heights[id] = height > 0 ? height : nil
        changed(total)
    }
}

private struct AskBarLiftsKey: EnvironmentKey {
    static let defaultValue: AskBarLifts? = nil
}

extension EnvironmentValues {
    /// Where docked views report their height: the main window's dock. Nil elsewhere, where no bar floats.
    var askBarLifts: AskBarLifts? {
        get { self[AskBarLiftsKey.self] }
        set { self[AskBarLiftsKey.self] = newValue }
    }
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
    @Environment(\.askBarLifts) private var lifts
    @StateObject private var me = LiftHeight()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                me.height = h
                lifts?.set(me, onScreen ? h : 0)
            }
            .onChange(of: onScreen) { _, on in lifts?.set(me, on ? me.height : 0) }
            .onDisappear { lifts?.set(me, 0) }
    }
}

/// One docked view's height: its identity on the board, and what it reports when its tab comes back.
private final class LiftHeight: ObservableObject {
    var height: CGFloat = 0
}
