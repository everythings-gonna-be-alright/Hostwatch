import Foundation
import Testing
@testable import Hostwatch

/// `curl testua.com` asked about "ec2-54-243-117-197.compute-1.amazonaws.com": a port 80 connection had no TLS name,
/// the lookup came from macOS's cache, so only reverse DNS named it, and Always Block offered to block amazonaws.com.
@Suite struct DestinationNames {
    static func request(_ head: String) -> [UInt8] { Array(head.utf8) }

    @Test func aPlainHTTPRequestNamesItsHost() {
        #expect(HTTPRequestHead.host(Self.request("GET / HTTP/1.1\r\nHost: testua.com\r\nUser-Agent: curl/8.7.1\r\nAccept: */*\r\n\r\n")) == "testua.com")
        #expect(HTTPRequestHead.host(Self.request("POST /x HTTP/1.1\r\nUser-Agent: a\r\nhost: API.Example.com:8080\r\n\r\n")) == "api.example.com")
        #expect(HTTPRequestHead.host(Self.request("HEAD / HTTP/1.0\r\nHost: example.org.\r\n\r\n")) == "example.org")
    }

    @Test func anythingElseNamesNothing() {
        #expect(HTTPRequestHead.host(Self.request("GET / HTTP/1.1\r\nHost: 54.243.117.197\r\n\r\n")) == nil)   // an address
        #expect(HTTPRequestHead.host(Self.request("GET / HTTP/1.1\r\nHost: [2606:4700::1]:80\r\n\r\n")) == nil)
        #expect(HTTPRequestHead.host(Self.request("GET / HTTP/1.1\r\nX: y\r\n\r\nHost: late.example.com\r\n")) == nil)  // in the body
        #expect(HTTPRequestHead.host(Self.request("SSH-2.0-OpenSSH_9.6\r\n")) == nil)
        #expect(HTTPRequestHead.host(Self.request("GET / HTTP/2\r\nHost: x.example.com\r\n\r\n")) == nil)
        #expect(HTTPRequestHead.host(Self.request("GET / HTTP/1.1\r\nHost: bad host.com\r\n\r\n")) == nil)
        #expect(HTTPRequestHead.host([0x16, 0x03, 0x01, 0x00]) == nil)                                       // TLS
    }

    @MainActor @Test func reverseDNSNeverDecidesAFirewallDestination() throws {
        let ptr = event(.net, pid: 7, proc: "/usr/bin/curl", target: "54.243.117.197:80", extra: "TCP",
                        host: "ec2-54-243-117-197.compute-1.amazonaws.com", hostSource: "ptr")
        let facts = try #require(FirewallMonitor.facts(ptr))
        #expect(facts.host.isEmpty && FirewallMonitor.destination(of: facts) == "54.243.117.197")
        let asked = event(.net, pid: 7, proc: "/usr/bin/curl", target: "54.243.117.197:80", extra: "TCP",
                          host: "testua.com", hostSource: "dns")
        #expect(FirewallMonitor.facts(asked).flatMap(FirewallMonitor.destination(of:)) == "testua.com")
    }

    @Test func curlsPatternNamesTheAddressNotTheProvider() {
        let ptr = event(.net, pid: 7, proc: "/usr/bin/curl", target: "54.243.117.197:80", extra: "TCP",
                        host: "ec2-54-243-117-197.compute-1.amazonaws.com", hostSource: "ptr")
        #expect(SignatureBuilder.signature(for: ptr).pattern == "TCP 54.243.117.197:80")
        let asked = event(.net, pid: 7, proc: "/usr/bin/curl", target: "54.243.117.197:80", extra: "TCP",
                          host: "testua.com", hostSource: "dns")
        #expect(SignatureBuilder.signature(for: asked).pattern == "TCP testua.com:80")
    }

    @MainActor @Test func theQuestionNamesTheAddressWithTheServerAsAHint() {
        let p = FirewallPrompt(key: "k", event: event(.net, pid: 7, proc: "/usr/bin/curl", target: "54.243.117.197:80", extra: "TCP",
                                                      host: "ec2-54-243-117-197.compute-1.amazonaws.com", hostSource: "ptr"),
                               reason: "", since: Date())
        #expect(p.destination == "54.243.117.197")
    }
}
