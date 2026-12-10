import Foundation
import Testing
@testable import Hostwatch

/// A list that couldn't be updated is a story and a notification, once per failure, and not while the Mac is offline
/// with a recent copy.
@MainActor @Suite struct ListFailures {
    let now = Date(timeIntervalSince1970: 2_000_000)

    @Test func aFailureIsNewsOnce() {
        #expect(ListFailure.isNews(offline: false, reported: false, updated: now.addingTimeInterval(-3600), now: now))
        #expect(!ListFailure.isNews(offline: false, reported: true, updated: now.addingTimeInterval(-3600), now: now))
        #expect(ListFailure.isNews(offline: false, reported: false, updated: nil, now: now))
    }

    @Test func offlineIsNewsOnlyOnceTheCopyIsOld() {
        #expect(!ListFailure.isNews(offline: true, reported: false, updated: now.addingTimeInterval(-86400), now: now))
        #expect(ListFailure.isNews(offline: true, reported: false, updated: now.addingTimeInterval(-4 * 86400), now: now))
        #expect(!ListFailure.isNews(offline: true, reported: false, updated: nil, now: now))
    }

    @Test func aHostThatDoesntResolveIsNotOffline() {
        #expect(ListFailure.isOffline(URLError(.notConnectedToInternet)))
        #expect(!ListFailure.isOffline(URLError(.cannotFindHost)))                    // the list's domain may be gone
        #expect(!ListFailure.isOffline(ThreatIntel.ThreatError.rejected("too small")))
    }

    @Test func theNoticeSaysDetectionGoesOn() {
        let n = ListFailure.notice(list: "ThreatFox", why: "Rejected: too small", updated: now.addingTimeInterval(-2 * 86400))
        #expect(n.title == "ThreatFox couldn't be updated")
        #expect(n.body.contains("Rejected: too small"))
        #expect(n.body.contains("days ago"))
        #expect(!n.body.contains(";"))
    }

    @Test func aFailedDownloadReachesTheHook() async throws {
        _ = TestEnv.ready
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-list-fail-\(UUID().uuidString)")
        let defaults = scratchDefaults("hw-list-fail")
        defaults.set(false, forKey: "threatVulnsEnabled")
        defaults.set(false, forKey: "threatIntelEnabled")
        let intel = ThreatIntel(directory: dir, defaults: defaults)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FailingDownload.self]
        intel.session = URLSession(configuration: config)
        var results: [(ThreatIntel.Feed, Bool)] = []
        intel.onFeedResult = { feed, error, _ in results.append((feed, error != nil)) }
        intel.enabled = true
        await intel.update()
        #expect(results.contains { $0.0 == .hagezi && $0.1 })
        #expect(results.contains { $0.0 == .feodo && $0.1 })
        #expect(intel.states[ThreatIntel.Feed.feodo.rawValue]?.error != nil)
    }

    @Test func theStoryNamesTheListAndItsHost() {
        let stories = StoryEngine(persistent: false)
        #expect(stories.raise(.listUpdateFailed, origin: "Feodo Tracker", note: "couldn't be updated: offline",
                              target: ThreatIntel.Feed.feodo.host))
        let story = try? #require(stories.stories.first)
        #expect(story?.summary == "List update failed")
        #expect(story?.steps.first?.event.target == "feodotracker.abuse.ch")
    }

    @Test func theNotificationFollowsTheSwitch() {
        let alerts = CriticalAlerts(defaults: scratchDefaults("hw-list-alerts"))
        var posted: [String] = []
        alerts.postAny = { id, _, _ in posted.append(id) }
        alerts.listAlert(id: "ThreatFox", title: "t", body: "b")
        alerts.choices.on.remove(.lists)
        alerts.listAlert(id: "Feodo Tracker", title: "t", body: "b")
        #expect(posted == [CriticalAlerts.listPrefix + "ThreatFox"])
        #expect(alerts.active.isEmpty)                                   // no red dot: detection goes on with the old copy
    }
}

/// Every request fails as if the list's host were gone. URLProtocol is driven by URLSession on its own queue, and this
/// one keeps no state.
final class FailingDownload: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost)) }
    override func stopLoading() {}
}
