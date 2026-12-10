import Foundation

/// One published attack on Macs: what it did, in the order its report tells it, as the techniques Hostwatch can see.
/// Only facts from the linked report. What the report doesn't say, or Hostwatch can't see, is left out. ADR 0034.
struct KnownAttack: Sendable {
    let name: String
    let year: Int
    /// Versions of one malware share a family, so a test never learns from the attack it is asked about.
    let family: String
    let source: String
    let steps: [AttackTechnique]

    private init(_ name: String, _ year: Int, family: String? = nil, _ source: String, _ steps: [AttackTechnique]) {
        (self.name, self.year, self.family, self.source, self.steps) = (name, year, family ?? name, source, steps)
    }

    private static let seen2023 = "https://objective-see.org/blog/blog_0x77.html"
    private static let seen2024 = "https://objective-see.org/blog/blog_0x7D.html"
    private static let seen2025 = "https://objective-see.org/blog/blog_0x84.html"

    static let all: [KnownAttack] = [
        // 2026
        KnownAttack("MacSync", 2026, "https://www.huntress.com/blog/macsync-stealer-rat-reverse-engineering",
                    [.unixShell, .decode, .toolTransfer, .appleScript, .shellConfig, .passwordPrompt, .keychain, .browserPasswords,
                     .cookies, .privateKeys, .credentialFiles, .exfiltration, .launchAgent, .oddPort, .screenCapture, .swappedBinary]),
        KnownAttack("Atomic Stealer (AMOS)", 2026, family: "AMOS",
                    "https://techcommunity.microsoft.com/blog/microsoftsecurityexperts/hunting-infostealers---macos-threats/4494435",
                    [.maliciousFile, .webProtocols, .unixShell, .decode, .toolTransfer, .appleScript, .keychain, .browserPasswords,
                     .cookies, .exfiltration, .launchDaemon]),
        KnownAttack("ClickLock", 2026, "https://group-ib.com/blog/clicklock-stealer-macos-malware",
                    [.unixShell, .toolTransfer, .appleScript, .passwordPrompt, .launchAgent, .keychain, .exfiltration,
                     .browserPasswords, .cookies, .cron, .shellConfig, .webProtocols]),
        KnownAttack("AmnesiaStealer", 2026, "https://www.jamf.com/blog/amnesia-stealer-macos-infostealer-clickfix/",
                    [.unixShell, .toolTransfer, .gatekeeper, .maliciousFile, .keychain, .browserPasswords, .cookies,
                     .exfiltration, .launchDaemon, .webProtocols]),
        // 2025
        KnownAttack("DigitStealer", 2025, seen2025,
                    [.unixShell, .toolTransfer, .decode, .appleScript, .passwordPrompt, .exfiltration, .swappedBinary,
                     .browserPasswords, .cookies, .keychain, .launchAgent, .webProtocols]),
        KnownAttack("Phexia", 2025, seen2025,
                    [.maliciousFile, .launchAgent, .appleScript, .toolTransfer, .passwordPrompt, .webProtocols]),
        KnownAttack("Paradox Stealer", 2025, seen2025,
                    [.packages, .webProtocols, .toolTransfer, .gatekeeper, .maliciousFile, .appleScript, .passwordPrompt,
                     .keychain, .browserPasswords, .exfiltration]),
        KnownAttack("Koi Stealer", 2025, seen2025,
                    [.maliciousFile, .appleScript, .passwordPrompt, .cookies, .keychain, .privateKeys, .exfiltration]),
        KnownAttack("FrigidStealer", 2025, seen2025,
                    [.maliciousFile, .appleScript, .passwordPrompt, .cookies, .exfiltration]),
        KnownAttack("ChillyHell", 2025, seen2025,
                    [.maliciousFile, .launchAgent, .launchDaemon, .shellConfig, .webProtocols, .toolTransfer]),
        KnownAttack("BlueNoroff fake Zoom call", 2025, seen2025,
                    [.appleScript, .toolTransfer, .passwordPrompt, .maliciousFile, .launchDaemon, .webProtocols]),
        KnownAttack("FlexibleFerret", 2025, seen2025,
                    [.maliciousFile, .launchAgent, .toolTransfer, .webProtocols, .browserPasswords, .cookies]),
        // 2024
        KnownAttack("CloudChat", 2024, seen2024, [.maliciousFile, .toolTransfer, .webProtocols, .otherProtocol]),
        KnownAttack("Poseidon", 2024, seen2024,
                    [.maliciousFile, .appleScript, .browserPasswords, .cookies, .exfiltration]),
        KnownAttack("Cthulhu Stealer", 2024, seen2024,
                    [.maliciousFile, .appleScript, .passwordPrompt, .keychain, .browserPasswords, .exfiltration]),
        KnownAttack("BeaverTail", 2024, seen2024,
                    [.maliciousFile, .keychain, .browserPasswords, .oddPort, .exfiltration, .toolTransfer, .python]),
        KnownAttack("PyStealer", 2024, seen2024,
                    [.maliciousFile, .appleScript, .passwordPrompt, .cookies, .exfiltration]),
        KnownAttack("Banshee", 2024, seen2024,
                    [.maliciousFile, .appleScript, .passwordPrompt, .keychain, .browserPasswords, .cookies, .exfiltration]),
        KnownAttack("Zuru (2024)", 2024, seen2024, [.maliciousFile, .toolTransfer, .launchAgent, .webProtocols]),
        KnownAttack("Activator", 2024, seen2024,
                    [.maliciousFile, .toolTransfer, .python, .launchAgent, .webProtocols, .exfiltration]),
        KnownAttack("Hidden Risk", 2024, seen2024, [.maliciousFile, .toolTransfer, .shellConfig, .webProtocols]),
        KnownAttack("RustDoor", 2024, seen2024,
                    [.maliciousFile, .unixShell, .toolTransfer, .launchAgent, .cron, .shellConfig, .webProtocols, .exfiltration]),
        KnownAttack("Fake Cloudflare Authenticator (VShell)", 2024, seen2024,
                    [.maliciousFile, .toolTransfer, .cron, .webProtocols]),
        KnownAttack("Evasive Panda downloader", 2024, seen2024,
                    [.maliciousFile, .gatekeeper, .launchAgent, .webProtocols, .toolTransfer]),
        // 2023
        KnownAttack("Atomic Stealer (first version)", 2023, family: "AMOS", seen2023,
                    [.maliciousFile, .appleScript, .passwordPrompt, .keychain, .browserPasswords, .cookies, .exfiltration]),
        KnownAttack("MacStealer", 2023, seen2023,
                    [.maliciousFile, .passwordPrompt, .keychain, .browserPasswords, .cookies, .exfiltration]),
        KnownAttack("MetaStealer", 2023, seen2023, [.maliciousFile, .keychain, .exfiltration]),
        KnownAttack("PureLand", 2023, seen2023, [.maliciousFile, .keychain, .browserPasswords, .oddPort]),
        KnownAttack("Realst", 2023, seen2023, [.maliciousFile, .keychain, .browserPasswords, .cookies]),
        KnownAttack("JaskaGO", 2023, seen2023,
                    [.maliciousFile, .launchAgent, .launchDaemon, .browserPasswords, .cookies, .keychain, .exfiltration, .toolTransfer]),
        KnownAttack("NokNok", 2023, seen2023, [.maliciousFile, .webProtocols, .toolTransfer, .launchAgent]),
        KnownAttack("RustBucket", 2023, seen2023, [.maliciousFile, .toolTransfer, .webProtocols]),
        KnownAttack("JumpCloud intrusion", 2023, seen2023, [.toolTransfer, .webProtocols, .launchDaemon]),
        KnownAttack("WSClient proxy", 2023, seen2023, [.maliciousFile, .launchAgent, .launchctl, .webProtocols]),
    ]
}

// MARK: - The closest ones

extension KnownAttack {
    /// Attacks that share at least three of the story's techniques, closest first. A rare technique in common says
    /// more than one nearly every attack has.
    static func closest(to seen: [AttackTechnique], limit: Int = 2, in attacks: [KnownAttack] = all) -> [KnownAttack] {
        let mine = Set(seen)
        guard mine.count >= 3 else { return [] }
        func weight(_ set: Set<AttackTechnique>) -> Double {
            set.reduce(0) { sum, t in
                let having = Double(attacks.filter { $0.steps.contains(t) }.count)
                return sum + log(Double(attacks.count + 1) / (having + 0.5))
            }
        }
        return attacks.compactMap { a -> (KnownAttack, Double)? in
            let theirs = Set(a.steps), shared = mine.intersection(theirs)
            guard shared.count >= 3 else { return nil }
            return (a, weight(shared) / weight(mine.union(theirs)))
        }
        .sorted { ($0.1, $1.0.name) > ($1.1, $0.0.name) }
        .prefix(limit).map(\.0)
    }

    /// For Ask AI, after the story: our own reference, kept apart from evidence an attacker could have written.
    static func reference(for story: Story) -> String {
        let seen = story.techniques
        guard !seen.isEmpty else { return "" }
        var lines = ["", "## ATT&CK techniques in this story, in order (Hostwatch's mapping)", seen.map(\.label).joined(separator: " → ")]
        let close = closest(to: seen)
        if !close.isEmpty {
            lines += ["", "## Published Mac attacks with similar steps (Hostwatch's built-in list, not evidence from this Mac)",
                      "Similar steps are not proof: installers and developer tools do some of the same. Say a name only if the evidence supports it."]
            lines += close.map { a in
                let shared = a.steps.filter(seen.contains).count
                return "- \(a.name) (\(a.year)), \(shared) of \(a.steps.count) steps in common: \(a.steps.map(\.name).joined(separator: " → "))"
            }
        }
        return "\n" + lines.joined(separator: "\n")
    }
}
