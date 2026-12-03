import Foundation

/// Whether any Hostwatch window is on screen, and whether Hostwatch is the app in front. A store's display-only
/// announcements (counts, last-seen times, charts) wait while no window is on screen and go out once when one shows
/// again: views of a minimized, closed or covered window redrew at each one, 5% of a core with the window in the
/// Dock (a recorded trace). While a window shows but you work in another app, they go out every few seconds instead
/// of every second. The data itself is always current, only the redraw waits. Decisions, alerts and anything logic
/// listens to are never held.
@MainActor
final class UIPresence {
    static let shared = UIPresence()
    /// How often announcements go out while a window shows but Hostwatch isn't the app in front.
    static let backgroundPace: TimeInterval = 5

    private(set) var visible = true
    private(set) var active = true
    private var waiting: [ObjectIdentifier: () -> Void] = [:]
    private var paceTimer: Timer?

    /// Announces now if a window is on screen and Hostwatch is in front, else later (the latest per owner).
    func whenSeen(_ owner: AnyObject, _ announce: @escaping () -> Void) {
        if visible && active { announce(); return }
        waiting[ObjectIdentifier(owner)] = announce
        if visible { schedulePace() }
    }

    func set(visible: Bool, active: Bool) {
        guard visible != self.visible || active != self.active else { return }
        self.visible = visible
        self.active = active
        if visible && active { flush() } else if visible { schedulePace() } else { paceTimer?.invalidate(); paceTimer = nil }
    }

    private func schedulePace() {
        guard paceTimer == nil, !waiting.isEmpty else { return }
        paceTimer = Timer.scheduledTimer(withTimeInterval: Self.backgroundPace, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.paceTimer = nil
                if self.visible { self.flush() }
            }
        }
    }

    private func flush() {
        paceTimer?.invalidate()
        paceTimer = nil
        let due = waiting
        waiting = [:]
        for announce in due.values { announce() }
    }
}
