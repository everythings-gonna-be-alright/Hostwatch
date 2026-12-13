import Combine
import SwiftUI

private struct TabOnScreenKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// This view's tab is in front of a window on screen: not another tab, not minimized, hidden or covered
    /// (ActivityWindowView sets it for each tab).
    var tabOnScreen: Bool {
        get { self[TabOnScreenKey.self] }
        set { self[TabOnScreenKey.self] = newValue }
    }
}

/// A value a view works out from its stores, made again only when `key` changes (a store's revision) and, while its
/// tab can't be seen, the last one kept. Views that scanned every pattern in `body` did it at each publish of any of
/// their stores, for hidden and minimized tabs too, and the main thread was busy half the time (DESIGN.md ▸ §11).
@MainActor
final class ViewMemo<Value>: ObservableObject {
    private var made: (key: AnyHashable, value: Value)?
    private var madeAt = Date.distantPast
    private var madeSteady: AnyHashable?

    /// `every`: while the key keeps changing but `steady` doesn't (a live session's events, the same session), made
    /// again at most this often. A redraw after the pause picks up the latest. A new `steady` is made at once.
    func value(_ key: AnyHashable, live: Bool, every interval: TimeInterval = 0, steady: AnyHashable? = nil,
               _ make: () -> Value) -> Value {
        if let made, made.key == key || !live { return made.value }
        if let made, interval > 0, steady != nil, steady == madeSteady, Date().timeIntervalSince(madeAt) < interval {
            return made.value
        }
        let value = make()
        made = (key, value)
        madeAt = Date()
        madeSteady = steady
        return value
    }
}

/// The main window on its way into the Dock or back: its look stays as it was.
@MainActor
final class WindowActivity: ObservableObject {
    static let main = WindowActivity()
    @Published var settling = false
}

/// The window's active state, held steady where a change would only cost: a hidden tab always sees an active window,
/// and the visible one keeps its look while the window goes into the Dock and back. A window that resigns or becomes
/// key changes `appearsActive` for every view in all five live tabs, glass included: 150 ms of updates and a
/// relayout of the whole window at the start of each minimize and in the first frame of each restore (a recorded
/// trace). Held, the value doesn't change, so nothing below updates.
struct SteadyActivity: ViewModifier {
    let shown: Bool
    @ObservedObject var activity = WindowActivity.main
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.controlActiveState) private var controlActiveState

    func body(content: Content) -> some View {
        let held = !shown || activity.settling
        content
            .environment(\.appearsActive, held ? true : appearsActive)
            .environment(\.controlActiveState, held ? .key : controlActiveState)
    }
}

/// Brings stores' changes into a page only while it is on screen. A page kept alive off screen (`PageDeck`) that
/// observed its stores redrew for nobody on every change: Agents on each batch of events, Running Now's charts every
/// second. Such a page holds its stores as plain properties, reads `pulse.beat` in its body and wears this. Coming on
/// screen draws it afresh anyway.
final class Pulse: ObservableObject {
    @Published var beat = 0
}

extension View {
    func followsWhileShown(_ pulse: Pulse, _ stores: [ObservableObjectPublisher]) -> some View {
        modifier(FollowsWhileShown(pulse: pulse, changes: Publishers.MergeMany(stores)))
    }
}

private struct FollowsWhileShown: ViewModifier {
    let pulse: Pulse
    let changes: Publishers.MergeMany<ObservableObjectPublisher>
    @Environment(\.tabOnScreen) private var onScreen

    func body(content: Content) -> some View {
        content.onReceive(changes) { _ in
            guard onScreen else { return }
            DispatchQueue.main.async { pulse.beat &+= 1 }          // after the change, not before it
        }
    }
}
