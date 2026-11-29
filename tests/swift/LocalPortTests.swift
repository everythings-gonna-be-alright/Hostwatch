import Foundation
import Testing
@testable import Hostwatch

/// ADR 0026: a local connection to an ordinary port is one pattern per program, the ports intruders go for keep
/// their number, and a sweep from this Mac is a story.
@Suite struct LocalPortTests {
    @Test func ordinaryLocalPortsShareABucketNotableOnesDont() {
        #expect(SignatureBuilder.localPortBucket("1043") == "registered")
        #expect(SignatureBuilder.localPortBucket("8080") == "registered")
        #expect(SignatureBuilder.localPortBucket("5432") == "5432")          // a database
        #expect(SignatureBuilder.localPortBucket("5900") == "5900")          // screen sharing
        #expect(SignatureBuilder.localPortBucket("22") == "22")              // below the registered range
        #expect(SignatureBuilder.localPortBucket("50000") == "ephemeral")
    }

    @Test func onlyLocalNumberedPortsMayMove() {
        #expect(SignatureStore.isLocalPort("TCP lan:1043"))
        #expect(SignatureStore.isLocalPort("UDP loopback:5353"))
        #expect(!SignatureStore.isLocalPort("TCP internet:443"))
        #expect(!SignatureStore.isLocalPort("TCP lan:registered"))
        #expect(!SignatureStore.isLocalPort("TCP 104.16.*:8443"))
    }

    @Test func aSweepIsManyPortsOnOneDeviceOrManyDevices() {
        let now = Date()
        let ports = (0..<30).map { (host: "192.168.1.5", port: 1000 + $0, at: now) }
        #expect(NetworkMapPolicy.isSweep(ports, now: now)?.ports == 30)
        #expect(NetworkMapPolicy.isSweep(Array(ports.prefix(29)), now: now) == nil)
        let devices = (0..<30).map { (host: "192.168.1.\($0)", port: 445, at: now) }
        #expect(NetworkMapPolicy.isSweep(devices, now: now)?.hosts == 30)
        let old = ports.map { (host: $0.host, port: $0.port, at: now.addingTimeInterval(-120)) }
        #expect(NetworkMapPolicy.isSweep(old, now: now) == nil)            // older than a minute
    }
}
