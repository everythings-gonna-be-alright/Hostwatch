import Foundation
import Testing
@testable import Hostwatch

/// A connection the firewall stopped without asking says why and who decided, on the map, in the log and to the AI.
@MainActor @Suite struct WhyItIsBlocked {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func entry(source: String?, note: String? = nil) -> SignatureEntry {
        SignatureEntry(id: "net|helper|TCP internet:443", kind: .net, process: "Google Chrome Helper", pattern: "TCP internet:443", count: 9,
                       firstSeen: now, lastSeen: now, status: .suspicious, source: source, note: note, exampleName: "helper", examplePid: 1,
                       exampleProc: "/helper", exampleTarget: "1.2.3.4:443", exampleExtra: "TCP", exampleParent: "")
    }

    @Test func aPatternsStatusNamesWhoSetIt() {
        let d = FirewallDecision(verdict: .block, reason: "its pattern is marked Suspicious")
        let claude = FirewallBlame.words(d, entry: entry(source: "claude", note: "not clearly malicious"), status: .suspicious)
        #expect(claude.why == "AI (Claude) marked its pattern TCP internet:443 Suspicious: not clearly malicious")
        #expect(claude.by == .ai)
        let you = FirewallBlame.words(FirewallDecision(verdict: .block, reason: "its pattern is marked Suspicious", byYou: true),
                                      entry: entry(source: "you"), status: .suspicious)
        #expect(you.why.hasPrefix("You marked") && you.by == nil)
    }

    @Test func otherReasonsAreTheFirewallsOwn() {
        let high = FirewallBlame.words(FirewallDecision(verdict: .block, reason: "high-risk: raw address"), entry: nil, status: .unclassified)
        #expect(high.why == "High-risk: raw address" && high.by == .automatic)
    }

    @Test func eachConnectionIsLoggedOnceADay() {
        var memo = BlockLogMemo()
        let seen = [memo.first("curl → a:443", now: now), memo.first("curl → a:443", now: now.addingTimeInterval(60)),
                    memo.first("curl → b:443", now: now), memo.first("curl → a:443", now: now.addingTimeInterval(86_400))]
        #expect(seen == [true, false, true, true])
    }

    /// The map keeps the reason with the connection, the tile gets the newest, an unblock forgets it.
    @Test func theMapKeepsWhy() {
        let store = NetworkMapStore(fileURL: nil)
        let e = ActivityEvent(kind: .net, time: "", pid: 7, ppid: 1, name: "helper", proc: "/helper", target: "142.251.20.19:443",
                              extra: "TCP", parent: "", host: "mail.gmail.com", hostSource: "dns")
        let why = MapBlock(why: "AI (Claude) marked its pattern TCP internet:443 Suspicious", at: now, patternKey: "net|helper|TCP internet:443")
        store.observeOutgoing(e, blocked: true, why: why, now: now)
        let list = store.outgoingList(.hour, now: now)
        #expect(list.first?.block == why)
        let g = NetworkMapBuilder.build(.init(devices: [], routes: store.routes, outgoing: list, now: now))
        #expect(g.columns[3].flatMap(\.nodes).first { $0.ref == "gmail.com" }?.block == why)
        store.forgetBlocked { $0.group == "gmail.com" }
        #expect(store.outgoingList(.hour, now: now.addingTimeInterval(1)).first?.block == nil)
        store.observeOutgoing(e, blocked: false, now: now)                  // let through later: no reason left
        #expect(store.outgoingList(.hour, now: now.addingTimeInterval(2)).first?.block == nil)
    }
}
