import Foundation

/// What kind of launch a new, undecided one is, so Ask can settle whole kinds instead of asking per command
/// (ADR 0043). Only for a launch nothing else decided: your patterns, threat lists and high risk come first.
enum LaunchKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case developerApps, appleTools, packageTools, projectScripts, agentScratch, buildHelpers
    case inlineCode, newFolderScripts, tempScripts, unsigned, startsAtLogin, readsSecrets
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .developerApps: "Apps from identified developers"
        case .appleTools: "Apple's own tools"
        case .packageTools: "Package-manager tools"
        case .projectScripts: "Scripts in your folders"
        case .agentScratch: "Scripts your coding agent wrote"
        case .buildHelpers: "What your builds make"
        case .inlineCode: "Inline code"
        case .newFolderScripts: "Scripts in new folders"
        case .tempScripts: "Downloaded or temp scripts"
        case .unsigned: "Unsigned programs"
        case .startsAtLogin: "Starts at login"
        case .readsSecrets: "Reads passwords"
        case .other: "Everything else"
        }
    }

    var detail: String {
        switch self {
        case .developerApps: "Signed with a Developer ID, not a shell or interpreter"
        case .appleTools: "Signed by Apple: codesign, ditto, Xcode's tools"
        case .packageTools: "From Homebrew, cargo, go, npm and the like, and their scripts"
        case .projectScripts: "In a repository you committed in, or a folder here for over a week"
        case .agentScratch: "In Claude Code's own temp folder, which only you can write to"
        case .buildHelpers: "SwiftPM manifests, programs in .build, DerivedData or target"
        case .inlineCode: "python3 -c, bash -c, osascript -e, code piped in"
        case .newFolderScripts: "A repository cloned this week with no commit of yours, or a new folder"
        case .tempScripts: "From temp or Downloads, or carrying macOS's downloaded mark"
        case .unsigned: "Unsigned or ad-hoc, outside temp and Downloads"
        case .startsAtLogin: "launchctl load or bootstrap, crontab, login items"
        case .readsSecrets: "security find-generic-password and keychain exports"
        case .other: "A new launch that is none of the above"
        }
    }

    /// The kinds that are code you or your tools chose. The rest stay questions: allowing them would trust an
    /// interpreter or a persistence tool broadly, which Hostwatch never does (CLAUDE.md).
    var mayAllow: Bool {
        switch self {
        case .developerApps, .appleTools, .packageTools, .projectScripts, .agentScratch, .buildHelpers, .other: true
        case .inlineCode, .newFolderScripts, .tempScripts, .unsigned, .startsAtLogin, .readsSecrets: false
        }
    }

    var choices: [ProtectionVerdict] { mayAllow ? [.allow, .ask, .block] : [.ask, .block] }

    /// What "Ask Less" allows.
    static let usual: [LaunchKind] = [.developerApps, .appleTools, .packageTools, .projectScripts, .agentScratch, .buildHelpers]
}

/// Your choice per kind. Every kind asks until you change it, so nothing runs unasked that asked before.
struct LaunchKindChoices: Codable, Equatable, Sendable {
    var choices: [LaunchKind: ProtectionVerdict] = [:]

    subscript(kind: LaunchKind) -> ProtectionVerdict {
        get { choices[kind].flatMap { kind.choices.contains($0) ? $0 : nil } ?? .ask }
        set { choices[kind] = kind.choices.contains(newValue) ? newValue : .ask }
    }

    var asking: Int { LaunchKind.allCases.filter { self[$0] == .ask }.count }
    var allowing: Int { LaunchKind.allCases.filter { self[$0] == .allow }.count }

    mutating func askLess() { for k in LaunchKind.usual { self[k] = .allow } }
    mutating func askAll() { choices = [:] }
}

enum LaunchKinds {
    /// The facts a kind needs beyond the event: the program's signature, whether its parent is Apple's, the folder
    /// it started in, and what the disk says about a script (`ScriptFolders`).
    struct Facts: Sendable {
        var identity: CodeIdentity?
        var parentIsApple = false
        var home = NSHomeDirectory()
        var scratch = LaunchKinds.agentScratch
        var cwd = ""
        var yours: @Sendable (String) -> Bool = { ScriptFolders.shared.yours($0, folders: LaunchFolders()) }
        var quarantined: @Sendable (String) -> Bool = ScriptFolders.quarantined
    }

    static func isInterpreter(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        return SignatureBuilder.interpreters.contains(name) || name.hasPrefix("python")
    }

    /// Claude Code's temp folder, `/tmp/claude-<uid>`: trusted only while it is yours and nobody else may write in
    /// it, as Claude Code makes it. Anyone could create one in /tmp first, so it is checked, not assumed.
    static let agentScratch: [String] = {
        let uid = getuid(), path = "/private/tmp/claude-\(uid)"
        var st = stat()
        guard lstat(path, &st) == 0, st.st_uid == uid, (st.st_mode & S_IFMT) == S_IFDIR, st.st_mode & 0o022 == 0 else { return [] }
        return [path + "/", "/tmp/claude-\(uid)/"]
    }()

    static let packageRoots = ["/opt/homebrew/", "/usr/local/Cellar/", "/usr/local/opt/", "/usr/local/Homebrew/"]
    static let homePackageRoots = ["/.cargo/bin/", "/go/bin/", "/.bun/bin/", "/.deno/bin/", "/.local/bin/",
                                   "/.nvm/versions/", "/.volta/", "/.pyenv/versions/", "/.rbenv/versions/",
                                   "/.rustup/toolchains/", "/.sdkman/candidates/"]
    /// Apple tools that are "LOLBins" only by what they can be misused for, not tools that run code they are given.
    static let quietAppleTools: Set<String> = ["codesign", "ditto", "hdiutil", "pkgutil", "sqlite3", "base64", "openssl", "funzip"]
    static let buildFolders = ["/.build/", "/DerivedData/", "/target/debug/", "/target/release/"]

    static func kind(target: String, args: String, parent: String, facts: Facts) -> LaunchKind {
        let name = (target as NSString).lastPathComponent.lowercased()
        var tokens = SignatureBuilder.shellTokens(args)
        if !tokens.isEmpty { tokens.removeFirst() }
        if name == "security", tokens.contains(where: secretVerbs.contains) { return .readsSecrets }
        if startsAtLogin(name: name, tokens: tokens) { return .startsAtLogin }
        if isInterpreter(target), let k = scriptKind(tokens: tokens, facts: facts) { return k }
        let id = facts.identity
        if SignatureBuilder.isSwiftPMManifest(target, parent: parent, parentIsApple: facts.parentIsApple)
            || inHome(target, facts.home) && buildFolders.contains(where: target.contains) && !dropZone(target) {
            return .buildHelpers
        }
        let lolbin = SignatureBuilder.isLolbin(target)
        let apple = id?.apple == true && id?.adhoc == false && id?.valid != false || SignatureBuilder.isSealedSystem(target)
        if apple, !lolbin || quietAppleTools.contains(name) { return .appleTools }
        if !lolbin, isPackageTool(target, home: facts.home) { return .packageTools }
        if let id, !lolbin, id.signed, !id.adhoc, !id.apple, id.teamID != nil, id.valid != false, !id.missing {
            return .developerApps
        }
        if id?.untrustedCode == true, !dropZone(target) { return .unsigned }
        return .other
    }

    private static let secretVerbs: Set<String> = ["find-generic-password", "find-internet-password", "dump-keychain",
                                                   "export", "find-key", "unlock-keychain"]

    private static func startsAtLogin(name: String, tokens: [String]) -> Bool {
        switch name {
        case "launchctl": return tokens.first.map(["load", "bootstrap", "submit", "enable"].contains) ?? false
        case "crontab": return !tokens.contains("-l")
        case "defaults": return tokens.first == "write" && tokens.contains { $0.contains("loginwindow") || $0.contains("LoginItems") }
        case "osascript": return tokens.joined(separator: " ").lowercased().contains("login item")
        case "sfltool": return tokens.first == "add-item"
        default: return false
        }
    }

    /// The file an interpreter runs, where it really is. Nil for inline code, a module, nothing to run, or a relative
    /// path with no folder to read it against.
    static func scriptFile(target: String, args: String, cwd: String, home: String = NSHomeDirectory()) -> String? {
        guard isInterpreter(target) else { return nil }
        var tokens = SignatureBuilder.shellTokens(args)
        if !tokens.isEmpty { tokens.removeFirst() }
        return scriptFile(tokens: tokens, cwd: cwd, home: home)
    }

    private static let inlineFlags: Set<String> = ["-c", "-e", "-E", "--eval", "-r", "-", "-s"]

    private static func scriptFile(tokens: [String], cwd: String, home: String) -> String? {
        guard !tokens.contains(where: inlineFlags.contains), !tokens.contains("-m"),
              let script = tokens.first(where: { !$0.hasPrefix("-") }) else { return nil }
        var full = script.hasPrefix("~/") ? home + script.dropFirst() : script
        if !full.hasPrefix("/") {
            // Read against the folder it started in. Without it the script could be anywhere.
            guard cwd.hasPrefix("/") else { return nil }
            full = (cwd as NSString).appendingPathComponent(full)
        }
        return (full as NSString).standardizingPath                   // "a/../../x" is where it really is
    }

    /// An interpreter by what it runs: inline code, a file, or nothing yet decidable (an interactive shell).
    private static func scriptKind(tokens: [String], facts: Facts) -> LaunchKind? {
        if tokens.contains(where: inlineFlags.contains) { return .inlineCode }
        let home = facts.home
        guard let full = scriptFile(tokens: tokens, cwd: facts.cwd, home: home) else { return nil }
        let raw = full.hasPrefix("/tmp/") ? "/private" + full : full // standardizing drops /private
        if facts.scratch.contains(where: { raw.hasPrefix($0) || full.hasPrefix($0) }) { return .agentScratch }
        if dropZone(full) || facts.quarantined(full) { return .tempScripts }
        if isPackageTool(full, home: home) { return .packageTools }
        guard inHome(full, home), !full.hasPrefix(home + "/Library/") else { return nil }
        return facts.yours(full) ? .projectScripts : .newFolderScripts
    }

    private static func isPackageTool(_ path: String, home: String) -> Bool {
        packageRoots.contains(where: path.hasPrefix)
            || inHome(path, home) && (homePackageRoots.contains { path.hasPrefix(home + $0) } || path.contains("/node_modules/.bin/"))
    }

    private static func inHome(_ path: String, _ home: String) -> Bool { path.hasPrefix(home + "/") }
    private static func dropZone(_ path: String) -> Bool { SignatureBuilder.isDropZone(SignatureBuilder.normalize(path)) }
}
