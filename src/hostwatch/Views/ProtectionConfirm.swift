import AppKit
import SwiftUI

/// Asks before protection stops: a pause, or an area turned Off. Every switch goes through here, so a stray click in a
/// menu or a segmented control never leaves the Mac unguarded without a second look.
@MainActor
enum ProtectionConfirm {
    /// Pausing stops every area at once, until `until`.
    static func pause(until: String) -> Bool {
        ask("Pause Protection until \(until)?",
            "Nothing is checked or stopped until then, rehearsal included. Programs you blocked can run, and "
                + "protected places and connections aren't guarded. Protection resumes by itself.",
            button: "Pause")
    }

    /// Turning one area Off stops it until someone turns it back on.
    static func turnOff(_ area: String) -> Bool {
        ask("Turn \(area) Protection Off?",
            "\(area) stops being checked until you turn it back on: nothing is stopped there, and nothing is shown "
                + "as what would have been. Your rules and decisions stay as they are.",
            button: "Turn Off")
    }

    /// A mode switch that asks before Off. `isOff` tells Off apart, since areas use different mode types. A step down
    /// (Strict to Ask, Ask to Watch) waits for Touch ID when you turned it on (ADR 0047).
    static func mode<M: Equatable & RawRepresentable>(_ area: String, get: @escaping @MainActor @Sendable () -> M,
                                                      isOff: @escaping @Sendable (M) -> Bool,
                                                      set: @escaping @MainActor @Sendable (M) -> Void) -> Binding<M>
    where M.RawValue == String {
        Binding(get: get, set: { @MainActor new in
            if isOff(new), !isOff(get()), !turnOff(area) { return }
            guard weakens(from: get().rawValue, to: new.rawValue) else { set(new); return }
            PresenceCheck.then("set \(area) Protection to \(new.rawValue.capitalized)") { set(new) }
        })
    }

    /// A switch whose `weakWhen` side lowers protection: that way waits for Touch ID when you turned it on (ADR 0047).
    static func guarded(_ binding: Binding<Bool>, weakWhen weak: Bool, _ reason: String) -> Binding<Bool> {
        Binding(get: { binding.wrappedValue }, set: { new in guarded(weak: new == weak, reason) { binding.wrappedValue = new } })
    }

    /// `change` at once, or after Touch ID when it lowers protection and you turned the check on.
    static func guarded(weak: Bool, _ reason: String, _ change: @escaping @MainActor () -> Void) {
        if weak { PresenceCheck.then(reason, change) } else { change() }
    }

    /// Off, Watch, Ask, Strict, weakest first: what each mode type names its cases.
    static func weakens(from old: String, to new: String) -> Bool {
        let order = ["off", "watch", "ask", "strict"]
        guard let was = order.firstIndex(of: old), let now = order.firstIndex(of: new) else { return false }
        return now < was
    }

    private static func ask(_ title: String, _ text: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = text
        let stop = alert.addButton(withTitle: button)
        stop.hasDestructiveAction = true
        // Cancel is the default: Return keeps protection on.
        stop.keyEquivalent = ""
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
        return alert.runModal() == .alertFirstButtonReturn
    }
}
