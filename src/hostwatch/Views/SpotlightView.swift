import SwiftUI

/// The light on what the assistant points at: a comet goes round it once, to catch the eye, and a violet wash and
/// outline stay while it is lit, the app's look for AI. A comet going round for the whole half minute pulled the eye
/// back again and again.
struct SpotlightGlow: View {
    var radius: CGFloat = DS.Radius.inset

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(radius, 60), style: .continuous)
        AIWorkingGlow(cornerRadius: radius, once: Spotlight.shared.shown?.at ?? Date())
            .background(Self.wash, in: shape)
            .overlay { shape.strokeBorder(Self.edge, lineWidth: 1.5) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    static let wash = Color(nsColor: AIWorkingGlow.violet).opacity(0.14)
    static let edge = Color(nsColor: AIWorkingGlow.violet).opacity(0.7)
}

extension View {
    /// Lit while `on`. `room` lets the light stand clear of text without moving anything.
    func spotlit(_ on: Bool, radius: CGFloat = DS.Radius.inset, room: CGFloat = 0) -> some View {
        overlay { if on { SpotlightGlow(radius: radius).padding(-room).transition(.opacity) } }
    }

    /// A control the assistant can point at.
    func spotlight(_ element: AssistantElement, radius: CGFloat = DS.Radius.inset, room: CGFloat = DS.Space.xs) -> some View {
        modifier(ElementSpotlight(element: element, radius: radius, room: room))
    }

    /// Scrolls to the first lit row once for each time something is lit: a list that moves under it (Running Now sorts
    /// every three seconds) doesn't pull you back. `row` is its id, nil until the list has it.
    func scrollsToSpotlight(_ row: AnyHashable?) -> some View { modifier(SpotlightScroll(row: row)) }
}

private struct ElementSpotlight: ViewModifier {
    let element: AssistantElement
    let radius: CGFloat
    let room: CGFloat
    @ObservedObject private var light = Spotlight.shared

    func body(content: Content) -> some View { content.spotlit(light.lights(element), radius: radius, room: room).id(element) }
}

private struct SpotlightScroll: ViewModifier {
    let row: AnyHashable?
    @ObservedObject private var light = Spotlight.shared
    @StateObject private var done = Done()
    final class Done: ObservableObject { var turn = 0 }

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.task(id: [light.shown.map { AnyHashable($0.turn) }, row]) {
                guard let shown = light.shown, let row, done.turn != shown.turn else { return }
                // The page may have just opened: its rows are laid out first.
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                done.turn = shown.turn
                proxy.scrollTo(row, anchor: .center)
            }
        }
    }
}

/// A settings pane's form scrolls to the setting that is lit.
struct SpotlightForm<Content: View>: View {
    @ObservedObject private var light = Spotlight.shared
    @ViewBuilder var content: Content

    var body: some View {
        content.scrollsToSpotlight(light.shown.flatMap { if case .element(let e) = $0.what { AnyHashable(e) } else { nil } })
    }
}

/// A table row's band that follows the light by itself: the table's rows aren't made again for it.
struct SpotlightRow: View {
    var content: AnyView?
    let lit: (Spotlight) -> Bool
    @ObservedObject private var light = Spotlight.shared

    init(content: AnyView? = nil, lit: @escaping (Spotlight) -> Bool) { self.content = content; self.lit = lit }
    var body: some View { RowBand(content: content, lit: lit(light)) }
}
