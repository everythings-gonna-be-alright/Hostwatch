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

    func value(_ key: AnyHashable, live: Bool, _ make: () -> Value) -> Value {
        if let made, made.key == key || !live { return made.value }
        let value = make()
        made = (key, value)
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
