import Foundation
import Testing
@testable import Hostwatch

/// Ask AI about who tried to reach this Mac: the map's tries become evidence in a process's shape.
@Suite @MainActor struct IncomingEvidenceTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let routes = NetRoutes(gateway: "192.168.1.1", iface: "en0", subnets: ["192.168.1.0/24"])
    let router = NetNeighbor(mac: "cc:2d:e0:c5:1a:05", ips: ["192.168.1.1"], iface: "en0")
    let stranger = NetNeighbor(mac: "3a:5f:00:00:00:9c", ips: ["192.168.1.23"], iface: "en0")
    let python = NetListener(pid: 7, name: "Python", proc: "/usr/bin/python3", port: 8000, scope: .all)

    private func store() -> NetworkMapStore {
        let store = NetworkMapStore(fileURL: nil)
        store.apply(NetMapMessage(listeners: [python], neighbors: [router], routes: routes, inbound: []), now: now)
        let tries = (1...11).map { NetInbound(remote: "192.168.1.23", port: 1000 + $0, count: 1, listening: false) }
            + [NetInbound(remote: "192.168.1.23", port: 8000, count: 2, listening: true, name: "Python"),
               NetInbound(remote: "198.51.100.77", port: 22, count: 6, listening: false)]
        store.apply(NetMapMessage(listeners: [python], neighbors: [router, stranger], routes: routes, inbound: tries),
                    now: now.addingTimeInterval(10))
        return store
    }

    @Test func snapshotKeepsOneAddressWithItsDeviceAndListeners() {
        let s = store().incoming("192.168.1.23")
        #expect(s.onYourNetwork && s.device?.mac == stranger.mac)
        #expect(s.ports.count == 12 && s.total == 13 && s.isScan)
        #expect(s.ports.first { $0.port == 8000 }?.reached == true)
        #expect(s.listeners.map(\.path) == ["/usr/bin/python3"])
    }

    @Test func evidenceHasTheProcessShape() {
        var s = store().incoming("192.168.1.23")
        s.threatList = ["ThreatFox: botnet scanner"]
        let text = IncomingEvidence.gather(s) { _ in "23.1.168.192.in-addr.arpa not found" }
        for heading in ["## Incoming tries", "## Hostwatch signals", "## Device (local network)", "## Ports tried",
                        "## Programs listening on the tried ports", "## Reverse DNS for 192.168.1.23"] {
            #expect(text.contains(heading), "missing \(heading)")
        }
        #expect(text.contains("- ON A THREAT LIST: ThreatFox: botnet scanner"))
        #expect(text.contains("- port scan: 12 ports tried"))
        #expect(text.contains("- reached a program: Python on port 8000"))
        #expect(!text.contains("198.51.100.77"))
    }

    @Test func internetAddressHasNoDevice() {
        let s = store().incoming("198.51.100.77")
        #expect(!s.onYourNetwork && s.device == nil && !s.isScan)
        let text = IncomingEvidence.gather(s) { _ in "" }
        #expect(text.contains("from: the internet") && !text.contains("## Device"))
        #expect(IncomingEvidence.instructions.contains("RISK:"))
    }
}
