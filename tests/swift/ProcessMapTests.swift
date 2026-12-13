import Foundation
import Testing
@testable import Hostwatch

/// The process map: built from a trace or a Watch Closely recording, explained in plain words.
@Suite struct ProcessMapTests {
    private func trace(children: Int = 0, cpu: [Double] = [2, 3], memory: Double = 50e6, files: Int = 10, connections: Int = 0) -> [String: Any] {
        let now = Date()
        func stamp(_ d: Date) -> String { d.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true)) }
        return [
            "process": ["pid": 42, "name": "node", "path": "/opt/homebrew/bin/node", "started": stamp(now.addingTimeInterval(-600)),
                        "running": true, "cpu_seconds": 30.0, "peak_memory_bytes": memory],
            "ancestors": [["pid": 40, "name": "zsh"], ["pid": 1, "name": "launchd"]],
            "child_count": children,
            "children": (0..<min(children, 30)).map { i in ["pid": 100 + i, "name": i % 3 == 0 ? "git" : "swift-frontend", "depth": 1] },
            "usage": cpu.enumerated().map { ["time": stamp(now.addingTimeInterval(Double($0.offset * 60 - 300))), "cpu_percent": $0.element, "memory_bytes": memory] },
            "file_opens": files, "folders": [["name": AppPaths.userHome + "/Library/Caches/x", "count": 7], ["name": "/tmp", "count": 3]],
            "connections": connections, "hosts": connections > 0 ? [["name": "registry.npmjs.org", "count": connections]] : [],
        ]
    }

    @Test func aTraceBecomesAMapWithItsArms() throws {
        let map = try #require(ProcessMap(trace: trace(children: 12, files: 10, connections: 4)))
        #expect(map.name == "node" && map.pid == 42 && map.ancestors == ["zsh", "launchd"])
        #expect(map.branches.map(\.kind) == [.started, .files, .network])
        #expect(map.branch(.started)?.items.first == ProcessMap.Item(name: "swift-frontend", count: 8))
        #expect(map.branch(.files)?.items.map(\.name) == ["Caches", "Temporary files"])
        #expect(map.summary == "node runs JavaScript programs.")
    }

    @Test func cpuIsExplainedByWhatItDid() throws {
        let quiet = try #require(ProcessMap(trace: trace(cpu: [1, 2])))
        #expect(quiet.cpuWhy?.hasPrefix("It barely uses the CPU") == true)
        let busy = try #require(ProcessMap(trace: trace(children: 12, cpu: [80, 140])))
        #expect(busy.cpuWhy?.contains("programs it started, mostly swift-frontend, which compiles Swift code") == true)
        let net = try #require(ProcessMap(trace: trace(cpu: [40, 60], files: 2, connections: 900)))
        #expect(net.cpuWhy?.contains("900 connections, mostly to registry.npmjs.org") == true)
        let big = try #require(ProcessMap(trace: trace(memory: 2.5e9)))
        #expect(big.memoryWhy?.hasPrefix("It holds a lot of memory") == true)
    }

    @Test func aRecordingBecomesAMapAndFlagsChangesToTheMac() {
        var p = BehaviorProfile(pid: 7, name: "installer", path: "/tmp/installer")
        p.processes = [.init(pid: 7, ppid: 1, path: "/tmp/installer"), .init(pid: 8, ppid: 7, path: "/bin/sh")]
        p.files = ["/tmp/a": .init(ops: ["write"], count: 3)]
        p.network = ["TCP cdn.example.com:443": 2]
        p.persistence = ["login item: ~/Library/LaunchAgents/x.plist": 1]
        let map = ProcessMap(profile: p, usage: [.init(date: Date(), cpu: 12, memory: 3e7)], ancestors: ["launchd"])
        #expect(map.branches.map(\.kind) == [.started, .files, .network, .system])
        #expect(map.branch(.network)?.items.first?.name == "cdn.example.com")
        #expect(map.branch(.system)?.attention == true && map.notes.count == 1)
    }

    @Test func placesAndHostsReadAsPeopleSayThem() {
        #expect(ProcessMap.area(AppPaths.userHome + "/Documents/notes") == "Documents")
        #expect(ProcessMap.area("/private/var/folders/xy/T") == "Temporary files")
        #expect(ProcessMap.area(AppPaths.userHome + "/.ssh") == "~/.ssh")
        #expect(ProcessMap.host("TCP api.example.com:443") == "api.example.com")
        #expect(ProcessMap.host("UDP [2001:db8::1]:53") == "2001:db8::1")
    }

    @Test func aKnownNameOnlyExplainsItNeverVouches() {
        #expect(ProcessPurpose.of(name: "mds_stores", path: "")?.does == "indexes your files for Spotlight search")
        #expect(ProcessPurpose.of(name: "Google Chrome Helper (Renderer)", path: "")?.memory != nil)
        #expect(ProcessPurpose.of(name: "x", path: "/Applications/Slack.app/Contents/MacOS/x")?.does == "is part of Slack")
        #expect(ProcessPurpose.of(name: "zzz-unknown", path: "/tmp/zzz")?.does == nil)
    }
}
