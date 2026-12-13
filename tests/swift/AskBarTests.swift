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

    /// The timeline and a details panel add up. One in a tab that isn't shown counts for nothing.
    @Test func whatIsDockedLiftsTheBar() {
        let board = AskBarLifts()
        var seen: CGFloat = -1
        board.changed = { seen = $0 }
        _ = scrollViews(VStack {
            Color.clear.frame(height: 50).liftsAskBar()
            Color.clear.frame(height: 30).liftsAskBar()
            Color.clear.frame(height: 70).liftsAskBar().environment(\.tabOnScreen, false)
        }.environment(\.askBarLifts, board))
        #expect(board.total == 80 && seen == 80)
    }

    /// The toolbar's Ask button says what it is, as high as HUD and Settings beside it.
    @Test func theToolbarButtonIsTheToolbarsHeight() {
        func size(_ iconOnly: Bool) -> CGSize { NSHostingView(rootView: AIGlowButton(title: "Chat", iconOnly: iconOnly, side: DS.toolbarButton) {}).fittingSize }
        #expect(size(false).height == 36 && size(false).width > 60 && size(false).width < 90)
        #expect(size(true) == CGSize(width: 36, height: 36))
    }

    private func settings() -> AssistantSettings { AssistantSettings(defaults: scratchDefaults("hw-askbar")) }

    /// The bar is there until you close it, and stays closed after a restart.
    @Test func closingTheBarIsRemembered() {
        let defaults = scratchDefaults("hw-askbar"), s = AssistantSettings(defaults: defaults), flight = AskBarFlight()
        #expect(s.bar)
        flight.close(s)                             // nothing on screen to fly between: it just goes
        #expect(!s.bar && !flight.flying && !AssistantSettings(defaults: defaults).bar)
        flight.open(s)
        #expect(s.bar && flight.landed == 1)        // the cursor goes into the field
        flight.open(s)
        #expect(flight.landed == 1)
    }

    /// Both ends and the shadow fit in the flying window, at the places they have on screen.
    @Test func theFlightStartsAndEndsWhereTheyAre() {
        let bar = CGRect(x: 300, y: 136, width: 680, height: 40), button = CGRect(x: 900, y: 850, width: 70, height: 36)
        let r = AskBarFlight.route(bar, button)
        #expect(r.window.contains(bar.insetBy(dx: -40, dy: -40)) && r.window.contains(button.insetBy(dx: -40, dy: -40)))
        for (screen, inside) in [(bar, r.from), (button, r.to)] {
            #expect(inside.size == screen.size && r.window.minX + inside.minX == screen.minX && r.window.maxY - inside.minY == screen.maxY)
        }
        #expect(r.from.minY > r.to.minY)            // it flies up
    }

    /// The whole window is for reading. Any way to a page puts the chat back at its side, and never opens one.
    @Test func aFullChatGivesWayToAPage() {
        let panel = AssistantPanelState()
        panel.giveWay()
        #expect(!panel.shown && !panel.full)
        panel.show(full: true)
        #expect(panel.shown && panel.full && panel.focus == 1)
        panel.giveWay()
        #expect(panel.shown && !panel.full)
        panel.show(full: true); panel.shown = false
        panel.giveWay()
        #expect(panel.full)                         // closed: its size is kept for the next time
    }

    private struct Dock: View {
        let assistant: Assistant
        var body: some View {
            Color.clear.frame(minWidth: 1240, minHeight: 720)
                .modifier(AssistantDock(assistant: assistant, panel: assistant.panel, settings: assistant.settings, flight: AskBarFlight(), page: .events))
        }
    }

    /// Back and forth between the side and the whole window, on screen, while it settles in: nothing breaks.
    @Test func theChatGoesFullAndBackOnScreen() {
        let a = Assistant(settings: settings())
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1400, height: 800), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: Dock(assistant: a))
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        func spin(_ s: Double) { let end = Date().addingTimeInterval(s); while Date() < end { window.layoutIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.016)) } }
        a.panel.show(full: false); spin(0.4)
        for gap in [0.5, 0.1, 0.03, 0.5] {
            a.panel.full = true; spin(gap)
            a.panel.full = false; spin(gap)
        }
        // Back at the side, it is drawn: a fade once left it blank there.
        a.panel.full = false; spin(0.6)
        let v = window.contentView!, side = NSRect(x: v.bounds.maxX - 360, y: 0, width: 340, height: v.bounds.height)
        let rep = v.bitmapImageRepForCachingDisplay(in: side)!
        v.cacheDisplay(in: side, to: rep)
        let colours = Set((0..<40).flatMap { x in (0..<40).map { y in rep.colorAt(x: x * rep.pixelsWide / 40, y: y * rep.pixelsHigh / 40) } })
        #expect(colours.count > 3)
        a.panel.show(full: true); spin(0.2)
        a.panel.shown = false; spin(0.4)
        #expect(!a.panel.shown)
    }

    /// Filling the window or at its side, the chat never makes the window's least size larger.
    @Test func theChatFitsTheSmallestWindow() {
        let a = Assistant(settings: settings())
        for full in [false, true] {
            a.panel.show(full: full)
            let size = NSHostingController(rootView: Dock(assistant: a)).sizeThatFits(in: CGSize(width: 0, height: 0))
            #expect(size == CGSize(width: 1240, height: 720))
        }
    }

    private struct Bar: View {
        let assistant: Assistant, settings: AssistantSettings, roomy: Bool
        var body: some View {
            Color.clear.toolbar {
                ToolbarItem(placement: .navigation) {
                    WindowTabBar(tabs: ["Events", "Patterns", "Protection", "Stories", "Network"].enumerated().map { .init(id: $0, title: $1, symbol: "network", badge: [1, 3, 4].contains($0) ? "12" : nil) }, selection: .constant(0))
                }
                ToolbarItem(placement: .primaryAction) {
                    AssistantToolbarButton(assistant: assistant, panel: assistant.panel, settings: settings, flight: AskBarFlight())
                }.sharedBackgroundVisibility(.hidden)
                ToolbarItemGroup(placement: .primaryAction) {
                    ForEach(["clock", "pause", "display", "gearshape"], id: \.self) { s in Button {} label: { Label(s, systemImage: s) } }
                }
                ToolbarSpacer(.fixed, placement: .primaryAction)
                ToolbarItem(placement: .primaryAction) { ToolbarSearchField(text: .constant(""), prompt: "Search").toolbarWidth(roomy: roomy) }
            }
            .navigationTitle("Hostwatch").navigationSubtitle("Live · Protection paused")
        }
    }

    /// With its word, the button still leaves every item on the toolbar, in the smallest window too.
    @Test(arguments: [1240.0, 1319, 1320]) func everyToolbarItemFits(width: CGFloat) throws {
        let s = settings()
        s.bar = false
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 720), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let host = NSHostingController(rootView: Bar(assistant: Assistant(settings: s), settings: s, roomy: width >= ToolbarSearchField.roomyWindow))
        host.sceneBridgingOptions = [.toolbars, .title]
        host.sizingOptions = []
        window.contentViewController = host
        window.toolbarStyle = .unified
        window.setContentSize(CGSize(width: width, height: 720))
        for _ in 0..<6 { window.layoutIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.03)) }
        let bar = try #require(window.toolbar)
        #expect(bar.visibleItems?.count == bar.items.count && bar.items.count == 8)
        #expect(ActivityWindowView.minSize.width == 1240 && ToolbarSearchField.roomyWindow == 1320)      // the widths above
    }
}

/// The answer above the Ask field: read without opening the chat.
@MainActor @Suite struct AssistantPeekTests {
    private func assistant() -> Assistant {
        let s = AssistantSettings(defaults: scratchDefaults("hw-peek"))
        s.commandsOnly = true                       // an answer with no model asked: the commands-only note
        return Assistant(settings: s)
    }

    @Test func itShowsTheLastQuestionAndItsAnswer() {
        let a = assistant()
        #expect(AssistantPeek.latest(a.messages).isEmpty)
        _ = a.send("what ran today")
        _ = a.send("and yesterday")
        let shown = AssistantPeek.latest(a.messages)
        #expect(shown.map(\.kind) == [.question, .note] && shown.first?.text == "and yesterday")
    }

    @Test func itIsAsTallAsTheAnswerUpToItsMost() {
        let a = assistant()
        _ = a.send("what ran today")
        let host = NSHostingView(rootView: AssistantPeek(assistant: a, panel: a.panel).frame(width: 680))
        for _ in 0..<3 { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        let h = host.fittingSize.height
        #expect(h > 60 && h < AssistantPeek.most + 80)
    }

    @Test func openingTheChatHidesIt() {
        let a = assistant()
        a.panel.peek = true
        a.panel.show(full: false)
        #expect(!a.panel.peek && a.panel.shown)
    }
}

/// The bar offers one question at a time, a new one every few seconds, every one in turn.
@Suite struct AskBarOffers {
    @Test func everyQuestionComesInTurn() {
        let start = Date(timeIntervalSinceReferenceDate: AssistantBar.turn * 30)      // a whole turn, offer 0 of 5
        let shown = (0..<5).map { AssistantBar.offer(at: start.addingTimeInterval(Double($0) * AssistantBar.turn), of: 5) }
        #expect(shown == [0, 1, 2, 3, 4])
        #expect(AssistantBar.offer(at: start.addingTimeInterval(AssistantBar.turn - 0.1), of: 5) == 0)   // it stays its whole turn
        #expect(AssistantBar.offer(at: start, of: 1) == 0)
    }
}
