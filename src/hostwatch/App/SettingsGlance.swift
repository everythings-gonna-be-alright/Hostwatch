import Foundation

/// What Settings says at a glance: the value beside a page in the sidebar, and the pages that need you. Pure: facts in,
/// words out, so the sidebar and its tests read the same thing.
enum SettingsGlance {
    struct Facts: Equatable {
        var collectorRunning = true
        /// Registered, waiting for your approval in Login Items.
        var collectorWaiting = false
        var fullDiskAccess = true
        var sealed = true
        var hudOn = true
        var historyOn = true
        var historyLimit: Int64 = 0
        var historyError: String?
        var threatsOn = true
        var threatsUpdated: Date?
        var engine = AIEngine.claude
        var strongName = "Claude"
        var assistantOn = true
        var agentsWatched = false
    }

    /// Threat lists refresh daily: three days without one means they stopped.
    static let staleThreats: TimeInterval = 3 * 86_400

    /// The current value beside a page, nil for a page with no single one.
    static func value(_ page: SettingsPage, _ f: Facts, now: Date = Date()) -> String? {
        switch page {
        case .hud: return f.hudOn ? "On" : "Off"
        case .history: return f.historyOn ? ByteCountFormatter.string(fromByteCount: f.historyLimit, countStyle: .file) : "Off"
        case .threats:
            guard f.threatsOn else { return "Off" }
            return f.threatsUpdated.map { ago(now.timeIntervalSince($0)) } ?? "Not yet"
        case .models:
            switch f.engine {
            case .onDevice: return "On device"
            case .claude: return f.strongName
            case .hybrid: return "Both"
            }
        case .assistant: return f.assistantOn ? "On" : "Off"
        case .agents: return f.agentsWatched ? "On" : "Off"
        default: return nil
        }
    }

    /// Why a page needs you, nil when it doesn't. Only what you can fix there: a quiet sidebar means all is well.
    static func needsYou(_ page: SettingsPage, _ f: Facts, now: Date = Date()) -> String? {
        switch page {
        case .general:
            if f.collectorWaiting { return "The collector waits for your approval in Login Items" }
            if !f.collectorRunning { return "The collector isn't running" }
            if !f.fullDiskAccess { return "Hostwatch doesn't have Full Disk Access" }
            if !f.sealed { return "Data on disk isn't encrypted" }
            return nil
        case .history:
            guard f.historyOn, let error = f.historyError else { return nil }
            return "History can't be written: \(error)"
        case .threats:
            guard f.threatsOn, let updated = f.threatsUpdated, now.timeIntervalSince(updated) > staleThreats else { return nil }
            return "Threat lists haven't updated for \(Int(now.timeIntervalSince(updated) / 86_400)) days"
        default:
            return nil
        }
    }

    /// "5 min ago", "2 h ago", "3 d ago": short enough for the sidebar.
    static func ago(_ seconds: TimeInterval) -> String {
        if seconds < 3_600 { return "\(max(1, Int(seconds / 60))) min ago" }
        if seconds < 86_400 { return "\(Int(seconds / 3_600)) h ago" }
        return "\(Int(seconds / 86_400)) d ago"
    }
}
