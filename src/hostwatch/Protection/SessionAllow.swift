import Foundation

/// Allow for This Session (ADR 0042): the second Allow Once of a pattern offers to let it go on until Hostwatch quits,
/// so a tool you run all afternoon asks twice, not forty times. Kept in memory only: nothing is decided for good, and a
/// pattern you decide (Always Block included) is judged by that decision before this is looked at.
struct SessionAllow {
    private(set) var once: Set<String> = []
    private(set) var session: Set<String> = []

    /// You allowed it once already: its next question offers Allow for This Session in place of Allow Once.
    func offered(_ key: String) -> Bool { once.contains(key) }
    func allows(_ key: String) -> Bool { session.contains(key) }

    /// Allow Once (or, when offered, Allow for This Session) on this pattern.
    mutating func allowed(_ key: String) {
        if once.contains(key) { session.insert(key) } else { once.insert(key) }
    }

    /// A block starts the count again.
    mutating func blocked(_ key: String) {
        once.remove(key)
        session.remove(key)
    }
}
