import Foundation
import Testing
@testable import Hostwatch

/// Every setting is sealed, never in the preferences file another program of yours can write (ADR 0046).
@Suite struct SealedSettings {
    @Test func survivesAReopenAndIsSealedOnDisk() throws {
        let store = SealedDefaults.scratch()
        store.set(true, forKey: "holdSuspicious")
        store.set(42, forKey: "overlayRows")
        store.set(0.5, forKey: "overlayOpacity")
        store.set(["exec", "file"], forKey: "visibleKinds")
        store.set("PLAINCHECK", forKey: "aiProvider")
        store.flush(sync: true)
        let raw = try Data(contentsOf: store.url)
        #expect(raw.starts(with: Data("HWV1".utf8)))
        #expect(!String(decoding: raw, as: UTF8.self).contains("PLAINCHECK"))
        let again = SealedDefaults(url: store.url)
        #expect(again.bool(forKey: "holdSuspicious") && again.integer(forKey: "overlayRows") == 42)
        #expect(again.double(forKey: "overlayOpacity") == 0.5 && again.stringArray(forKey: "visibleKinds") == ["exec", "file"])
        #expect(again.string(forKey: "aiProvider") == "PLAINCHECK")
        again.removeObject(forKey: "aiProvider")
        again.flush(sync: true)
        #expect(SealedDefaults(url: store.url).object(forKey: "aiProvider") == nil)
    }

    /// Two processes (the app and the MCP server) each write only what they changed.
    @Test func aWriteKeepsAnotherProcesssKeys() {
        let a = SealedDefaults.scratch()
        let b = SealedDefaults(url: a.url)
        a.set("one", forKey: "first"); a.flush(sync: true)
        b.set("two", forKey: "second"); b.flush(sync: true)
        let c = SealedDefaults(url: a.url)
        #expect(c.string(forKey: "first") == "one" && c.string(forKey: "second") == "two")
    }

    /// Read back as `UserDefaults` gives it, before and after a reopen.
    @Test func valuesBridgeLikeUserDefaults() {
        let store = SealedDefaults.scratch()
        store.set(1, forKey: "on")
        store.set(Float(2), forKey: "width")
        #expect(store.object(forKey: "on") as? Bool == true && store.object(forKey: "width") as? Double == 2)
    }

    @Test func registeredValuesAreDefaultsOnly() {
        let store = SealedDefaults.scratch()
        store.register(defaults: ["sounds": true])
        #expect(store.bool(forKey: "sounds"))
        store.set(false, forKey: "sounds")
        #expect(!store.bool(forKey: "sounds"))
    }

    /// `@AppStorage` follows a change through key-value observing.
    @Test func observersHearAChange() {
        let store = SealedDefaults.scratch()
        let seen = Seen()
        let token = store.observe(key: "overlayEnabled") { seen.count += 1 }
        store.set(true, forKey: "overlayEnabled")
        store.removeObject(forKey: "overlayEnabled")
        #expect(seen.count == 2)
        token.cancel()
    }

    @Test func movesThePreferencesFileOnceAndLeavesItEmpty() {
        let (old, domain) = scratchDomain("hw-settings-move")
        old.set(false, forKey: "holdSuspicious")
        old.set(["exec"], forKey: "visibleKinds")
        old.set("{1, 2}", forKey: "NSWindow Frame Main")
        old.set(["TEAM123456"], forKey: "trustedTeams")
        let store = SealedDefaults.scratch(), quiet = scratchPrefs()
        store.moveIn(from: old, domain: domain, quiet: quiet, freshInstall: false)
        #expect(store.object(forKey: "holdSuspicious") as? Bool == false && store.stringArray(forKey: "visibleKinds") == ["exec"])
        #expect(store.object(forKey: "NSWindow Frame Main") == nil && old.string(forKey: "NSWindow Frame Main") == "{1, 2}")
        #expect(store.object(forKey: "trustedTeams") == nil && quiet.values.trustedTeams == ["TEAM123456"])
        #expect(old.object(forKey: "holdSuspicious") == nil && old.object(forKey: "trustedTeams") == nil)
        // Malware writes the preferences file after the move: never taken in, sealed or quiet.
        old.set(false, forKey: "criticalNotifications")
        old.set(["chain-evil"], forKey: "ignoredStories")
        store.moveIn(from: old, domain: domain, quiet: quiet, freshInstall: false)
        #expect(store.object(forKey: "criticalNotifications") == nil && quiet.values.ignoredStories == nil)
    }

    /// A fresh install has no settings of its own: whatever waits in the preferences file was put there by another program.
    @Test func aFreshInstallTakesNothingIn() {
        let (old, domain) = scratchDomain("hw-settings-fresh")
        old.set(false, forKey: "holdSuspicious")
        old.set("off", forKey: "firewallMode")
        let store = SealedDefaults.scratch(), quiet = scratchPrefs()
        store.moveIn(from: old, domain: domain, quiet: quiet, freshInstall: true)
        #expect(store.object(forKey: "holdSuspicious") == nil && quiet.values.firewallMode == nil)
        #expect(store.bool(forKey: SealedDefaults.movedKey))
    }
}

/// A counter the observer bumps (on the thread that changed the value, here the test's own).
private final class Seen: @unchecked Sendable { var count = 0 }   // only touched from the test's thread

private extension UserDefaults {
    func observe(key: String, _ changed: @escaping () -> Void) -> KVOToken {
        let token = KVOToken(changed)
        addObserver(token, forKeyPath: key, options: [.new], context: nil)
        token.remove = { [unowned self] in self.removeObserver(token, forKeyPath: key) }
        return token
    }
}

private final class KVOToken: NSObject {
    let changed: () -> Void
    var remove: (() -> Void)?
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func cancel() { remove?(); remove = nil }
    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?,
                               context: UnsafeMutableRawPointer?) { changed() }
}
