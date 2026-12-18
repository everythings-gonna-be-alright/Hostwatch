import Foundation
import LocalAuthentication

/// Optional: whatever lets something through, or weakens a guard, waits for your finger first (ADR 0047). Software that
/// clicks on the screen, such as an AI agent driving the Mac, can press Allow. It can't press Touch ID.
/// Off, nothing changes: the action runs at once, as before.
@MainActor
enum PresenceCheck {
    static let key = "confirmWithTouchID"
    static var isOn: Bool { UserDefaults.sealed.bool(forKey: key) }

    /// Asked by macOS once at a time: a second click while the dialog is up is dropped, not queued behind it.
    private static var asking = false

    /// Touch ID, else no. False at once while another confirmation is on screen.
    static func ask(_ reason: String) async -> Bool {
        guard !asking else { return false }
        asking = true
        defer { asking = false }
        return await askMacOS(reason)
    }

    /// For an action that isn't an engine's: `action` runs at once while the switch is off, after you confirmed while it
    /// is on, and never when you didn't.
    static func then(_ reason: String, _ action: @escaping @MainActor () -> Void) {
        PresenceGate.live.then(reason, action)
    }

    /// Turning the switch either way is confirmed: on, to know this Mac can ask, off, so a click can't take it away.
    static func set(_ on: Bool) async -> Bool {
        guard on != isOn else { return true }
        guard await ask(on ? "ask for Touch ID before anything that lets something through"
                           : "stop asking for Touch ID before anything that lets something through") else { return false }
        UserDefaults.sealed.set(on, forKey: key)
        return true
    }

    /// Whether this Mac can confirm by touch (Touch ID or an Apple Watch), not only by password.
    static var hasTouch: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometricsOrCompanion, error: nil) }

    /// Touch ID or an Apple Watch where the Mac has one: a finger can't be clicked. Your password only where it has
    /// neither, or after Touch ID locked itself. No answer, or no way to ask, is no.
    private static func askMacOS(_ reason: String) async -> Bool {
        let touch = LAContext()
        touch.localizedFallbackTitle = ""                       // no "Use Password" under the finger
        var problem: NSError?
        if touch.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometricsOrCompanion, error: &problem) {
            return await evaluate(touch, .deviceOwnerAuthenticationWithBiometricsOrCompanion, reason)
        }
        guard problem?.code == LAError.biometryLockout.rawValue || problem?.code == LAError.biometryNotAvailable.rawValue
                || problem?.code == LAError.biometryNotEnrolled.rawValue else { return false }
        let password = LAContext()
        guard password.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return false }
        return await evaluate(password, .deviceOwnerAuthentication, reason)
    }

    private static func evaluate(_ context: LAContext, _ policy: LAPolicy, _ reason: String) async -> Bool {
        await withCheckedContinuation { c in
            context.evaluatePolicy(policy, localizedReason: reason) { ok, _ in c.resume(returning: ok) }
        }
    }
}

/// The check as an engine holds it: tests give theirs a switch and an answer of their own, never the real dialog.
@MainActor
struct PresenceGate {
    var isOn: () -> Bool
    var ask: (String) async -> Bool

    static let live = PresenceGate(isOn: { PresenceCheck.isOn }, ask: { await PresenceCheck.ask($0) })

    /// True when the caller must stop here: the switch is on and this call isn't the confirmed one. `again` runs once
    /// you confirmed, and should check that what it answers is still waiting (a question may have run out meanwhile).
    func waits(_ reason: String, confirmed: Bool, then again: @escaping @MainActor () -> Void) -> Bool {
        guard !confirmed, isOn() else { return false }
        Task { @MainActor in if await ask(reason) { again() } }
        return true
    }

    /// `action` at once while off, after you confirmed while on.
    func then(_ reason: String, _ action: @escaping @MainActor () -> Void) {
        if !waits(reason, confirmed: false, then: action) { action() }
    }

    /// For a caller that can wait: true at once while off, else whether you confirmed.
    func confirm(_ reason: String) async -> Bool { isOn() ? await ask(reason) : true }
}
