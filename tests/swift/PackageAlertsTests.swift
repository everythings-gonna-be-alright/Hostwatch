import Foundation
import Testing
@testable import Hostwatch

/// Notifications for compromised packages: a malicious version installed in a project, and a compromised release of
/// a package your projects use while the versions you have are clean (don't update to it).
@MainActor @Suite struct PackageAlerts {
    func scratch() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-pkg-alerts-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func ref(_ name: String, _ version: String) -> PackageRef { PackageRef(ecosystem: .npm, name: name, version: version) }

    /// A project with a package-lock that has these packages.
    func project(_ dir: URL, _ name: String, _ packages: [String: String]) throws -> String {
        let folder = dir.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let body = packages.map { "\"node_modules/\($0.key)\":{\"version\":\"\($0.value)\"}" }.joined(separator: ",")
        let lock = folder.appendingPathComponent("package-lock.json")
        try Data("{\"packages\":{\(body)}}".utf8).write(to: lock)
        return lock.path
    }

    @Test func listedVersionsReadPlainly() {
        #expect(MalwareRecord(id: "M", versions: ["5.6.1"]).summary == "5.6.1")
        #expect(MalwareRecord(id: "M", versions: ["1.0.2", "1.0.10", "1.0.1"]).summary == "1.0.1, 1.0.2 and 1.0.10")
        #expect(MalwareRecord(id: "M", ranges: [.init(introduced: "2.0.0", fixed: "2.0.3")]).summary == "from 2.0.0 up to 2.0.3")
        #expect(!MalwareRecord(id: "M", versions: ["1", "2"]).summary.contains(";"))
        let parsed = MalwareRecord.parse(line: "chalk\tMAL-9\t=5.6.1,5.6.2", ecosystem: .npm)
        #expect(parsed?.key == ref("chalk", "").key && parsed?.record.covers("5.6.2") == true && parsed?.record.covers("5.3.0") == false)
    }

    /// A clean version you have is a watch, with every project that uses it. A covered one is a finding, not both.
    @Test func usedButNotAffectedIsAWatch() {
        let fresh = ["\(ref("chalk", "").key)": [MalwareRecord(id: "MAL-1", versions: ["5.6.1"])],
                     "\(ref("left-pad", "").key)": [MalwareRecord(id: "MAL-2", versions: ["1.3.1"])]]
        let watches = PackageScan.watches(fresh: fresh, byLockfile: [
            "/code/shop/package-lock.json": [ref("chalk", "5.3.0"), ref("left-pad", "1.3.1")],
            "/code/api/package-lock.json": [ref("chalk", "5.4.0")],
        ])
        #expect(watches.count == 1)                                          // left-pad 1.3.1 is installed: a finding
        let w = watches[0]
        #expect(w.name == "chalk" && w.malwareID == "MAL-1" && w.listed == "5.6.1")
        #expect(w.installed == ["5.3.0", "5.4.0"] && w.projects == ["api", "shop"])
        // Every version listed: whatever you have is covered, so it is a finding, never a watch.
        #expect(PackageScan.watches(fresh: ["\(ref("evil", "").key)": [MalwareRecord(id: "M", allVersions: true)]],
                                    byLockfile: ["/x/package-lock.json": [ref("evil", "1.0.0")]]).isEmpty)
    }

    /// After a list update, the full scan notifies once, keeps it across launches, and a dismissed one stays away.
    @Test func aListUpdateNotifiesOnceAndDismissedStaysAway() async throws {
        _ = TestEnv.ready
        let dir = scratch()
        let defaults = UserDefaults(suiteName: "hw-pkg-alerts-\(UUID().uuidString)")!
        let g = PackageGuard(directory: dir, defaults: defaults)
        #expect(g.notifies)                                                   // on by default
        g.seed([try project(dir, "shop", ["chalk": "5.3.0", "ok": "1.0.0"])])
        var told: [PackageWatch] = []
        g.onWatch = { told.append($0) }

        await g.scan(all: true)
        #expect(told.isEmpty)                                                 // nothing newly listed: quiet
        g.noteFreshlyListed(["chalk\tMAL-7\t=5.6.1"], ecosystem: .npm)
        await g.scan(all: false)
        #expect(told.isEmpty)                                                 // waits for a full scan, which sees every project
        await g.scan(all: true)
        #expect(told.map(\.name) == ["chalk"] && g.watches.count == 1)
        g.noteFreshlyListed(["chalk\tMAL-7\t=5.6.1"], ecosystem: .npm)       // the same record changed again
        await g.scan(all: true)
        #expect(told.count == 1)                                              // not told twice

        g.save()
        let again = PackageGuard(directory: dir, defaults: defaults)
        #expect(again.watches.map(\.id) == g.watches.map(\.id))
        again.dismissWatch(try #require(again.watches.first))
        again.noteFreshlyListed(["chalk\tMAL-7\t=5.6.1"], ecosystem: .npm)
        await again.scan(all: true)
        #expect(again.watches.isEmpty)
    }

    /// One notification each (a second doesn't replace the first), and a click opens Protection ▸ Packages.
    @Test func eachAlertIsItsOwnNotification() {
        let alerts = CriticalAlerts(defaults: UserDefaults(suiteName: "hw-pkg-alerts-\(UUID().uuidString)")!)
        var posted: [String] = []
        alerts.postAny = { id, _, _ in posted.append(id) }
        alerts.packageAlert(id: "a", title: "t", body: "b")
        alerts.packageAlert(id: "b", title: "t", body: "b")
        #expect(posted == [CriticalAlerts.packagePrefix + "a", CriticalAlerts.packagePrefix + "b"])
        #expect(alerts.active.isEmpty)                                       // no red dot: protection is fine
    }

    func stop(_ what: String?, _ target: String?, enforced: Bool = true, secondsAgo: TimeInterval = 0,
              package: String = "evil-pkg") -> PackageStop {
        PackageStop(package: PackageRef(ecosystem: .npm, name: package, version: "1.0.0"), malwareID: what == nil ? "MAL-3" : "",
                    how: "script", detail: "postinstall", program: "/usr/local/bin/node", args: "node install.js",
                    date: Date().addingTimeInterval(-secondsAgo), what: what, target: target, enforced: enforced)
    }

    /// An install script reading your keys notifies, and says it was stopped.
    @Test func aContainedReadNotifies() throws {
        let read = stop("read", NSHomeDirectory() + "/.ssh/id_rsa")
        let alert = try #require(PackageStopAlert.text(read, recent: [read]))
        #expect(alert.title == "evil-pkg 1.0.0 was stopped during install")
        #expect(alert.body.contains("tried to read ~/.ssh/id_rsa") && alert.body.contains("Stopped."))
        let watched = stop("read", NSHomeDirectory() + "/.aws/credentials", enforced: false)
        #expect(PackageStopAlert.text(watched, recent: [watched])?.title == "evil-pkg 1.0.0 did something risky during install")
        // A listed package's install stopped notifies too.
        #expect(PackageStopAlert.text(stop(nil, nil), recent: [])?.title == "Malicious package stopped")
    }

    /// A script that tries fifteen files is one notification (same id, replaced) with the count, not fifteen.
    @Test func aBurstIsOneNotificationWithTheCount() throws {
        let earlier = (1...3).map { stop("read", "/f\($0)", secondsAgo: Double($0 * 30)) }
        let latest = stop("read", "/f0")
        let other = stop("read", "/x", package: "other")
        let old = stop("read", "/old", secondsAgo: 3_600)                     // an hour ago: another install
        let alert = try #require(PackageStopAlert.text(latest, recent: [latest] + earlier + [other, old]))
        #expect(alert.body.hasSuffix("3 more attempts in the last 10 minutes."))
        #expect(alert.id == PackageStopAlert.text(earlier[0], recent: earlier)?.id)          // replaces, one per script
        #expect(alert.id != PackageStopAlert.text(other, recent: [other])?.id)
    }

    /// A lookalike name or a brand-new package is a sign, not something it did: the story is enough.
    @Test func signsDontNotify() {
        #expect(PackageStopAlert.text(stop("lookalike", "express", enforced: false), recent: []) == nil)
        #expect(PackageStopAlert.text(stop("new", "Dec 1, 2026", enforced: false), recent: []) == nil)
    }
}
