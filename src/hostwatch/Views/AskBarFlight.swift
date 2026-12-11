import AppKit
import SwiftUI

/// The ask bar closes into the toolbar's Chat button and opens out of it, one or the other on screen, never both.
/// The toolbar is drawn outside the window's content, so nothing in the page can move into it: a glass capsule in a
/// clear window of its own flies between the two for a moment, and takes no clicks.
@MainActor final class AskBarFlight: ObservableObject {
    /// In the air: the bar and the button both keep their place, unseen.
    @Published private(set) var flying = false
    /// Moved when the bar has opened from the button: the cursor goes into its field.
    @Published private(set) var landed = 0
    /// Where each is drawn now.
    weak var bar: NSView?
    weak var button: NSView?
    private var window: NSWindow?

    static let seconds = 0.42

    func close(_ settings: AssistantSettings) { move(settings, open: false) }
    func open(_ settings: AssistantSettings) { move(settings, open: true) }

    private func move(_ settings: AssistantSettings, open: Bool) {
        guard !flying, settings.bar != open else { return }
        let from = Self.place(open ? button : bar)
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard !still, let from, let home = (open ? button : bar)?.window, home.isVisible else {
            settings.bar = open
            if open { landed += 1 }
            return
        }
        flying = true
        settings.bar = open
        Task {
            // What it flies to is laid out first: a bar that was closed has no place yet.
            var to: CGRect?
            for _ in 0..<8 where to == nil {
                try? await Task.sleep(for: .milliseconds(16))
                to = Self.place(open ? bar : button)
            }
            if let to {
                fly(from: from, to: to, open: open, over: home)
                try? await Task.sleep(for: .seconds(Self.seconds))
            }
            flying = false
            if open { landed += 1 }
            // The real one is drawn before the flying one goes: no gap between them.
            let done = window
            window = nil
            try? await Task.sleep(for: .milliseconds(60))
            done.map { $0.parent?.removeChildWindow($0); $0.orderOut(nil) }
        }
    }

    /// On the screen, nil when it isn't drawn.
    static func place(_ view: NSView?) -> CGRect? {
        guard let view, let window = view.window, view.bounds.width > 1 else { return nil }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }

    /// The window that holds both ends and the shadow, and each end in its own top-left coordinates.
    static func route(_ from: CGRect, _ to: CGRect) -> (window: CGRect, from: CGRect, to: CGRect) {
        let all = from.union(to).insetBy(dx: -40, dy: -40).integral
        func inside(_ r: CGRect) -> CGRect { CGRect(x: r.minX - all.minX, y: all.maxY - r.maxY, width: r.width, height: r.height) }
        return (all, inside(from), inside(to))
    }

    private func fly(from: CGRect, to: CGRect, open: Bool, over home: NSWindow) {
        let route = Self.route(from, to)
        let w = NSPanel(contentRect: route.window, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.animationBehavior = .none
        w.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        w.setAccessibilityElement(false)
        let host = NSHostingView(rootView: FlyingAskBar(from: route.from, to: route.to, open: open).hostwatchStyle())
        host.sizingOptions = []
        w.contentView = host
        w.appearance = home.effectiveAppearance
        home.addChildWindow(w, ordered: .above)
        w.setFrame(route.window, display: true)
        window = w
    }
}

/// The bar turning into the button, or back: its words fade while it shrinks, "Chat" appears at the end.
private struct FlyingAskBar: View {
    let from: CGRect
    let to: CGRect
    let open: Bool
    @StateObject private var state = AskBarFlightState()

    var body: some View {
        let r = state.there ? to : from, isBar = state.there == open
        ZStack {
            HStack(spacing: DS.Space.s) {
                Image(systemName: "sparkles").font(.title3).foregroundStyle(AIGlow.iconGradient)
                Text("Ask about this Mac, or say what to open").foregroundStyle(.secondary).lineLimit(1).fixedSize()
                Spacer(minLength: 0)
            }
            .padding(.leading, DS.Space.l)
            .frame(width: r.width, alignment: .leading)
            .opacity(isBar ? 1 : 0)
            HStack(spacing: 6) {
                Image(systemName: "sparkles").imageScale(.large).foregroundStyle(AIGlow.iconGradient)
                Text("Chat").fixedSize()
            }
            .opacity(isBar ? 0 : 1)
        }
        .frame(width: r.width, height: r.height)
        .clipShape(Capsule())
        .background { AIGlow(strength: 0.34, moving: false).clipShape(Capsule()) }
        .glassEffect(.regular, in: Capsule())
        .shadow(color: .black.opacity(isBar ? 0.28 : 0.1), radius: isBar ? 20 : 4, y: isBar ? 10 : 1)
        .position(x: r.midX, y: r.midY)
        .onAppear { withAnimation(.smooth(duration: AskBarFlight.seconds - 0.04)) { state.there = true } }
        .accessibilityHidden(true)
    }
}

/// Where it is heading (no @State macro with the command line tools).
@MainActor private final class AskBarFlightState: ObservableObject { @Published var there = false }

/// Tells the flight where a view is drawn, wherever it lives: the page or the toolbar.
struct FlightAnchor: NSViewRepresentable {
    let seen: (NSView) -> Void
    func makeNSView(context: Context) -> NSView { let v = NSView(); seen(v); return v }
    func updateNSView(_ view: NSView, context: Context) { seen(view) }
}
