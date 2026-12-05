import Foundation

/// When the collector service, still the old binary after an update replaced the app, may exit so launchd starts the
/// new one. Exiting as soon as the binary changed made launchd start a half-copied app: it refused it (exit 78) and
/// gave up until the app registered the service again, with two password prompts. So it waits until the binary has
/// stopped changing and the new app's signature checks out. Pure: the caller looks at the disk.
struct UpdateRestart {
    /// The executable as seen on disk; nil while it isn't there (mid-replace, or the app was removed).
    struct Look: Equatable { var modified: Date; var size: Int }
    enum Step: Equatable { case idle, wait, verify, restart }

    /// Unchanged this long: the copy is done.
    static let settle: TimeInterval = 5
    /// A complete-looking app whose signature fails is checked again after this, not at every look.
    static let retryInvalid: TimeInterval = 30
    /// Still not valid after this long: worth one line in the log (the old version keeps running meanwhile).
    static let stuckAfter: TimeInterval = 600

    private var birth: Look?
    private(set) var changedAt: Date?
    private var last: Look?
    private var stableSince: Date?
    private var notBefore = Date.distantPast

    init(birth: Look?) { self.birth = birth }

    var isPending: Bool { changedAt != nil }

    /// One look at the executable. `.verify`: the caller checks the new app's signature and reports with `verified`.
    mutating func observe(_ look: Look?, at now: Date) -> Step {
        if changedAt == nil {
            // Unreadable when the service started: the first look is its own binary, not an update.
            guard let birth else { self.birth = look; return .idle }
            if look == birth { return .idle }
            changedAt = now
        }
        if stableSince == nil || look != last { last = look; stableSince = now }
        guard look != nil, let stableSince, now.timeIntervalSince(stableSince) >= Self.settle, now >= notBefore else { return .wait }
        return .verify
    }

    mutating func verified(_ ok: Bool, at now: Date) -> Step {
        if ok { return .restart }
        notBefore = now.addingTimeInterval(Self.retryInvalid)
        return .wait
    }

    func isStuck(at now: Date) -> Bool { changedAt.map { now.timeIntervalSince($0) >= Self.stuckAfter } ?? false }
}
