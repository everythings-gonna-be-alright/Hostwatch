import AppKit
import SwiftUI

/// The design system's tokens and chrome (docs/DESIGN.md ▸ Tokens and Components): the values the Events and
/// Protection pages settled on, named so a new view picks them instead of a fresh number.
enum DS {
    /// Spacing on a 4-point grid. Most views use these already as literals.
    enum Space {
        static let hairline: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
        /// Inside a header card (AreaHero, a window's header).
        static let hero: CGFloat = 18
    }

    /// Corner radii, always `.continuous`. One per kind of surface, larger as the surface grows.
    enum Radius {
        /// Chips, capsules' square cousins, small tiles.
        static let chip: CGFloat = 8
        /// Rows and inset panels inside a card (`InsetPanel`).
        static let inset: CGFloat = 12
        /// A card or list (`ListCard`, `SidePanel`, `cardSurface()`).
        static let card: CGFloat = 16
        /// A page section (`GlassSection`, `AreaActivity`).
        static let section: CGFloat = 20
        /// A page's header (`AreaHero`).
        static let hero: CGFloat = 22
        /// A notice floating over other apps (the AI check), as round as macOS's own notification banners.
        static let notice: CGFloat = 26
    }

    /// Type for what the system's text styles have no word for. Everything else is `.headline`, `.callout`, `.caption`
    /// and their kin: five sizes by hand, not one per view.
    enum Face {
        /// Data in a row: a path, a command, an address.
        static let data = Font.system(size: 11, design: .monospaced)
        /// The one thing a panel or a box is about.
        static let dataLarge = Font.system(size: 12, design: .monospaced)
        /// A small sign beside text: a chevron, a warning triangle.
        static let mark = Font.system(size: 9, weight: .semibold)
        /// A state dot.
        static let dot = Font.system(size: 7, weight: .bold)
        /// The symbol of an empty page.
        static let empty = Font.system(size: 22, weight: .medium)
    }

    /// Code in a difference. Away from red and green, which say removed and added there.
    enum Code {
        static func color(_ kind: CodeInk.Kind) -> Color {
            switch kind {
            case .keyword: .purple
            case .string: .blue
            case .number: .indigo
            case .comment: .secondary
            }
        }
    }

    /// Clear room around glass in a borderless window (questions, AI notices). Liquid Glass draws its edge past its
    /// shape: a window as tight as the card cut that edge into a hard rectangle, and macOS's window shadow traced it.
    static let floatingRoom: CGFloat = 14
    /// The height of the window toolbar's own buttons, for one that draws its own glass beside them.
    static let toolbarButton: CGFloat = 36
    /// The bar at the bottom of a page (`StatusBar`): one height on every page, whatever it holds.
    static let statusBar: CGFloat = 28

    /// The fill of a quiet panel inside glass: glass on glass blurs twice.
    static let insetFill = Color(nsColor: NSColor(name: NSColor.Name("hostwatch.inset")) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.045) : NSColor(white: 0, alpha: 0.06)    // light needs more to read at all
    })
    /// A selected row or segment: the text colour, never the accent (it can be graphite).
    static let selectionFill = Color.primary.opacity(0.16)
    /// The attention orange for anything filled with it, such as a count badge. The system orange is #FF9F0A in Dark
    /// Mode, which reads as yellow, and more so inside the toolbar's Liquid Glass lens. Apple's deeper orange stays
    /// orange there and in screenshots.
    static let attention = Color(.sRGB, red: 1.0, green: 0.584, blue: 0.0)

    /// Danger: what is dangerous, blocked or known bad. A sign fills with `dangerFill` and writes on it in `onDanger`.
    /// Red words on a pale red tint looked like old paint. Light is nearly solid, so white still reads on a white page.
    static let danger = Color.red
    static let dangerFill = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return NSColor.systemRed.withAlphaComponent(dark ? 0.7 : 0.88)
    })
    static let onDanger = Color.white
}

extension View {
    /// A capsule danger sign (a chip, a pill): white on the bright danger red. The one way small red signs look.
    func dangerSign() -> some View {
        foregroundStyle(DS.onDanger).background(Capsule().fill(DS.dangerFill))
    }
}

/// A chip on a danger sign (the red card of a dangerous story). An important one is inverted, solid white with red
/// words, so it is read first. A minor one is a quiet veil of white. Outlined white chips of both kinds looked alike.
struct OnDangerChip: View {
    let text: String
    let symbol: String
    var strong = true

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(strong ? .semibold : .medium))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(strong ? DS.danger : DS.onDanger.opacity(0.85))
            .background(Capsule().fill(strong ? DS.onDanger : DS.onDanger.opacity(0.14)))
    }
}

// MARK: Status bar

/// The bar at the bottom of a page: counts and quiet status. The same height, type and margins on every page, so going
/// from Events to Patterns to Network doesn't move it. What it holds fits the height: sparklines, a small button.
struct StatusBar<Content: View>: View {
    var spacing: CGFloat? = nil
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: spacing) { content }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .lineLimit(1)
            .controlSize(.small)
            .padding(.horizontal, DS.Space.m)
            .frame(height: DS.statusBar)
    }
}

// MARK: Cards

/// A content card: looks like Liquid Glass over the page's fixed backdrop, but draws once instead of sampling and
/// blurring what is behind it every frame (DESIGN.md ▸ Liquid Glass). Real glass stays on what floats over content.
struct CardSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let radius: CGFloat
    let tint: Color?

    func body(content: Content) -> some View {
        content.background { surface.allowsHitTesting(false).accessibilityHidden(true) }
    }

    private var surface: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = scheme == .dark
        return shape
            // One even fill (a gradient across a big card showed as steps on an 8-bit window). Dark matches real glass
            // in an active window (85 vs 86). Light is more solid than glass on purpose: glass's white on a pale page
            // left cards, text and pills too faint to read.
            // A tinted card washes less white under its colour: the full wash greyed a red verdict into dull brown.
            .fill(Color.white.opacity(dark ? (tint == nil ? 0.18 : 0.07) : 0.66))
            .overlay { if let tint { shape.fill(tint) } }
            // The rim: light catching the top edge, a hairline below. In light, a hairline all round sets the card off.
            .overlay(shape.strokeBorder(LinearGradient(colors: dark
                    ? [.white.opacity(0.24), .white.opacity(0.05), .white.opacity(0.10)]
                    : [.black.opacity(0.07), .black.opacity(0.09), .black.opacity(0.13)],
                startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .shadow(color: .black.opacity(dark ? 0.22 : 0.08), radius: dark ? 8 : 8, y: 3)
    }
}

extension View {
    /// A content card (sections, lists, panels beside a list), optionally tinted to carry state.
    func cardSurface(_ radius: CGFloat = DS.Radius.card, tint: Color? = nil) -> some View {
        modifier(CardSurface(radius: radius, tint: tint))
    }
}

// MARK: One style for every window

extension View {
    /// What every SwiftUI root in the app wears, so one design system holds in every window and panel: buttons are
    /// Liquid Glass capsules, as the toolbar's controls are, never bordered rectangles. Each `NSHostingView` and
    /// `NSHostingController` applies it (DesignRules checks), since environment doesn't cross a hosting boundary.
    func hostwatchStyle() -> some View {
        buttonBorderShape(.capsule)
    }
}

// MARK: Header actions

/// The controls at the trailing edge of a page header: one size for all, so a button lines up with the mode switch
/// beside it. A small button next to a regular segmented picker sat lower and looked like a different app.
struct HeaderActions<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: DS.Space.s) { content }
            .controlSize(.regular)
            .buttonStyle(.glass)
            .fixedSize()
    }
}

/// A page header's action (Check Now): a Liquid Glass capsule as tall as the mode switch beside it, as the
/// toolbar's controls are drawn. While it works, its icon turns into a spinner and its title says so (DESIGN.md §7),
/// and it can't be pressed twice.
struct HeaderButton: View {
    let title: String
    let symbol: String
    var busyTitle: String? = nil
    var busy = false
    var help: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                ZStack {
                    Image(systemName: symbol).opacity(busy ? 0 : 1)
                    if busy { ProgressView().controlSize(.mini) }
                }
                .frame(width: 16)
                Text(busy ? (busyTitle ?? title) : title).monospacedDigit()
            }
            .padding(.horizontal, 4)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .disabled(busy)
        .help(help.isEmpty ? title : help)
        .accessibilityLabel(busy ? (busyTitle ?? title) : title)
    }
}

/// A button's title with the key that does the same, quieter beside it: "Fine  F". For an action the keys reach
/// while its view has focus, so the pointer teaches the keys.
struct KeyedTitle: View {
    let title: String
    let key: String

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            Text(key).font(.caption2.weight(.medium)).foregroundStyle(.secondary).accessibilityHidden(true)
        }
    }
}

// MARK: Secondary windows

/// The strip under a window's title bar: a blur that fades out downwards, so what scrolls up passes softly under
/// the traffic lights and the title instead of colliding with them.
struct TitleBarBlur: ViewModifier {
    /// How far the fade runs below the title bar.
    var fade: CGFloat = 24
    var on = true

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) { if on {
            GeometryReader { g in
                let bar = max(g.safeAreaInsets.top, 28)
                Rectangle()
                    .fill(.regularMaterial)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0),
                                                 .init(color: .black, location: bar / (bar + fade)),
                                                 .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(height: bar + fade)
                    .offset(y: -g.safeAreaInsets.top)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } }
    }
}

extension View {
    func titleBarBlur() -> some View { modifier(TitleBarBlur()) }
}

/// A mark on a corner that hangs past the edge: a count, an outcome badge, a running dot. The overhang is part of the
/// frame in every state, shown or not, so a scroll view or a card's clip never cuts it and nothing shifts when it comes
/// and goes (DESIGN.md §9: every state has its room). Never `.offset` a mark out of its frame.
struct CornerMark<Mark: View>: ViewModifier {
    let alignment: Alignment
    let overhang: CGFloat
    @ViewBuilder let mark: () -> Mark

    func body(content: Content) -> some View {
        content
            .padding(Self.edges(alignment), overhang)
            .overlay(alignment: alignment) { mark() }
    }

    static func edges(_ a: Alignment) -> Edge.Set {
        var e: Edge.Set = []
        if a.vertical == .top { e.insert(.top) } else if a.vertical == .bottom { e.insert(.bottom) }
        if a.horizontal == .leading { e.insert(.leading) } else if a.horizontal == .trailing { e.insert(.trailing) }
        return e
    }
}

extension View {
    func cornerMark<Mark: View>(_ alignment: Alignment = .topTrailing, overhang: CGFloat = DS.Space.xs,
                                @ViewBuilder _ mark: @escaping () -> Mark) -> some View {
        modifier(CornerMark(alignment: alignment, overhang: overhang, mark: mark))
    }
}

/// A window beside the main one (Ask AI, Watch Closely, a story, a domain, a launch chain): the page runs under a
/// clear title bar, the title shows over a fading blur, and it opens over a full-screen Hostwatch.
@MainActor
enum SecondaryWindow {
    static func make(title: String, size: NSSize, minSize: NSSize? = nil, showsTitle: Bool = true,
                     miniaturizable: Bool = true, titleBlur: Bool = true, sidebar: Bool = false, root: some View) -> NSWindow {
        make(title: title, size: size, minSize: minSize, showsTitle: showsTitle, miniaturizable: miniaturizable,
             titleBlur: titleBlur, sidebar: sidebar) { _ in root }
    }

    /// The same, for a page with its own Close or Dismiss: `content` gets the action that closes this window.
    /// `titleBlur: false` for a page that keeps its own top clear, such as a sidebar running under the traffic lights.
    /// `sidebar: true` for an inset glass sidebar: an empty toolbar moves the traffic lights in from the corner, where
    /// the sidebar's rounded edge cut through them, and gives the window macOS's larger, concentric corner.
    static func make<Content: View>(title: String, size: NSSize, minSize: NSSize? = nil, showsTitle: Bool = true,
                                    miniaturizable: Bool = true, titleBlur: Bool = true, sidebar: Bool = false,
                                    content: (_ close: @escaping () -> Void) -> Content) -> NSWindow {
        var style: NSWindow.StyleMask = [.titled, .closable, .resizable, .fullSizeContentView]
        if miniaturizable { style.insert(.miniaturizable) }
        let least = minSize ?? NSSize(width: min(size.width, 680), height: min(size.height, 640))
        let size = fitting(size, least: least, screen: NSScreen.main?.visibleFrame.size)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
        window.title = title                                // always set: the Window menu lists it
        window.titlebarAppearsTransparent = true
        window.titleVisibility = showsTitle ? .visible : .hidden
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        if sidebar {
            window.toolbar = NSToolbar(identifier: "hostwatch.sidebar")
            window.toolbarStyle = .unified
        }
        let close: () -> Void = { [weak window] in window?.close() }
        let host = NSHostingView(rootView: content(close).modifier(TitleBarBlur(fade: titleBlur ? 24 : 0, on: titleBlur)).hostwatchStyle())
        // The window's size is its own. SwiftUI would set the least height from text wrapped as narrow as it goes, and
        // macOS would push the window past the screen, its bottom buttons with it.
        host.sizingOptions = []
        window.contentView = host
        // As constraints: the hosting view resets the window's contentMinSize.
        NSLayoutConstraint.activate([host.widthAnchor.constraint(greaterThanOrEqualToConstant: least.width),
                                     host.heightAnchor.constraint(greaterThanOrEqualToConstant: least.height)])
        window.center()
        return window
    }

    /// The size asked for, or what the screen has room for.
    static func fitting(_ size: NSSize, least: NSSize, screen: NSSize?) -> NSSize {
        guard let screen else { return size }
        return NSSize(width: max(min(size.width, screen.width - DS.Space.xl * 2), least.width),
                      height: max(min(size.height, screen.height - DS.Space.xl * 2), least.height))
    }
}

/// A toolbar capsule beside Classify with AI: the same glass, height and type, in the text colour. A tinted capsule
/// or icon there read louder than it and, on the bar's glass, an alarming pink.
struct CapsuleActionStyle: ButtonStyle {
    /// Callout 24 high at small, body 30 at regular, 11 or 14 at the sides: shared with `AIGlowButtonStyle`. A fixed
    /// height, not padding round the label: each symbol's own height made the two capsules differ by a point or two.
    static func padding(small: Bool) -> CGFloat { small ? 11 : 14 }
    static func height(small: Bool) -> CGFloat { small ? 24 : 30 }
    /// An icon alone: a true circle as tall as the capsule beside it (padding round a symbol made an oval).
    var iconOnly = false
    @Environment(\.controlSize) private var size
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let small = size == .small || size == .mini, pad = Self.padding(small: small), side = Self.height(small: small)
        configuration.label
            .font(small ? .callout : .body)
            .imageScale(.medium)
            .padding(.horizontal, iconOnly ? 0 : pad)
            .frame(width: iconOnly ? side : nil, height: side)
            .glassEffect(.regular.interactive(), in: Capsule())
            .overlay { if configuration.isPressed { Capsule().fill(.black.opacity(0.18)).allowsHitTesting(false) } }
            .opacity(enabled ? 1 : 0.55)
            .contentShape(Capsule())
    }
}

/// "12 Selected ×" in a list's toolbar, from two selected rows: how many a command will act on, and a way out (Esc
/// The symbol over an empty page or panel, in a plain round seal. Not glass: a seal is content, and glass in a card
/// inside a page's `GlassEffectContainer` was drawn out of round (the map's details).
struct EmptySeal<Symbol: View>: View {
    @ViewBuilder var symbol: Symbol

    var body: some View {
        symbol.font(DS.Face.empty).foregroundStyle(.secondary)
            .frame(width: 52, height: 52)
            .background(Circle().fill(DS.insetFill))
    }
}

extension EmptySeal where Symbol == Image {
    init(_ systemName: String) { self.init { Image(systemName: systemName) } }
}

/// does the same). The bar's capsule in the text colour.
struct SelectionChip: View {
    let count: Int
    let clear: () -> Void

    var body: some View {
        if count > 1 {
            Button(action: clear) {
                HStack(spacing: 6) {
                    Text("\(count.formatted()) Selected").monospacedDigit().lineLimit(1)
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
            }
            .buttonStyle(CapsuleActionStyle())
            .fixedSize()
            .help("Clear the selection (Esc)")
            .accessibilityLabel("\(count) selected. Clear the selection")
        }
    }
}
