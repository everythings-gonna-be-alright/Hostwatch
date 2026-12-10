import Foundation

/// A MITRE ATT&CK technique (Enterprise v20.1) Hostwatch can see. Names are the catalogue's own, so they can be
/// looked up. `hold` says which protection would stop it, in the words of the Protection page. ADR 0034.
enum AttackTechnique: String, CaseIterable, Sendable {
    case maliciousFile = "T1204.002", unixShell = "T1059.004", appleScript = "T1059.002", python = "T1059.006"
    case launchctl = "T1569.001", toolTransfer = "T1105", packages = "T1195.001"
    case gatekeeper = "T1553.001", signingPolicy = "T1553.006", obfuscated = "T1027", decode = "T1140"
    case launchAgent = "T1543.001", launchDaemon = "T1543.004", shellConfig = "T1546.004", cron = "T1053.003"
    case loginItems = "T1547.015", startupItems = "T1037.005", swappedBinary = "T1554"
    case keychain = "T1555.001", browserPasswords = "T1555.003", cookies = "T1539", privateKeys = "T1552.004"
    case credentialFiles = "T1552.001", passwordPrompt = "T1056.002", localData = "T1005", screenCapture = "T1113"
    case archive = "T1560.001", scan = "T1046", arpPoisoning = "T1557.002"
    case webProtocols = "T1071.001", oddPort = "T1571", exfiltration = "T1041", otherProtocol = "T1048"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .maliciousFile: "Malicious File"
        case .unixShell: "Unix Shell"
        case .appleScript: "AppleScript"
        case .python: "Python"
        case .launchctl: "Launchctl"
        case .toolTransfer: "Ingress Tool Transfer"
        case .packages: "Compromise Software Dependencies and Development Tools"
        case .gatekeeper: "Gatekeeper Bypass"
        case .signingPolicy: "Code Signing Policy Modification"
        case .obfuscated: "Obfuscated Files or Information"
        case .decode: "Deobfuscate/Decode Files or Information"
        case .launchAgent: "Launch Agent"
        case .launchDaemon: "Launch Daemon"
        case .shellConfig: "Unix Shell Configuration Modification"
        case .cron: "Cron"
        case .loginItems: "Login Items"
        case .startupItems: "Startup Items"
        case .swappedBinary: "Compromise Host Software Binary"
        case .keychain: "Keychain"
        case .browserPasswords: "Credentials from Web Browsers"
        case .cookies: "Steal Web Session Cookie"
        case .privateKeys: "Private Keys"
        case .credentialFiles: "Credentials In Files"
        case .passwordPrompt: "GUI Input Capture"
        case .localData: "Data from Local System"
        case .screenCapture: "Screen Capture"
        case .archive: "Archive via Utility"
        case .scan: "Network Service Discovery"
        case .arpPoisoning: "ARP Cache Poisoning"
        case .webProtocols: "Web Protocols"
        case .oddPort: "Non-Standard Port"
        case .exfiltration: "Exfiltration Over C2 Channel"
        case .otherProtocol: "Exfiltration Over Alternative Protocol"
        }
    }

    /// "Credentials from Web Browsers (T1555.003)"
    var label: String { "\(name) (\(id))" }

    /// The technique as a next step, in plain words.
    var plain: String {
        switch self {
        case .maliciousFile: "Run the file it downloaded"
        case .unixShell: "Run more shell commands"
        case .appleScript: "Run an AppleScript"
        case .python: "Run a Python script"
        case .launchctl: "Start a background service"
        case .toolTransfer: "Download more tools"
        case .packages: "Come in through a package"
        case .gatekeeper: "Remove the quarantine mark from a file"
        case .signingPolicy: "Turn off a macOS code check"
        case .obfuscated, .decode: "Unpack hidden code"
        case .launchAgent: "Start itself at every login"
        case .launchDaemon: "Start itself with the Mac, as root"
        case .shellConfig: "Run with every new Terminal window"
        case .cron: "Run on a schedule"
        case .loginItems, .startupItems: "Add itself to what starts at login"
        case .swappedBinary: "Replace an app you trust"
        case .keychain: "Read your keychain"
        case .browserPasswords: "Read saved browser passwords"
        case .cookies: "Copy browser cookies, which are your signed-in sessions"
        case .privateKeys: "Read SSH and other private keys"
        case .credentialFiles: "Read cloud and developer sign-ins"
        case .passwordPrompt: "Ask for your Mac password in a fake window"
        case .localData: "Collect your messages and files"
        case .screenCapture: "Take screenshots"
        case .archive: "Pack files to send"
        case .scan: "Look for open ports on your network"
        case .arpPoisoning: "Put itself between you and the router"
        case .webProtocols: "Report to its own server"
        case .oddPort: "Connect on an unusual port"
        case .exfiltration, .otherProtocol: "Send what it collected out"
        }
    }

    var symbol: String {
        switch self {
        case .maliciousFile, .python, .appleScript: "play.circle"
        case .unixShell: "terminal"
        case .toolTransfer: "arrow.down.circle"
        case .packages: "shippingbox"
        case .gatekeeper, .signingPolicy: "shield.slash"
        case .obfuscated, .decode: "curlybraces"
        case .launchctl, .launchAgent, .launchDaemon, .shellConfig, .cron, .loginItems, .startupItems: "arrow.clockwise.circle"
        case .swappedBinary: "arrow.triangle.swap"
        case .keychain, .browserPasswords, .cookies, .privateKeys, .credentialFiles: "key"
        case .passwordPrompt: "rectangle.and.pencil.and.ellipsis"
        case .localData, .archive: "folder"
        case .screenCapture: "camera.viewfinder"
        case .scan, .arpPoisoning: "dot.radiowaves.left.and.right"
        case .webProtocols, .oddPort: "network"
        case .exfiltration, .otherProtocol: "arrow.up.circle"
        }
    }

    /// What would hold it, or what to do where nothing can. Only claims the threat model makes too.
    var hold: String {
        switch self {
        case .maliciousFile: "Launches on Ask or Strict holds a program you haven't allowed"
        case .launchAgent, .shellConfig, .loginItems: "Files on Ask or Strict holds writes to autostart places"
        case .keychain: "Files on Ask or Strict protects keychains"
        case .browserPasswords, .cookies: "Files on Ask or Strict protects browser passwords and cookies"
        case .privateKeys: "Files on Ask or Strict protects SSH keys"
        case .credentialFiles: "Files on Ask or Strict protects developer credentials"
        case .localData: "Files on Ask or Strict protects Messages, Mail and places you add"
        case .webProtocols, .oddPort, .exfiltration, .otherProtocol, .toolTransfer:
            "The network firewall on Ask or Strict holds new destinations"
        case .passwordPrompt: "Nothing can hold a window. Don't type your Mac password into one you didn't expect"
        case .packages: "Protection ▸ Packages checks packages against a malicious-package list"
        case .launchDaemon, .cron, .startupItems: "Hostwatch alerts on it, but can't hold a program running as root"
        default: "Hostwatch shows it, but doesn't hold it"
        }
    }
}

// MARK: - What a step is

extension AttackTechnique {
    /// The techniques a story step is a sign of, the main one first. Empty when the stage alone says nothing about
    /// how (an ordinary connection, a match on a list, a busy process).
    static func of(_ s: StoryStep) -> [AttackTechnique] {
        switch s.stage {
        case .drop: return [.toolTransfer]
        case .unquarantine: return [.gatekeeper]
        case .runFromDrop, .unsignedCode: return [.maliciousFile]
        case .appShell, .encodedCommand, .lolbin: return command(s)
        case .persistence: return [autostart(s.target)]
        case .credential: return credential(s)
        case .swappedBinary: return [.swappedBinary]
        case .newDomain, .beaconing: return [.webProtocols]
        case .rawIP: return [.oddPort]
        case .largeUpload: return [.exfiltration]
        case .portScan: return [.scan]
        case .routerChanged: return [.arpPoisoning]
        case .maliciousPackage, .installScript: return [.packages]
        case .network, .heavyUntrusted, .knownBad, .listed, .newDevice, .packageSign, .listUpdateFailed: return []
        }
    }

    private static func command(_ s: StoryStep) -> [AttackTechnique] {
        let tool = (s.target as NSString).lastPathComponent.lowercased()
        let line = s.args.lowercased()
        func has(_ pattern: String) -> Bool { line.range(of: pattern, options: .regularExpression) != nil }
        var out: [AttackTechnique] = []
        // Inside a command line, in the order it happens: fetched, decoded, run.
        if ["curl", "wget"].contains(tool) || has(#"\b(curl|wget)\s"#) { out.append(.toolTransfer) }
        if tool == "base64" || has(#"\bbase64\s+(-d|--decode)|b64decode|\bfunzip\b|\bgunzip\b"#) { out.append(.decode) }
        if has(#"\|\s*(/bin/)?(ba|z|da)?sh\b"#) { out.append(.unixShell) }
        if tool == "osascript" || has(#"\bosascript\b"#) {
            out.append(has("display dialog") && has("hidden answer") ? .passwordPrompt : .appleScript)
        }
        if tool.hasPrefix("python") { out.append(.python) }
        switch tool {
        case "sh", "bash", "zsh", "dash": if out.isEmpty { out.append(.unixShell) }
        case "launchctl": out.append(.launchctl)
        case "screencapture": out.append(.screenCapture)
        case "ditto" where has(#"\s-c"#): out.append(.archive)
        case "scp", "sftp", "ftp": out.append(.otherProtocol)
        case "spctl" where has("disable"), "csrutil" where has("disable"): out.append(.signingPolicy)
        default: break
        }
        if out.isEmpty, s.stage == .encodedCommand { out.append(.obfuscated) }
        return out
    }

    private static func autostart(_ path: String) -> AttackTechnique {
        if path.contains("/LaunchDaemons") { return .launchDaemon }
        if path.contains("/LaunchAgents") { return .launchAgent }
        if path.contains("/StartupItems") { return .startupItems }
        if path.contains("/var/at") || path.contains("/cron") || path.contains("/periodic") { return .cron }
        if path.contains("backgroundtaskmanagement") || path.contains("loginitems") { return .loginItems }
        return .shellConfig
    }

    private static func credential(_ s: StoryStep) -> [AttackTechnique] {
        if s.kind == .exec {                                   // `security find-generic-password`, `dump-keychain`
            return s.args.contains("Safe Storage") ? [.browserPasswords, .keychain] : [.keychain]
        }
        let path = s.target, name = (path as NSString).lastPathComponent
        if path.contains("/Keychains") { return [.keychain] }
        if ["Cookies", "cookies.sqlite", "Cookies.binarycookies"].contains(name) || path.contains("/Library/Cookies") { return [.cookies] }
        if SignatureBuilder.credentialFiles.contains(name) { return [.browserPasswords] }
        if ["/.ssh", "/.gnupg", "/.orbstack/ssh", "/etc/ssh"].contains(where: path.contains) { return [.privateKeys] }
        if path.contains("/Library/Messages") || path.contains("/Library/Mail") || path.contains("/Library/Safari") { return [.localData] }
        if ["com.apple.TCC", "/dslocal", "/sudoers", "/pam.d"].contains(where: path.contains) { return [] }
        return [.credentialFiles]
    }
}

extension Story {
    /// The story's techniques in the order they first happened. A step that doesn't count (everyday on this Mac, or
    /// withdrawn by its list) isn't evidence here either.
    var techniques: [AttackTechnique] {
        var out: [AttackTechnique] = []
        for s in steps where StoryEvidence.counts(s) {
            for t in AttackTechnique.of(s) where !out.contains(t) { out.append(t) }
        }
        return out
    }
}
