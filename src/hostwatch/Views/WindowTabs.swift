import SwiftUI

/// Events' own pages, in `PageDeck`.
enum EventsPage: Int, CaseIterable { case list, running, agents }

/// Tabs shown at least once (kept alive, see the window body).
final class VisitedTabs: ObservableObject {
    @Published var tabs: Set<Int> = []
    /// The tab that follows its data: the one on screen, from the frame after the switch.
    @Published var live = -1
    /// The page last chosen, for a switch still waiting for its turn: a quicker second click wins.
    var wanted = -1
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

/// Pages that trade places at once: the window's tabs, and Events' own (the list, Running Now, Agents). Each page
/// stays alive once built, just past the right edge. A click draws `PagePlaceholder` over the old page, and the
/// pages trade places a turn later, once that frame is on screen: coming on screen is the slow part (a table makes
/// and measures its visible rows again and catches up on what it missed). Hiding a page by opacity or zIndex
/// detached its AppKit tables, and re-attaching cost ~2 ms per cell. A hidden page keeps the size it was last seen at.
struct PageDeck<Page: View>: View {
    @ObservedObject var deck: VisitedTabs
    /// The page chosen: it shows from the next turn.
    let current: Int
    /// Covered or minimized, no page follows the window's redraws.
    var windowShown = true
    /// The placeholder with the page's margins (a whole tab) or without (inside a tab that has them).
    var inset = true
    @ViewBuilder let page: (Int) -> Page
    /// A deck inside a hidden tab is hidden too.
    @Environment(\.tabOnScreen) private var outerOnScreen

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(deck.tabs.sorted(), id: \.self) { p in
                    let live = deck.live == p, onScreen = live && windowShown && outerOnScreen
                    let size = live ? geo.size : (deck.sizes[p] ?? geo.size)
                    HiddenTabGate(shown: onScreen) {
                        page(p).environment(\.tabOnScreen, onScreen).modifier(SteadyActivity(shown: live))
                    }
                        .equatable()
                        .frame(width: size.width, height: size.height)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { s in
                            if deck.live == p || deck.sizes[p] == nil { deck.sizes[p] = s }
                        }
                        .offset(x: live ? 0 : geo.size.width + 40)
                        .allowsHitTesting(live)
                        .accessibilityHidden(!live)
                }
                if deck.live != current {
                    PagePlaceholder(inset: inset).frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .clipped()
        .onAppear { deck.tabs.insert(current); deck.live = current }
        .onChange(of: current) { _, p in
            deck.wanted = p
            DispatchQueue.main.async {                      // after this frame: the placeholder is drawn first
                guard deck.wanted == p else { return }
                if !deck.tabs.contains(p) { deck.tabs.insert(p) }
                deck.live = p
            }
        }
    }
}
