import Foundation
import Testing
@testable import Hostwatch

/// The holds when the app can't answer (ADR 0029): Strict blocks what you haven't allowed, Ask lets it go on and
/// notes it, a protected file in Strict waits out the app's silence, and programs you allowed are settled by the
/// collector itself until their file changes.
@Suite(.serialized) struct HoldsWithoutTheApp {
    static let foo = "/Applications/Foo.app/Contents/MacOS/Foo"
    static let bar = "/opt/homebrew/bin/rclone"
    static let hostwatch = "/Applications/Hostwatch.app/Contents/MacOS/Hostwatch"

    static func config(_ launches: String, _ files: String, allow: [String] = [], block: [String] = []) -> [String: Any] {
        ["launches": launches, "files": files, "hostwatch": hostwatch,
         "groups": [["id": "ssh", "prefixes": ["/Users/me/.ssh"], "owners": ["ssh"]]],
         "programs": ["allow": allow, "block": block]]
    }

    func exec(_ path: String, args: String = "") -> HoldRequest {
        HoldRequest(what: .exec, path: path, pid: 900, ppid: 800, parent: "/opt/homebrew/bin/fish", args: args, uid: 501, seconds: 30)
    }

    func open(_ program: String, _ file: String) -> HoldRequest {
        HoldRequest(what: .open, path: program, pid: 901, ppid: 800, file: file, mode: "r", uid: 501, seconds: 30)
    }

    final class Rig: @unchecked Sendable {
        let g = AgentGuard()
        let client: AgentClient
        let lock = NSLock()
        var lines: [[String: Any]] = []
        var results: [String: [Bool]] = [:]
        var files: [String: FileStamp] = [:]

        init(_ config: [String: Any]) {
            var fds: [Int32] = [0, 0]
            socketpair(AF_UNIX, SOCK_STREAM, 0, &fds)
            client = AgentClient(fd: fds[0])
            client.uid = 501
            client.pid = 4242
            g.quick = 60
            g.alive = { _ in false }                                                   // the app's process is gone
            g.stamp = { [unowned self] p in self.lock.lock(); defer { self.lock.unlock() }; return self.files[p] }
            g.send = { [unowned self] _, ev in
                let obj = (try? JSONSerialization.jsonObject(with: ev.jsonLine())) as? [String: Any] ?? [:]
                self.lock.lock(); self.lines.append(obj); self.lock.unlock()
            }
            g.configure(config, from: client)
        }

        func hold(_ name: String, _ r: HoldRequest) {
            g.request(r) { [unowned self] allow in self.lock.lock(); self.results[name, default: []].append(allow); self.lock.unlock() }
        }
        func result(_ name: String) -> [Bool]? { lock.lock(); defer { lock.unlock() }; return results[name] }
        func last(_ kind: String) -> [String: Any]? {
            lock.lock(); defer { lock.unlock() }; return lines.last { $0["kind"] as? String == kind }
        }
        func kinds() -> [String] { lock.lock(); defer { lock.unlock() }; return lines.compactMap { $0["kind"] as? String } }
        func file(_ path: String, inode: UInt64) {
            var s = FileStamp("/")
            s.inode = inode
            lock.lock(); files[path] = s; lock.unlock()
        }
    }

    @Test func strictBlocksWhatYouHaveNotAllowedUntilTheAppIsBack() {
        let rig = Rig(Self.config("strict", "strict", allow: [Self.foo]))
        rig.hold("waiting", exec(Self.bar))
        #expect(rig.result("waiting") == nil && rig.kinds().last == "guard_ask")
        rig.g.clientGone(rig.client)                                                   // ended from outside
        #expect(rig.result("waiting") == [false] && rig.g.isAway && !rig.g.isDeciding)

        rig.hold("unknown", exec(Self.bar))
        rig.hold("system", exec("/usr/bin/sw_vers"))
        rig.hold("hostwatch", exec(Self.hostwatch))
        rig.hold("curl", exec("/usr/bin/curl", args: "curl evil.example"))
        rig.hold("key", open("/usr/bin/python3", "/Users/me/.ssh/id_ed25519"))
        rig.hold("ssh", open("/usr/bin/ssh", "/Users/me/.ssh/id_ed25519"))
        #expect(rig.result("unknown") == [false] && rig.result("curl") == [false] && rig.result("key") == [false])
        #expect(rig.result("system") == [true] && rig.result("hostwatch") == [true] && rig.result("ssh") == [true])

        // Back: what happened meanwhile, once.
        rig.g.configure(Self.config("strict", "strict"), from: rig.client)
        let away = rig.last("guard_away")
        #expect(away?["ended"] as? Bool == true && away?["blocked"] as? Int == 4 && away?["passed"] as? Int == 0)
        #expect((away?["items"] as? [[String: Any]])?.count == 4 && !rig.g.isAway && rig.g.isDeciding)
        rig.g.configure(Self.config("strict", "strict"), from: rig.client)
        #expect(rig.kinds().filter { $0 == "guard_away" }.count == 1)
    }

    @Test func askLetsItGoOnAndNotesItButYourBlocksStay() {
        let rig = Rig(Self.config("ask", "ask", block: [Self.bar]))
        rig.g.alive = { _ in true }                                                    // a dropped connection
        rig.g.clientGone(rig.client)
        rig.hold("unknown", exec(Self.foo))
        rig.hold("blocked", exec(Self.bar))
        rig.hold("key", open("/usr/bin/python3", "/Users/me/.ssh/id_ed25519"))
        #expect(rig.result("unknown") == [true] && rig.result("key") == [true] && rig.result("blocked") == [false])
        rig.g.configure(Self.config("ask", "ask", block: [Self.bar]), from: rig.client)
        let report = rig.last("guard_away").flatMap(AwayReport.init)
        #expect(report?.appEnded == false && report?.passed == 2 && report?.blocked == 1 && report?.items.count == 3)
        #expect(report?.items.first?.launch == true && report?.items.last?.file == "/Users/me/.ssh/id_ed25519")
    }

    @Test func withProtectionOffNothingStaysHeld() {
        let rig = Rig(Self.config("off", "watch"))
        rig.g.clientGone(rig.client)
        #expect(!rig.g.isAway)
        rig.hold("any", exec(Self.bar))
        #expect(rig.result("any") == [true])
    }

    @Test func aProtectedFileInStrictWaitsOutTheAppsSilence() {
        let rig = Rig(Self.config("strict", "strict"))
        rig.hold("key", open("/usr/bin/python3", "/Users/me/.ssh/id_ed25519"))
        let id = rig.last("guard_ask")?["id"] as? Int ?? 0
        rig.g.quiet(id)
        #expect(rig.result("key") == nil)                                              // not let go
        rig.g.answer(["id": id, "allow": true, "ttl": 0])
        #expect(rig.result("key") == [true])

        rig.hold("launch", exec(Self.bar))                                             // a launch still goes on
        rig.g.quiet(rig.last("guard_ask")?["id"] as? Int ?? 0)
        #expect(rig.result("launch") == [true] && rig.kinds().last == "guard_late")

        rig.hold("late", open("/usr/bin/python3", "/Users/me/.ssh/config"))
        let late = rig.last("guard_ask")?["id"] as? Int ?? 0
        rig.g.quiet(late)
        rig.g.expire(late)                                                             // nobody answered
        #expect(rig.result("late") == [false])
    }

    @Test func allowedProgramsAreSettledHereUntilTheirFileChanges() {
        let rig = Rig(Self.config("ask", "ask"))
        rig.file(Self.foo, inode: 7)
        rig.g.configure(Self.config("ask", "ask", allow: [Self.foo]), from: rig.client)
        rig.hold("first", exec(Self.foo))
        #expect(rig.result("first") == [true] && rig.last("guard_ask") == nil)

        rig.file(Self.foo, inode: 8)                                                   // swapped
        rig.g.configure(Self.config("ask", "ask", allow: [Self.foo]), from: rig.client)   // sent again: no new stamp
        rig.hold("swapped", exec(Self.foo))
        #expect(rig.result("swapped") == nil && rig.last("guard_ask") != nil)
        rig.g.answer(["id": rig.last("guard_ask")?["id"] as? Int ?? 0, "allow": true, "ttl": 0])   // the app allowed it
        let asks = rig.kinds().filter { $0 == "guard_ask" }.count
        rig.hold("after", exec(Self.foo))
        #expect(rig.result("after") == [true] && rig.kinds().filter { $0 == "guard_ask" }.count == asks)
    }

    @Test func configReadsModesAndPrograms() {
        let c = HoldConfig(Self.config("strict", "ask", allow: [Self.foo], block: [Self.bar]))
        #expect(c.launches && c.strictLaunches && c.files && !c.strictFiles)
        #expect(c.allowPrograms == [Self.foo] && c.blockPrograms == [Self.bar])
        let blocked = c.local(exec(Self.bar), userUID: 501, ours: { _ in false })
        #expect(blocked?.allow == false)
        #expect(c.local(exec(Self.foo), userUID: 501, ours: { _ in false }, unchanged: { _ in false }) == nil)
    }

    // MARK: What the app compiles and shows

    @Test func programsAreCompiledOnlyWhenEveryPatternAgrees() {
        typealias S = HoldPrograms.Seen
        let p = HoldPrograms.compile([
            S(target: Self.foo, status: .safe, risk: .normal), S(target: Self.foo, status: .unclassified, risk: .routine),
            S(target: "/Applications/Mixed.app/Contents/MacOS/Mixed", status: .safe, risk: .normal),
            S(target: "/Applications/Mixed.app/Contents/MacOS/Mixed", status: .unclassified, risk: .normal),
            S(target: Self.bar, status: .dangerous, risk: .normal),
            S(target: "/opt/homebrew/bin/python3.12", status: .safe, risk: .normal),     // runs anything
            S(target: "/usr/bin/sw_vers", status: .safe, risk: .routine),                 // macOS's own: settled anyway
            S(target: "/tmp/x/agent", status: .safe, risk: .normal),                      // a drop zone
            S(target: "/Applications/Odd.app/Contents/MacOS/Odd", status: .unclassified, risk: .high),
        ])
        #expect(p.allow == [Self.foo] && p.block == [Self.bar])
    }

    @Test func theReportBecomesANotificationAndLogLines() throws {
        var away = HoldAway(since: Date(timeIntervalSince1970: 1_000), appEnded: true)
        away.note(exec(Self.bar, args: "rclone copy"), allow: false, reason: "strict", at: Date(timeIntervalSince1970: 1_010))
        away.note(open("/usr/bin/python3", "/Users/me/.ssh/id_ed25519"), allow: true, reason: "ask", at: Date(timeIntervalSince1970: 1_020))
        let obj = try #require(JSONSerialization.jsonObject(with: away.line(until: Date(timeIntervalSince1970: 1_100)).jsonLine()) as? [String: Any])
        let report = try #require(AwayReport(obj))
        #expect(report.matters && report.appEnded && report.passed == 1 && report.blocked == 1)
        let n = report.notification
        #expect(n.title.contains("without you quitting") && n.body.contains("1 launch or file access") && n.body.contains("1 was blocked"))
        #expect(!n.body.contains(";"))
        let log = report.decisions
        #expect(log.count == 3 && log.allSatisfy { $0.by == .away })
        #expect(log[1].area == .launch && log[1].allow == false && log[1].subject == "rclone copy")
        #expect(log[2].area == .file && log[2].allow == true)
    }

    @Test func aCappedRingKeepsTheNewest() {
        var away = HoldAway(since: Date(), appEnded: false)
        for i in 0..<(HoldAway.capacity + 5) { away.note(exec("/x/\(i)"), allow: true, reason: "", at: Date()) }
        #expect(away.items.count == HoldAway.capacity && away.passed == HoldAway.capacity + 5)
        #expect(away.items.first?.path == "/x/5")
    }
}
