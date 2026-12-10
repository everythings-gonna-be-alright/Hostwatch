import AppKit
import SwiftUI
import Testing
@testable import Hostwatch

/// The ask bar floats over the pages: nothing may stay hidden under it, and nothing docked may be covered.
@MainActor @Suite struct AskBarTests {
    private struct Row: Identifiable { let id: Int }
    private let rows = (0..<100).map(Row.init)

    /// Lays the view out in a window that never shows, and returns its scroll views.
    private func scrollViews(_ view: some View) -> [NSScrollView] {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.frame(width: 600, height: 400))
        for _ in 0..<3 { window.layoutIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        func all(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
        return all(window.contentView!)
    }

    private func table() -> some View { Table(rows) { TableColumn("A") { Text("\($0.id)") } } }

    @Test func theLastRowsScrollClearOfTheBar() {
        let table = scrollViews(table().clearsAskBar().environment(\.askBarRoom, AskBarSpace.room))
        #expect(table.map(\.contentInsets.bottom) == [AskBarSpace.room])
        let list = scrollViews(List(rows) { Text("\($0.id)") }.clearsAskBar().environment(\.askBarRoom, AskBarSpace.room))
        #expect(list.map(\.contentInsets.bottom) == [AskBarSpace.room])
        #expect(AskBarSpace.room > AskBarSpace.gap + AskBarSpace.height)
    }

    @Test func withoutTheBarNoRoomIsKept() {
        #expect(scrollViews(table().clearsAskBar()).map(\.contentInsets.bottom) == [0])
    }

    private final class Seen { var lift: CGFloat = -1 }

    /// The timeline and a details panel add up. One in a tab that isn't shown counts for nothing.
    @Test func whatIsDockedLiftsTheBar() {
        let seen = Seen()
        _ = scrollViews(VStack {
            Color.clear.frame(height: 50).liftsAskBar()
            Color.clear.frame(height: 30).liftsAskBar()
            Color.clear.frame(height: 70).liftsAskBar().environment(\.tabOnScreen, false)
        }.onPreferenceChange(AskBarLift.self) { lift in MainActor.assumeIsolated { seen.lift = lift } })
        #expect(seen.lift == 80)
    }

    /// The toolbar's Ask button is as large as HUD and Settings beside it.
    @Test func theToolbarButtonIsTheToolbarsSize() {
        let button = AIGlowButton(title: "Ask", iconOnly: true, side: DS.toolbarButton) {}
        #expect(NSHostingView(rootView: button).fittingSize == CGSize(width: 36, height: 36))
    }
}
