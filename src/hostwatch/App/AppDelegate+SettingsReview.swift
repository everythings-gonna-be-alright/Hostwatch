import AppKit

/// Settings found outside the sealed store, or the store gone (ADR 0046): you decide, once. Deleting the store
/// must never bring anything in by itself, nor lower protection without you hearing of it.
extension AppDelegate {
    func reviewSettingsIfNeeded() {
        guard let review = SealedDefaults.shared.review, !AppPaths.isDemo else { return }
        let alert = NSAlert()
        alert.alertStyle = .critical                    // the caution sign: another program may have done it
        NSApp.activate(ignoringOtherApps: true)
        if review.keys.isEmpty {
            alert.messageText = "Hostwatch's settings were missing"
            alert.informativeText = """
                Its sealed settings file was removed or couldn't be read, so Hostwatch started from its defaults: \
                Launches and Files on Watch, the network firewall off.

                Just updated from Hostwatch 0.30? Nothing changed. Otherwise another program may have removed it: \
                check your protection now.
                """
            alert.addButton(withTitle: "OK")
            alert.runModal()
            SealedDefaults.shared.decide(bringIn: false)
            return
        }
        alert.messageText = "Settings found outside Hostwatch's sealed store"
        alert.informativeText = """
            Hostwatch keeps its settings sealed, where no other program can change them. Its sealed settings were \
            missing, and the preferences file, which any program running as you can write, holds these:

            \(Self.reviewLines(review).joined(separator: "\n"))

            Just updated from Hostwatch 0.30? They're yours: bring them in. Otherwise another program wrote them: \
            start from the defaults.
            """
        let bringIn = alert.addButton(withTitle: "Bring In and Reopen")
        alert.addButton(withTitle: "Start From Defaults")
        bringIn.keyEquivalent = ""                      // neither answers on Return: read it first
        let choice = alert.runModal()
        guard choice == .alertFirstButtonReturn else { SealedDefaults.shared.decide(bringIn: false); return }
        SealedDefaults.shared.decide(bringIn: true)
        // Engines read their settings when they start: they start again with these.
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", "sleep 1; /usr/bin/open -n \(ResetPlan.quote(Bundle.main.bundlePath))"]
        try? helper.run()
        NSApp.terminate(nil)
    }

    /// What protects you, in words, first: the rest as a count.
    static func reviewLines(_ review: SealedDefaults.Review) -> [String] {
        let words: [(String, String)] = [
            ("protectionLaunchMode", "Launches"), ("protectionFileMode", "Files"), ("firewallMode", "Network firewall"),
            (NotWatchedList.key, "Not watched"), ("protectionCustomPlaces", "Folders you protect"),
            ("protectionAppFiles", "App rules for files"), ("trustedTeams", "Trusted developers"),
            ("storyExceptions", "Not a threat"), ("ignoredStories", "Muted chains"),
            ("autoAcceptAISuggestions", "AI verdicts applied by themselves"), (PresenceCheck.key, "Confirm with Touch ID"),
        ]
        var lines: [String] = []
        for (key, title) in words {
            guard var value = review.found[key] else { continue }
            if key == NotWatchedList.key { let n = value.split(separator: "\n").count; value = n == 1 ? "1 line" : "\(n) lines" }
            lines.append("• \(title): \(value.prefix(1).uppercased() + value.dropFirst())")
        }
        let others = review.keys.count - lines.count
        if others > 0 { lines.append(others == 1 ? "• 1 other setting" : "• \(others) other settings") }
        return lines
    }
}
