import Foundation
import Testing
@testable import Hostwatch

/// What makes Hostwatch stay quiet is sealed, never in the preferences file another program of yours can write
/// (ADR 0045).
@Suite struct SealedPreferencesTests {
    @Test func movesOldValuesOnceAndTakesThemOutOfThePreferencesFile() throws {
        let defaults = scratchDefaults("hw-sealed-move")
        defaults.set(["TEAM123456"], forKey: "trustedTeams")
        defaults.set(true, forKey: "trustedTeamsSeeded")
        defaults.set(["chain-a"], forKey: "ignoredStories")
        defaults.set(["exec|sh|/bin/sh|/usr/bin/curl"], forKey: "storyExceptions")
        defaults.set("ask", forKey: "firewallMode")
        let prefs = scratchPrefs()
        prefs.migrate(from: defaults)
        let v = prefs.values
        #expect(v.trustedTeams == ["TEAM123456"] && v.trustedTeamsSeeded == true)
        #expect(v.ignoredStories == ["chain-a"] && v.storyExceptions == ["exec|sh|/bin/sh|/usr/bin/curl"])
        #expect(v.firewallMode == "ask")
        for key in SealedPreferences.movedKeys { #expect(defaults.object(forKey: key) == nil) }
    }

    /// Malware writes itself into the preferences file after the move: it is never taken in.
    @Test func aValueWrittenToThePreferencesFileLaterIsIgnored() {
        let defaults = scratchDefaults("hw-sealed-later")
        let prefs = scratchPrefs()
        prefs.update { $0.trustedTeams = ["GOODTEAM01"]; $0.firewallMode = "strict" }
        defaults.set(["EVILTEAM01"], forKey: "trustedTeams")
        defaults.set("off", forKey: "firewallMode")
        defaults.set(["evil|chain"], forKey: "storyExceptions")
        prefs.migrate(from: defaults)
        #expect(prefs.values.trustedTeams == ["GOODTEAM01"])
        #expect(prefs.values.firewallMode == "strict")
        // Nothing sealed before for exceptions: the one-time move takes what is there, as it does on the update.
        #expect(prefs.values.storyExceptions == ["evil|chain"])
        #expect(defaults.object(forKey: "trustedTeams") == nil)
        prefs.update { $0.storyExceptions = nil }
        defaults.set(["evil|chain2"], forKey: "storyExceptions")
        defaults.set(["EVILTEAM02"], forKey: "trustedTeams")
        #expect(prefs.values.storyExceptions == nil && prefs.values.trustedTeams == ["GOODTEAM01"])
    }

    @Test func theFileOnDiskIsSealed() throws {
        let prefs = scratchPrefs()
        prefs.update { $0.trustedTeams = ["PLAINCHECK"] }
        let raw = try Data(contentsOf: prefs.url)
        #expect(Vault.shared.isSealed)
        #expect(String(decoding: raw, as: UTF8.self).contains("PLAINCHECK") == false)
        #expect(scratchPrefs().values == SealedPreferences.Values())          // another file: nothing shared
        #expect(SealedPreferences(url: prefs.url).values.trustedTeams == ["PLAINCHECK"])
    }

    /// Deleting the file only makes Hostwatch stricter: nothing trusted, nothing muted.
    @Test func aMissingFileTrustsAndMutesNothing() {
        let v = SealedPreferences(url: URL(fileURLWithPath: "/nonexistent/hw-\(UUID().uuidString).json")).values
        #expect(v.trustedTeams == nil && v.ignoredStories == nil && v.storyExceptions == nil)
    }

    @MainActor @Test func theFirewallKeepsItsModeSealed() {
        let prefs = scratchPrefs()
        let fw = FirewallMonitor(prefs: prefs, fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("hw-sealed-fw-\(UUID().uuidString).json"))
        fw.mode = .strict
        #expect(prefs.values.firewallMode == "strict")
        #expect(FirewallMonitor(prefs: prefs, fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("hw-sealed-fw2-\(UUID().uuidString).json")).mode == .strict)
    }
}
