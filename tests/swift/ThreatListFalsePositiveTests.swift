import Foundation
import Testing
@testable import Hostwatch

/// A shop's page made Chrome fetch a script from an S3 bucket ThreatFox had listed for a while as "malware
/// distribution": a Dangerous story of Chrome's whole browsing, still Dangerous after ThreatFox withdrew it.
@MainActor @Suite struct ThreatListFalsePositives {
    static let chrome = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/158.0.8127.89/"
        + "Helpers/Google Chrome Helper (Aperitif).app/Contents/MacOS/Google Chrome Helper (Aperitif)"
    static let bucket = "capi-automation.s3.us-east-2.amazonaws.com"

    func hit(_ detail: String, source: ThreatIntel.Feed = .threatfox, program: String = chrome) -> ThreatHit {
        ThreatHit(date: Date(), kind: .domain, indicator: Self.bucket, source: source.title, detail: detail,
                  process: "p", path: program, pid: 1)
    }

    func visit(_ host: String, _ ip: String, pid: Int = 1433) -> ActivityEvent {
        ActivityEvent(kind: .net, time: "23:51:34", pid: pid, ppid: 1426, name: "Google Chrome Helper (Aperitif)",
                      proc: Self.chrome, target: "\(ip):443", extra: "TCP", parent: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                      host: host, hostSource: "dns")
    }

    @Test func aBrowserReachingADistributionHostIsASign() {
        let payload = hit("Unknown malware indicator that identifies a malware distribution server (payload delivery), reported 13 Nov 2026")
        #expect(payload.confident && !payload.confident(for: Self.chrome))
        #expect(payload.confident(for: "/usr/bin/curl"))                                  // a program fetching it: proof
        let c2 = hit("AsyncRAT command server, reported 1 Nov 2026")
        #expect(c2.confident(for: Self.chrome))                                          // a browser to a command server: proof
        #expect(!hit("malware or phishing domain", source: .hagezi).confident(for: "/usr/bin/curl"))
    }

    @Test func aPageLoadingAListedScriptIsNoStory() {
        let engine = StoryEngine(persistent: false)
        engine.liveLookups = false
        let payload = hit("Unknown malware indicator that identifies a malware distribution server (payload delivery), reported 13 Nov 2026")
        for (i, (host, ip)) in [("api-v2.soundcloud.com", "65.9.130.26"), ("setapp.com", "172.64.147.252"),
                                ("store.setapp.com", "104.18.36.213")].enumerated() {
            _ = engine.ingest(visit(host, ip), decidedSafe: false, at: Date(timeIntervalSince1970: 1_800_000_000 + Double(i)))
        }
        var listed = visit(Self.bucket, "3.5.92.36")
        listed.knownBad = payload.summary
        listed.listedOnly = !payload.confident(for: listed.proc)
        let stages = engine.ingest(listed, decidedSafe: false, at: Date(timeIntervalSince1970: 1_800_000_010))
        #expect(stages.contains { $0.0 == .listed } && !stages.contains { $0.0 == .knownBad })
        #expect(engine.stories.isEmpty)
    }

    @Test func aWithdrawnListingIsMarkedAndNoLongerProof() throws {
        let engine = StoryEngine(persistent: false)
        engine.liveLookups = false
        var bad = visit(Self.bucket, "3.5.92.36")
        bad.knownBad = "ThreatFox: Unknown malware indicator (payload delivery)"
        _ = engine.ingest(bad, decidedSafe: false, at: Date(timeIntervalSince1970: 1_800_000_000))
        let story = try #require(engine.stories.first)
        #expect(story.severity == .dangerous && StoryEvidence.standsAlone(story.steps))

        engine.markDelisted { _ in nil }                                    // the lists aren't loaded: nothing said
        #expect(engine.stories[0].steps.allSatisfy { $0.delisted == nil })
        engine.markDelisted { _ in true }                                   // still listed
        #expect(engine.stories[0].steps.allSatisfy { $0.delisted == nil })

        engine.markDelisted { $0 == Self.bucket ? false : nil }
        let after = engine.stories[0]
        #expect(after.steps.contains { $0.stage == .knownBad && $0.delisted != nil })
        #expect(!StoryEvidence.standsAlone(after.steps))
        #expect(after.severity == .dangerous)                               // risk never goes down by itself: you dismiss it
        #expect(StoryEngine.evidence(for: after).contains("[the list no longer names it]"))
    }
}
