import Foundation

/// What Settings ▸ Overview looks at, read from the app's engines.
struct SettingsFacts: Equatable, Sendable {
    var collectorRunning: Bool
    var collectorStatus: String
    var fullDiskAccess: Bool
    var sealed: Bool
    var notificationsOn: Bool
    var listsOn: Bool
    var listsUpdated: Date?
    var version: String
    var update: String?
    var aiReady: Bool
    var aiDetail: String
    var now = Date()

    @MainActor static func now(_ c: SettingsContext, fullDiskAccess: Bool) -> SettingsFacts {
        let engine = c.classifier.engine
        let local = engine.usesOnDevice ? c.classifier.localStatus : .ready
        return SettingsFacts(
            collectorRunning: c.collector.isRunning, collectorStatus: c.collector.statusText,
            fullDiskAccess: fullDiskAccess, sealed: Vault.shared.isSealed,
            notificationsOn: c.criticalAlerts.choices.allowed && !c.criticalAlerts.refusedByMacOS,
            listsOn: c.intel.enabled,
            listsUpdated: ThreatIntel.Feed.allCases.compactMap { c.intel.states[$0.rawValue]?.updated }.max(),
            version: c.updates.currentVersion, update: c.updates.available?.version,
            aiReady: local.isReady, aiDetail: local.isReady ? engine.title : local.label)
    }
}

/// One line of Overview: a check, what it found, and the button that fixes it.
struct SettingsCheck: Identifiable, Equatable, Sendable {
    enum Fix: Equatable, Sendable {
        case startCollector, fullDiskAccess, notifications, updateLists, openRelease
        case page(SettingsPage)

        var title: String {
            switch self {
            case .startCollector: "Start…"
            case .fullDiskAccess: "Grant Access…"
            case .notifications: "Turn On…"
            case .updateLists: "Update Now"
            case .openRelease: "Open Release Page"
            case .page: "Open"
            }
        }
    }

    let id: String
    let title: String
    let detail: String
    let ok: Bool
    var fix: Fix? = nil
}

enum SettingsChecks {
    /// Lists older than this are stale: they download once a day.
    static let listsFresh: TimeInterval = 2 * 86_400

    static func checks(_ f: SettingsFacts) -> [SettingsCheck] {
        let listsFresh = f.listsUpdated.map { f.now.timeIntervalSince($0) < Self.listsFresh } ?? false
        return [
            SettingsCheck(id: "collector", title: "Collector running", detail: f.collectorStatus, ok: f.collectorRunning,
                          fix: f.collectorRunning ? .page(.general) : .startCollector),
            SettingsCheck(id: "fda", title: "Full Disk Access",
                          detail: f.fullDiskAccess ? "Granted" : "Needed to see reads of Mail, Messages and Safari data",
                          ok: f.fullDiskAccess, fix: f.fullDiskAccess ? nil : .fullDiskAccess),
            SettingsCheck(id: "vault", title: "Data encrypted",
                          detail: f.sealed ? "Sealed with a key only Hostwatch can use" : "Patterns and history are stored without encryption",
                          ok: f.sealed, fix: f.sealed ? nil : .page(.general)),
            SettingsCheck(id: "notifications", title: "Notifications",
                          detail: f.notificationsOn ? "Stories and questions reach you" : "Off, you won't hear about new stories",
                          ok: f.notificationsOn, fix: f.notificationsOn ? .page(.notifications) : .notifications),
            SettingsCheck(id: "lists", title: "Threat lists current",
                          detail: !f.listsOn ? "Off" : f.listsUpdated == nil ? "Not downloaded yet"
                              : listsFresh ? "Updated \(StoryEngine.ago(f.listsUpdated!))" : "Last updated \(StoryEngine.ago(f.listsUpdated!))",
                          ok: f.listsOn && listsFresh, fix: f.listsOn ? (listsFresh ? .page(.threats) : .updateLists) : .page(.threats)),
            SettingsCheck(id: "update", title: "Up to date",
                          detail: f.update.map { "\($0) is available, you have \(f.version)" } ?? f.version,
                          ok: f.update == nil, fix: f.update == nil ? nil : .openRelease),
            SettingsCheck(id: "ai", title: "AI ready", detail: f.aiDetail, ok: f.aiReady, fix: .page(.models)),
        ]
    }

    /// The ring's title and the sentence under it. Without the collector nothing is watched, so that is never Ready.
    static func headline(_ checks: [SettingsCheck]) -> (title: String, sentence: String) {
        let open = checks.filter { !$0.ok }
        if checks.first(where: { $0.id == "collector" })?.ok == false {
            return ("Not protected", "The collector isn't running, so nothing on this Mac is watched.")
        }
        switch open.count {
        case 0: return ("Ready", "Everything Hostwatch needs is in place.")
        case 1: return ("Ready", "One thing needs you: \(open[0].title). \(open[0].detail).")
        default: return ("Ready", "\(open.count) things need you, listed below.")
        }
    }
}
