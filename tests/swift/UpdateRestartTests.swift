import Foundation
import Security
import Testing
@testable import Hostwatch

/// The collector service restarts as a new version only once the new app is whole and signed: restarting mid-copy got
/// it refused by launchd (exit 78) until the app registered it again.
@Suite struct UpdateRestartTiming {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    let old = UpdateRestart.Look(modified: Date(timeIntervalSince1970: 500), size: 100)
    func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    @Test func nothingHappensWhileTheBinaryIsUnchanged() {
        var u = UpdateRestart(birth: old)
        #expect(u.observe(old, at: at(0)) == .idle)
        #expect(u.observe(old, at: at(3600)) == .idle && !u.isPending)
    }

    @Test func waitsUntilTheCopyStopsChanging() {
        var u = UpdateRestart(birth: old)
        // The copy is writing: the binary grows and its date moves.
        #expect(u.observe(.init(modified: at(0), size: 10), at: at(0)) == .wait)
        #expect(u.isPending)
        #expect(u.observe(.init(modified: at(2), size: 60), at: at(2)) == .wait)
        #expect(u.observe(nil, at: at(4)) == .wait)                                   // gone for a moment (a swap)
        let done = UpdateRestart.Look(modified: at(5), size: 120)
        #expect(u.observe(done, at: at(6)) == .wait)
        #expect(u.observe(done, at: at(8)) == .wait)                                  // 2 s unchanged: not yet
        #expect(u.observe(done, at: at(11)) == .verify)                               // 5 s unchanged
        #expect(u.verified(true, at: at(11)) == .restart)
    }

    @Test func anAppThatDoesntCheckOutKeepsTheOldVersionRunning() {
        var u = UpdateRestart(birth: old)
        let new = UpdateRestart.Look(modified: at(0), size: 120)
        _ = u.observe(new, at: at(0))
        #expect(u.observe(new, at: at(5)) == .verify)
        #expect(u.verified(false, at: at(5)) == .wait)
        #expect(u.observe(new, at: at(7)) == .wait)                                   // not checked at every look
        #expect(u.observe(new, at: at(35)) == .verify)                                // checked again after 30 s
        #expect(!u.isStuck(at: at(599)) && u.isStuck(at: at(600)))
        #expect(u.verified(true, at: at(620)) == .restart)                            // whole at last
    }

    @Test func aRemovedAppIsNeverRestartedInto() {
        var u = UpdateRestart(birth: old)
        for s in stride(from: 0.0, through: 120, by: 2) { #expect(u.observe(nil, at: at(s)) == .wait) }
    }

    @Test func anUnreadableStartIsNotAnUpdate() {
        var u = UpdateRestart(birth: nil)
        #expect(u.observe(old, at: at(0)) == .idle)                                   // the first look is its own binary
        #expect(u.observe(old, at: at(30)) == .idle && !u.isPending)
    }
}

/// The signature check before the restart: a whole app passes, a missing sealed file or a cut binary fails, and an
/// app that isn't Hostwatch fails the requirement.
@Suite struct UpdateRestartSignature {
    /// A small ad-hoc signed app with one sealed resource.
    func makeApp(in root: URL) throws -> URL {
        let app = root.appendingPathComponent("X.app")
        let fm = FileManager.default
        try fm.createDirectory(at: app.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        try fm.createDirectory(at: app.appendingPathComponent("Contents/Resources"), withIntermediateDirectories: true)
        try fm.copyItem(atPath: "/usr/bin/true", toPath: app.appendingPathComponent("Contents/MacOS/X").path)
        try Data("sealed".utf8).write(to: app.appendingPathComponent("Contents/Resources/a.txt"))
        try Data("""
        <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key>\
        <string>test.update-restart</string><key>CFBundleExecutable</key><string>X</string></dict></plist>
        """.utf8).write(to: app.appendingPathComponent("Contents/Info.plist"))
        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["-f", "-s", "-", app.path]
        sign.standardError = FileHandle.nullDevice
        try sign.run(); sign.waitUntilExit()
        try #require(sign.terminationStatus == 0)
        return app
    }

    @Test func aWholeAppPassesAndABrokenCopyFails() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("hw-update-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let app = try makeApp(in: root)
        #expect(AgentSocket.isIntactCopy(app))
        var hostwatch: SecRequirement?
        try #require(SecRequirementCreateWithString("identifier \"tech.hostwatch.app\" and anchor apple generic" as CFString, [], &hostwatch) == errSecSuccess)
        #expect(!AgentSocket.isIntactCopy(app, requirement: hostwatch))               // whole, but not Hostwatch

        try FileManager.default.removeItem(at: app.appendingPathComponent("Contents/Resources/a.txt"))   // still copying
        #expect(!AgentSocket.isIntactCopy(app))

        let cut = try makeApp(in: root.appendingPathComponent("cut"))
        let handle = try FileHandle(forWritingTo: cut.appendingPathComponent("Contents/MacOS/X"))
        try handle.truncate(atOffset: 4096)
        try handle.close()
        #expect(!AgentSocket.isIntactCopy(cut))
        #expect(!AgentSocket.isIntactCopy(root.appendingPathComponent("Missing.app")))
    }
}
