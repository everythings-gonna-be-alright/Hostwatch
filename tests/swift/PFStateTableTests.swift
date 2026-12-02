import Foundation
import Testing
@testable import Hostwatch

/// pf's state table is read once for every flow waiting at that moment, not once per UDP flow.
@Suite struct PFStateTableTests {
    static let sample = """
    ALL udp 127.0.0.1:46110 <- 1.1.1.1:53 <- 192.168.1.50:57916       MULTIPLE:SINGLE
    ALL tcp 127.0.0.1:46110 <- 17.253.144.10:443 <- 192.168.1.50:50001       ESTABLISHED:ESTABLISHED
    ALL udp ::1[46110] <- 2606:4700::1[443] <- 2a02:1:2::5[61000]       MULTIPLE:MULTIPLE
    ALL udp 192.168.1.50:5353 -> 224.0.0.251:5353       MULTIPLE:NO_TRAFFIC
    """

    @Test func parsesClientsToDestinations() {
        let t = PFRedirect.parseStates(Self.sample)
        #expect(t.count == 3)
        #expect(t[PFRedirect.stateKey(tcp: false, client: IPEndpoint("192.168.1.50", port: 57916)!)]?.description == "1.1.1.1:53")
        #expect(t[PFRedirect.stateKey(tcp: true, client: IPEndpoint("192.168.1.50", port: 50001)!)]?.description == "17.253.144.10:443")
        #expect(t[PFRedirect.stateKey(tcp: false, client: IPEndpoint("2a02:1:2::5", port: 61000)!)] == IPEndpoint("2606:4700::1", port: 443))
        #expect(t[PFRedirect.stateKey(tcp: true, client: IPEndpoint("192.168.1.50", port: 57916)!)] == nil)   // UDP, not TCP
    }

    @Test func aReusedPortKeepsTheFirstEntry() {
        let t = PFRedirect.parseStates(Self.sample + "\nALL udp 127.0.0.1:46110 <- 8.8.8.8:53 <- 192.168.1.50:57916       MULTIPLE:SINGLE")
        #expect(t[PFRedirect.stateKey(tcp: false, client: IPEndpoint("192.168.1.50", port: 57916)!)]?.description == "1.1.1.1:53")
    }

    @Test func manyFlowsAtOnceShareAFewReads() {
        let calls = Calls(), found = Calls()
        let table = PFRedirect.StateTable { calls.add(); usleep(50_000); return Self.sample }
        let client = IPEndpoint("192.168.1.50", port: 57916)!
        let group = DispatchGroup()
        for _ in 0..<40 {                       // a thread per flow, as the relay does
            group.enter()
            Thread.detachNewThread { if table.lookup(tcp: false, client: client) != nil { found.add() }; group.leave() }
        }
        group.wait()
        #expect(found.count == 40)
        #expect(table.reads <= 3 && calls.count == table.reads, "\(table.reads) reads")
    }

    @Test func aLaterFlowGetsAFreshRead() {
        let calls = Calls()
        let table = PFRedirect.StateTable { calls.add(); return Self.sample }
        let client = IPEndpoint("192.168.1.50", port: 57916)!
        _ = table.lookup(tcp: false, client: client)
        _ = table.lookup(tcp: false, client: client)
        #expect(table.reads == 2)          // a read that began before a flow arrived can't know it
    }

    final class Calls: @unchecked Sendable {     // only touched under its lock
        private let lock = NSLock()
        private var n = 0
        func add() { lock.lock(); n += 1; lock.unlock() }
        var count: Int { lock.lock(); defer { lock.unlock() }; return n }
    }
}
