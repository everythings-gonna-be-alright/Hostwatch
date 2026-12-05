import Foundation

/// A threat list or a malicious-package list that couldn't be updated: a story and a notification, once per failure
/// (`ListFailure`). A list that updates again is forgotten, so its next failure is news again.
extension AppDelegate {
    private static let reportedKey = "reportedListFailures"

    func setUpListFailures() {
        intel.onFeedResult = { [weak self] feed, error, updated in
            self?.listResult(feed.title, host: feed.host, error: error, updated: updated)
        }
        packages.onListResult = { [weak self] eco, error, updated in
            self?.listResult("The \(eco.title) malicious-package list", host: PackageGuard.osvHost, error: error, updated: updated)
        }
        criticalAlerts.onOpenStories = { [weak self] in self?.openStories() }
    }

    private func listResult(_ list: String, host: String, error: Error?, updated: Date?) {
        var reported = Set(UserDefaults.standard.stringArray(forKey: Self.reportedKey) ?? [])
        defer { UserDefaults.standard.set(reported.sorted(), forKey: Self.reportedKey) }
        guard let error else { reported.remove(list); return }
        guard ListFailure.isNews(offline: ListFailure.isOffline(error), reported: reported.contains(list),
                                 updated: updated, now: Date()) else { return }
        reported.insert(list)
        let why = ThreatIntel.describe(error)
        let raised = stories.raise(.listUpdateFailed, origin: list, note: "couldn't be updated: \(why)", target: host)
        guard raised else { return }                          // you ignored this list's failures
        let notice = ListFailure.notice(list: list, why: why, updated: updated)
        criticalAlerts.listAlert(id: list, title: notice.title, body: notice.body)
    }
}
