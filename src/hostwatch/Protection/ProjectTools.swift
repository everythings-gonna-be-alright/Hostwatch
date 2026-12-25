import Foundation

/// Your projects' own tools (ADR 0050). In a place you protect, a repository of yours is worked on by its tools: your
/// shells and git, your coding agent, the toolchain inside the project and the language toolchains you installed.
/// They read and change its files without a question. Anyone else is asked, and so is everyone for the project's
/// secrets and for what runs code later (`.git`'s hooks and config, by anything but git).
enum ProjectTools {
    /// What the rule needs from the disk, as seams for tests.
    struct Facts: Sendable {
        var home = NSHomeDirectory()
        /// The repository a file is in, when it's yours (ADR 0043: you committed there, or it's been here a week).
        var yours: @Sendable (String) -> String? = ProjectTools.yourRepository
        var quarantined: @Sendable (String) -> Bool = ScriptFolders.quarantined
        var isFolder: @Sendable (String) -> Bool = { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: $0, isDirectory: &d) && d.boolValue }
        /// A Homebrew program carries its formula's install record.
        var brewed: @Sendable (String) -> Bool = ProjectTools.brewed
        /// A program in your home folder, where anything running as you can write: signed by a developer, or
        /// untouched for a week.
        var settled: @Sendable (String) -> Bool = ProjectTools.settled
    }

    enum Tool: Equatable { case shell, git, agent, toolchain, project }

    /// Why the open goes on, or nil when it's asked as before.
    static func expected(program: String, file: String, writes: Bool, place: CustomPlace, facts: Facts = Facts()) -> String? {
        guard place.projects, !isSecret(file), let tool = tool(program, facts: facts) else { return nil }
        // Up the tree from wherever it runs (node looks for package.json in every folder above): a project's own tool
        // only above its own project.
        if !writes, let folder = lookupFolder(file, facts: facts), tool != .project || program.hasPrefix(folder + "/") {
            return "a folder or settings file your tools look up"
        }
        // A folder inside a repository that you protect on its own is yours to guard: only a repository the place holds.
        guard let root = facts.yours(file), place.covers(root) else { return nil }
        if tool == .project, !program.hasPrefix(root + "/") { return nil }       // another project's own tools
        if writes, tool != .git, file.contains("/.git/") || file.hasSuffix("/.git") { return nil }
        return "\((root as NSString).lastPathComponent)'s own tools"
    }

    /// Which kind of project tool a program is, from where it's installed. Nil for anything else: an app, a program
    /// from temp or Downloads or carrying the downloaded mark, a network tool (curl), osascript.
    static func tool(_ program: String, facts: Facts) -> Tool? {
        guard program.hasPrefix("/"), !SignatureBuilder.isDropZone(SignatureBuilder.normalize(program)) else { return nil }
        let name = (program as NSString).lastPathComponent
        let home = facts.home
        let tool: Tool?
        if CodingAgent.of(program) != nil {
            tool = agentHomes.contains { program.hasPrefix(home + $0) } && facts.settled(program) || installed(program, facts: facts) ? .agent : nil
        } else if name == "git" {
            tool = installed(program, facts: facts) ? .git : nil
        } else if shells.contains(name) {
            tool = installed(program, facts: facts) ? .shell : nil
        } else if insideProject(program, home: home) {
            tool = .project
        } else if SignatureBuilder.isLolbin(program) && (!LaunchKinds.isInterpreter(program) || drivesApps.contains(name)) {
            tool = nil                                                            // curl, nc, osascript: never by place
        } else {
            tool = installed(program, facts: facts) ? .toolchain : nil
        }
        guard let tool, !facts.quarantined(program) else { return nil }
        return tool
    }

    /// Interpreters that drive other apps and dialogs, not a project's code.
    static let drivesApps: Set<String> = ["osascript", "osacompile", "expect"]
    static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "tcsh", "csh", "fish", "nu"]
    /// Where coding agents install themselves in your home folder.
    static let agentHomes = ["/.local/share/claude/versions/", "/.local/share/cursor-agent/versions/", "/.claude/local/"]
    /// Apple's developer tools, writable only by an administrator.
    static let appleDeveloper = ["/Library/Developer/CommandLineTools/", "/Applications/Xcode.app/Contents/Developer/",
                                 "/Applications/Xcode-beta.app/Contents/Developer/"]

    /// macOS's own, Apple's developer tools, or a package manager's (Homebrew with its install record, one in your home
    /// folder when it's settled).
    static func installed(_ program: String, facts: Facts) -> Bool {
        if SignatureBuilder.isSealedSystem(program) || appleDeveloper.contains(where: program.hasPrefix) { return true }
        if LaunchKinds.packageRoots.contains(where: program.hasPrefix) { return facts.brewed(program) }
        return LaunchKinds.homePackageRoots.contains { program.hasPrefix(facts.home + $0) } && facts.settled(program)
    }

    /// Developer ID signed, or the file unchanged for a week. The change time, unlike the dates a program can set on
    /// its own file, starts again with every write, rename or date change.
    @Sendable static func settled(_ program: String) -> Bool {
        if let id = SigningCache.shared.identity(program), id.signed, !id.adhoc, id.valid != false, id.teamID != nil { return true }
        return unchangedForAWeek(program)
    }

    static func unchangedForAWeek(_ file: String, now: Date = Date()) -> Bool {
        var s = stat()
        guard stat(file, &s) == 0 else { return false }
        return SigningCache.settled(Date(timeIntervalSince1970: TimeInterval(s.st_ctimespec.tv_sec)), now: now)
    }

    /// A program the project carries: its packages' binaries, its virtual environment, its builds.
    static func insideProject(_ program: String, home: String) -> Bool {
        program.hasPrefix(home + "/") && ["/node_modules/", "/.venv/", "/venv/", "/.build/", "/target/debug/", "/target/release/",
                                          "/vendor/bin/", "/.gradle/", "/build/"].contains(where: program.contains)
    }

    /// A Homebrew program resolves into its formula's keg, which holds Homebrew's install record.
    @Sendable static func brewed(_ program: String) -> Bool {
        let real = (program as NSString).resolvingSymlinksInPath
        guard let r = real.range(of: "/Cellar/") else { return false }
        let parts = real[r.upperBound...].split(separator: "/", maxSplits: 2)
        guard parts.count >= 2 else { return false }
        let keg = String(real[..<r.upperBound]) + parts[0] + "/" + parts[1]
        return FileManager.default.fileExists(atPath: keg + "/INSTALL_RECEIPT.json")
    }

    /// The repository holding a file, or the file itself when it's one, when it's yours.
    @Sendable static func yourRepository(_ file: String) -> String? {
        let root = FileManager.default.fileExists(atPath: file + "/.git") ? file : ScriptFolders.repository(of: file)
        guard let root else { return nil }
        return ScriptFolders.shared.look(root + "/.git").yours ? root : nil
    }

    // MARK: What stays a question

    /// Files a tool looks for in the folders above a project: reading one says nothing about its contents.
    static let lookups: Set<String> = ["package.json", "tsconfig.json", "jsconfig.json", ".editorconfig", ".gitignore",
                                       "pyproject.toml", "setup.cfg", "go.mod", "go.work", "Cargo.toml", ".nvmrc",
                                       ".node-version", ".python-version", ".tool-versions", "deno.json", "bunfig.toml"]

    /// The folder a lookup is in: a folder's listing (names, not contents), or a settings file tools look for up
    /// the tree. Nil for anything else.
    static func lookupFolder(_ file: String, facts: Facts) -> String? {
        if lookups.contains((file as NSString).lastPathComponent) { return (file as NSString).deletingLastPathComponent }
        return facts.isFolder(file) ? file : nil
    }

    private static let secretNames: Set<String> = [".envrc", ".npmrc", ".pypirc", ".netrc", ".git-credentials", ".htpasswd",
                                                   "credentials", "credentials.json", "secrets.json", "secrets.yml",
                                                   "secrets.yaml", "auth.json", "terraform.tfstate"]
    private static let secretExtensions: Set<String> = ["pem", "key", "p12", "pfx", "p8", "jks", "keystore", "ppk", "kdbx",
                                                        "tfstate", "tfvars", "gpg", "asc", "mobileprovision"]
    private static let sampleEnv: Set<String> = ["example", "sample", "template", "dist", "defaults"]
    private static let secretFolders = ["/.ssh/", "/.aws/", "/.gnupg/", "/secrets/", "/.secrets/"]

    /// A project's secrets: env files, keys, certificates, tokens, infrastructure state. Always asked.
    static func isSecret(_ file: String) -> Bool {
        let name = (file as NSString).lastPathComponent.lowercased()
        if secretFolders.contains(where: file.contains) || secretNames.contains(name) { return true }
        if name == ".env" { return true }
        if name.hasPrefix(".env.") { return !sampleEnv.contains(String(name.dropFirst(5))) }
        if ["id_rsa", "id_dsa", "id_ecdsa", "id_ed25519"].contains(where: name.hasPrefix) { return !name.hasSuffix(".pub") }
        if name.hasPrefix("service-account") && name.hasSuffix(".json") { return true }
        return secretExtensions.contains((name as NSString).pathExtension)
    }
}
