import AppKit

/// Quitting processes from the chat: the app's side. source: docs/adr/0039-quit-from-chat.md
extension AppDelegate {
    func wireQuit() {
        assistant.quitting.name = { displayProcessName($0.path) }
        assistant.quitting.isItYou = { await AppDelegate.isItYou($0) }
        assistant.quitting.end = { AppDelegate.end($0, force: $1) }
        assistant.quitting.log = { [weak self] names, force in
            for name in names {
                self?.decisions.changed(LoggedDecision(date: Date(), area: .process, action: force ? "Force Quit" : "Quit", subject: name, place: "Assistant"))
            }
        }
    }

    static func end(_ p: KernelProcess, force: Bool) -> Bool {
        // An app is asked as its own Quit does it, so it can offer to save.
        if let app = NSRunningApplication(processIdentifier: p.pid), app.activationPolicy != .prohibited {
            return force ? app.forceTerminate() : app.terminate()
        }
        return kill(p.pid, force ? SIGKILL : SIGTERM) == 0
    }
}
