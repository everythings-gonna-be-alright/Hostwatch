import Foundation

/// Every kind of macOS notification Hostwatch sends. Each has a switch in Settings ▸ Notifications, in this order.
enum NotificationKind: String, CaseIterable, Identifiable {
    case stories, scans, ports, packages, protection, lists

    var id: String { rawValue }

    /// Where the switch is kept. The first two names are older than this list: they keep what you chose.
    var key: String {
        switch self {
        case .stories: "storyNotifications"
        case .protection: "criticalNotifications"
        default: rawValue + "Notifications"
        }
    }

    var title: String {
        switch self {
        case .stories: "New stories"
        case .scans: "Attempts to reach this Mac"
        case .ports: "New open ports"
        case .packages: "Dangerous packages"
        case .protection: "Protection stops"
        case .lists: "Lists that can't be updated"
        }
    }

    var detail: String {
        switch self {
        case .stories: "Suspicious steps that add up, with the chain and its signs."
        case .scans: "A device scans this Mac's ports, a new device reaches it, or anyone tries on a network you don't trust."
        case .ports: "A program starts listening on a port other devices can reach. Once per program and port."
        case .packages: "A malicious package in a project, or an install script that tried something it shouldn't."
        case .protection: "The collector or the network filter stopped, or Hostwatch was ended without you quitting it."
        case .lists: "A threat list or a malicious-package list failed to download."
        }
    }

    var symbol: String {
        switch self {
        case .stories: "point.3.connected.trianglepath.dotted"
        case .scans: "dot.radiowaves.left.and.right"
        case .ports: "network"
        case .packages: "shippingbox"
        case .protection: "shield.slash"
        case .lists: "arrow.clockwise.icloud"
        }
    }
}

/// What you chose in Settings ▸ Notifications. Everything is on until you turn it off.
struct NotificationChoices: Equatable {
    static let masterKey = "notificationsAllowed"

    var allowed = true
    var on = Set(NotificationKind.allCases)

    func sends(_ kind: NotificationKind) -> Bool { allowed && on.contains(kind) }

    init() {}

    init(_ defaults: UserDefaults) {
        func value(_ key: String) -> Bool? { defaults.object(forKey: key) as? Bool }
        allowed = value(Self.masterKey) ?? true
        on = Set(NotificationKind.allCases.filter { value($0.key) ?? true })
        // Lists followed the protection switch before they had their own. Written down once, or a later change to
        // that switch would move this one too.
        if value(NotificationKind.lists.key) == nil, let old = value(NotificationKind.protection.key) {
            defaults.set(old, forKey: NotificationKind.lists.key)
            if !old { on.remove(.lists) }
        }
    }

    func save(_ defaults: UserDefaults) {
        defaults.set(allowed, forKey: Self.masterKey)
        for kind in NotificationKind.allCases { defaults.set(on.contains(kind), forKey: kind.key) }
    }
}
