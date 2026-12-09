import Foundation
import Testing
@testable import Hostwatch

/// Settings ▸ Notifications: one switch per kind and one for all, and what you chose before is kept.
@MainActor @Suite struct NotificationSwitches {
    private func alerts(_ posted: @escaping (String) -> Void) -> CriticalAlerts {
        let a = CriticalAlerts(defaults: scratchDefaults("hw-notification-kinds"))
        a.post = { p, _, _ in posted(p.rawValue) }
        a.remove = { _ in }
        a.postAny = { id, _, _ in posted(id) }
        a.postSilent = { id, _, _ in posted(id) }
        return a
    }

    /// Sends one notification of a kind.
    private func send(_ kind: NotificationKind, _ a: CriticalAlerts) {
        switch kind {
        case .stories:
            let engine = StoryEngine(persistent: false)
            engine.onFired = { a.storyAlert($0) }
            engine.raise(.packageSign, origin: "x", note: "n", target: "t")
        case .scans: a.networkAlert(NetworkNotice.about(.portScan(remote: "192.168.1.5", device: "TV", ports: 12)), story: UUID())
        case .ports: a.portsOpened([NetListener(pid: 1, name: "node", proc: "/opt/homebrew/bin/node", port: 3000, scope: .all)])
        case .packages: a.packageAlert(id: "p", title: "t", body: "b")
        case .protection: a.filterStopped(why: "")
        case .lists: a.listAlert(id: "l", title: "t", body: "b")
        }
    }

    @Test(arguments: NotificationKind.allCases) func eachSwitchTurnsOffItsOwnKindOnly(_ kind: NotificationKind) {
        var posted = 0
        let a = alerts { _ in posted += 1 }
        a.choices.on.remove(kind)
        send(kind, a)
        #expect(posted == 0)
        for other in NotificationKind.allCases where other != kind { send(other, a) }
        #expect(posted == NotificationKind.allCases.count - 1)
    }

    @Test func theMasterSwitchSilencesAllAndKeepsTheRest() {
        var posted = 0
        let a = alerts { _ in posted += 1 }
        a.choices.on.remove(.lists)
        a.choices.allowed = false
        NotificationKind.allCases.forEach { send($0, a) }
        #expect(posted == 0)
        #expect(a.active == [.filterStopped])                            // the red dot isn't a notification
        a.choices.allowed = true
        #expect(!a.choices.sends(.lists) && a.choices.sends(.ports))
    }

    @Test func choicesAreSavedAndOldOnesKept() {
        let d = scratchDefaults("hw-notification-saved")
        #expect(NotificationChoices(d).on.count == NotificationKind.allCases.count)          // all on by default
        d.set(false, forKey: "criticalNotifications")
        d.set(false, forKey: "storyNotifications")
        var c = NotificationChoices(d)
        // Failed lists followed the protection switch until they had their own.
        #expect(c.on == [.scans, .ports, .packages])
        c.on.insert(.protection)
        c.save(d)
        #expect(NotificationChoices(d) == c && !c.on.contains(.lists))
    }
}

/// A port other devices can reach is news once per program and port.
@Suite struct PortWatching {
    let now = Date(timeIntervalSince1970: 1_000_000)
    let node = "/opt/homebrew/bin/node"
    func l(_ proc: String, _ port: Int, _ scope: NetListener.Scope = .all) -> NetListener {
        NetListener(pid: 1, name: (proc as NSString).lastPathComponent, proc: proc, port: port, scope: scope)
    }

    @Test func theFirstReportIsThisMacAsItWas() {
        var w = PortWatch()
        #expect(w.report([], now: now).isEmpty && w.known == nil)        // a failed look teaches nothing
        #expect(w.report([l(node, 3000)], now: now).isEmpty)
        #expect(w.report([l(node, 3000), l(node, 8080)], now: now + 10).map(\.port) == [8080])
        #expect(w.report([l(node, 3000), l(node, 8080)], now: now + 20).isEmpty)
        #expect(w.report([l("/bin/zsh", 1, .local)], now: now + 30).isEmpty)
        #expect(w.report([l(node, 8080)], now: now + 40).isEmpty)        // closed and opened again
        var restarted = PortWatch(known: w.known)
        #expect(restarted.report([l(node, 8080), l("/tmp/x/evil", 8080)], now: now + 50).map(\.proc) == ["/tmp/x/evil"])
        #expect(w.report([l(node, 8080)], now: now + 100 * 86_400).count == 1)               // months later: news again
    }

    @Test func onlyWhatOthersCanReachCounts() {
        #expect(!PortWatch.counts(l(node, 3000, .local)))
        #expect(PortWatch.counts(l(node, 3000, .network)) && PortWatch.counts(l(node, 3000)))
        #expect(PortWatch.counts(l("/sbin/launchd", 22)))                                    // Remote Login turned on
        #expect(!PortWatch.counts(l("/usr/libexec/rapportd", 50_123)))                       // Handoff's port of the day
        #expect(PortWatch.counts(l("/tmp/x/evil", 50_123)))
    }

    @Test func aProgramIsTheSameAcrossBuildsAndDynamicPorts() {
        #expect(PortWatch.key(l(node, 50_001)) == PortWatch.key(l(node, 60_001)))
        #expect(PortWatch.key(l(node, 3000)) != PortWatch.key(l(node, 3001)))
        #expect(PortWatch.key(l("/private/var/folders/ab/cd/T/go-build1/exe/api", 8080))
                == PortWatch.key(l("/private/var/folders/ab/cd/T/go-build2/exe/api", 8080)))
    }

    @Test func theNoticesSayWhoAndWhat() throws {
        let one = try #require(NetworkNotice.opened([l("/sbin/launchd", 22)]).first?.notice)
        #expect(one.title == "Port 22 (SSH) is open to your network" && one.body.hasPrefix("launchd, part of macOS, started listening."))
        let many = NetworkNotice.opened([l(node, 3002), l(node, 3000), l("/tmp/x/evil", 4444)])
        #expect(many.count == 2)
        #expect(many.contains { $0.notice.title == "node opened 2 ports to your network" && $0.notice.body.hasPrefix("Ports 3000, 3002.") })
        let scan = NetworkNotice.about(.portScan(remote: "192.168.1.5", device: "TV", ports: 12))
        #expect(scan.kind == .scans && scan.body == "TV (192.168.1.5) tried 12 ports within a minute.")
        // A program here scanning others is a story about that program, not someone reaching for this Mac.
        #expect(NetworkNotice.about(.sweep(program: "nmap", path: "/x/nmap", host: "192.168.1.5", hosts: 40, ports: 1)).kind == .stories)
    }

    @MainActor @Test func theMapReportsANewPortAndRemembersIt() throws {
        _ = TestEnv.ready
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ports-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        func report(_ store: NetworkMapStore, _ ports: [Int]) {
            store.apply(NetMapMessage(listeners: ports.map { l(node, $0) }, neighbors: [], routes: NetRoutes(), inbound: []))
        }
        let store = NetworkMapStore(fileURL: url)
        var opened: [Int] = []
        store.onOpened = { opened += $0.map(\.port) }
        report(store, [3000])
        report(store, [3000, 8000])
        #expect(opened == [8000])
        store.save(sync: true)
        let again = NetworkMapStore(fileURL: url)
        again.onOpened = { opened += $0.map(\.port) }
        report(again, [3000, 8000, 9000])
        #expect(opened == [8000, 9000])
    }
}
