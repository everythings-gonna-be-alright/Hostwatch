import SwiftUI

/// Words that change with the clock ("Idle 12 min", a timeline's moving edge), redrawn on whole periods: every view on
/// the same period ticks in one update, and none while its tab isn't on screen. Each tick updates the whole window, so
/// rows that started their own timers (each from when it appeared) cost an update apiece, hidden tabs included.
struct ShownClock<Content: View>: View {
    let every: TimeInterval
    @ViewBuilder let content: (Date) -> Content
    @Environment(\.tabOnScreen) private var onScreen

    var body: some View {
        TimelineView(ShownSchedule(period: every, running: onScreen)) { context in content(context.date) }
    }
}

/// Now, then each whole multiple of `period` (since the reference date), so equal periods line up. Stopped: now only.
struct ShownSchedule: TimelineSchedule, Equatable {
    let period: TimeInterval
    let running: Bool

    func entries(from start: Date, mode: TimelineScheduleMode) -> AnySequence<Date> {
        let period = max(0.1, period), running = running
        return AnySequence { () -> AnyIterator<Date> in
            var next: Date? = start
            return AnyIterator {
                guard let now = next else { return nil }
                next = running ? Self.after(now, period: period) : nil
                return now
            }
        }
    }

    /// The first whole multiple of `period` after `date`.
    static func after(_ date: Date, period: TimeInterval) -> Date {
        let t = date.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: ((t / period).rounded(.down) + 1) * period)
    }
}
