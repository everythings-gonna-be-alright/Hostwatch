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
