import Foundation

/// A list that couldn't be updated (a threat list, a malicious-package list): when that is news. Detection quietly
/// runs on an old copy until someone notices, so a failure is a story and a notification. Once per failure: the
/// lists are retried every hour, and a list down for a day would otherwise say so 24 times.
enum ListFailure {
    /// Offline is expected on a laptop and fixes itself: news only once the copy is this old.
    static let staleAfter: TimeInterval = 3 * 24 * 3600

    /// Whether to report now. `reported`: this failure was told already. `updated`: the last good download.
    static func isNews(offline: Bool, reported: Bool, updated: Date?, now: Date) -> Bool {
        guard !reported else { return false }
        guard offline else { return true }
        return updated.map { now.timeIntervalSince($0) > staleAfter } ?? false
    }

    /// The Mac has no network. A host that doesn't resolve isn't this: a list's domain taken down is news.
    static func isOffline(_ error: Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff].contains(code)
    }

    /// The notification: what failed, why, and that detection goes on with the last copy.
    static func notice(list: String, why: String, updated: Date?) -> (title: String, body: String) {
        let copy = updated.map { "the copy from \(StoryEngine.ago($0))" } ?? "no copy of it yet"
        return ("\(list) couldn't be updated",
                "\(why). Hostwatch checks with \(copy) and tries again every hour.")
    }
}
