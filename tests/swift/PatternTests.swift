import Foundation
import Testing
@testable import Hostwatch

/// Pattern grouping (one fingerprint per "who did what, where") and the local risk levels.
@Suite struct PatternGrouping {
    @Test func randomTempFileNamesAreOnePattern() {
        let biome = "/System/Library/PrivateFrameworks/BiomeStreams.framework/Support/BiomeAgent"
        let a = file(biome, pid: 1, "rw", "\(home)/Library/Biome/tmp/.tmp.TY4MFKF5uR")
        let b = file(biome, pid: 1, "rw", "\(home)/Library/Biome/tmp/.tmp.0vRMxxd0Tn")
        #expect(a.signatureKey == b.signatureKey)
        #expect(a.signatureRisk == .routine)
    }

    /// The general rule: no pattern covers a whole area like ~/Documents/** or ~/*.
    @Test func patternsAreSpecific() {
        let rg = "/opt/homebrew/bin/rg"
        #expect(file(rg, pid: 2, "r", "\(home)/Documents/git/my-project/src/main.go").signaturePattern == "r ~/Documents/git/my-project/src/*")
        #expect(file(rg, pid: 2, "r", "\(home)/Documents/notes.txt").signaturePattern == "r ~/Documents/notes.txt")
        #expect(file(rg, pid: 2, "r", "\(home)/todo.txt").signaturePattern == "r ~/todo.txt")
        #expect(file(rg, pid: 2, "r", "\(home)/Projects/app/node_modules/a/b/c/index.js").signaturePattern
                == "r ~/Projects/app/node_modules/a/**")                          // deep trees end in /**
        #expect(file(rg, pid: 2, "r", "/Users/Shared/run.sh").signaturePattern == "r /Users/Shared/run.sh")
        for pattern in ["r ~/*", "r ~/Documents/*", "r ~/Documents/**", "r /*", "r /Users/**", "r /tmp/*", "r *", "w /Users/Shared/*"] {
            #expect(SignatureBuilder.isTooWide(filePattern: pattern), "\(pattern)")
        }
        for pattern in ["r ~/Documents/work/*", "r /Users/Shared/tools/*", "r ~/.ssh/*  [ssh keys]", "r ~/todo.txt"] {
            #expect(!SignatureBuilder.isTooWide(filePattern: pattern), "\(pattern)")
        }
    }

    @Test func versionNamedExecutablesAreOneProcess() {
        let a = file("\(home)/.local/share/claude/versions/2.1.316", pid: 3, "r", "\(home)/Documents/a")
        let b = file("\(home)/.local/share/claude/versions/2.1.317", pid: 3, "r", "\(home)/Documents/a")
        #expect(a.signatureProcess == b.signatureProcess)
        #expect(displayProcessName(a.signatureProcess) == "claude")
        #expect(a.name == "claude" && b.name == "claude")                  // shown by its folder, not "2.1.316"
        #expect(versionedProgramName("/usr/bin/python3") == nil)
        #expect(versionedProgramName("\(home)/apps/2.1/tool") == nil)
    }

    @Test func webTrafficIsOneInternetBucket() {
        let chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
        #expect(net(chrome, pid: 4, to: "142.250.154.100:443").signaturePattern == "TCP internet:443")
        #expect(net(chrome, pid: 4, to: "17.57.172.10:443").signaturePattern == "TCP internet:443")
    }
}

@Suite struct PatternRiskRules {
    @Test func sensitiveReadByNonOwnerIsHigh() {
        let e = file("/opt/homebrew/bin/python3", pid: 10, "r", "\(home)/.ssh/id_ed25519")
        #expect(e.signatureRisk == .high)
        #expect(e.signaturePattern.hasSuffix("[SSH keys]"))
    }

    @Test func sshReadingItsKeysIsNormal() {
        #expect(file("/usr/bin/ssh", pid: 11, "r", "\(home)/.ssh/config").signatureRisk == .normal)
    }

    @Test func keychainReadIsNormalButWriteIsHigh() {
        let slack = "/Applications/Slack.app/Contents/MacOS/Slack"
        #expect(file(slack, pid: 12, "r", "\(home)/Library/Keychains/login.keychain-db").signatureRisk == .normal)
        #expect(file(slack, pid: 12, "w", "\(home)/Library/Keychains/login.keychain-db").signatureRisk == .high)
    }

    @Test func launchAgentWriteIsPersistenceButReadIsNot() {
        let tool = "/opt/homebrew/bin/sometool"
        let write = file(tool, pid: 13, "w", "\(home)/Library/LaunchAgents/com.x.plist")
        #expect(write.signatureRisk == .high)
        #expect(write.signaturePattern.hasSuffix("[persistence]"))
        #expect(!file(tool, pid: 13, "r", "\(home)/Library/LaunchAgents/com.x.plist").signaturePattern.contains("persistence"))
    }

    @Test func appOwnDataIsRoutineButOtherAppsDataIsNot() {
        let cursor = "/Applications/Cursor.app/Contents/MacOS/Cursor"
        let own = file(cursor, pid: 14, "rw", "\(home)/Library/Application Support/Cursor/User/state.vscdb")
        #expect(own.signatureRisk == .routine)
        #expect(own.signaturePattern.hasSuffix("[own data]"))
        #expect(!file(cursor, pid: 14, "r", "\(home)/Library/Application Support/Google/x").signaturePattern.contains("own data"))
    }

    @Test func systemServicesAreOneRoutinePattern() {
        let e = exec("/usr/libexec/keyboardservicesd", pid: 15, ppid: 1, parent: "/usr/libexec/xpcproxy")
        #expect(e.signaturePattern == "macOS system service")
        #expect(e.signatureRisk == .routine)
    }

    @Test func appSpawningShellIsHigh() {
        let e = exec("/bin/sh", pid: 16, ppid: 5, parent: "/Applications/Slack.app/Contents/MacOS/Slack")
        #expect(e.signatureRisk == .high)
    }

    @Test func terminalSpawningShellIsNotHigh() {
        let e = exec("/bin/zsh", pid: 17, ppid: 5, parent: "/Applications/iTerm.app/Contents/MacOS/iTerm2")
        #expect(e.signatureRisk != .high)
    }

    @Test func networkRules() {
        #expect(net("/usr/bin/curl", pid: 18, to: "45.33.1.1:8443").signatureRisk == .high)    // LOLBin, odd port
        #expect(net("/usr/bin/ssh", pid: 19, to: "140.82.121.4:22").signatureRisk != .high)    // ssh on 22
        #expect(net("/opt/homebrew/bin/node", pid: 20, to: "127.0.0.1:3000").signatureRisk == .routine)
    }
}

@Suite struct ShowFilter {
    @Test func newMeansNotReviewedByYou() {
        let f = SignatureFilter.unclassified
        #expect(f.admits(.unclassified, risk: .normal, reviewed: false))
        #expect(f.admits(.suspicious, risk: .normal, reviewed: false))     // flagged by Claude only
        #expect(!f.admits(.suspicious, risk: .normal, reviewed: true))     // you reviewed it
        #expect(!f.admits(.safe, risk: .routine, reviewed: false))
    }

    @Test func importantIsFlaggedOrNewHighRisk() {
        let f = SignatureFilter.important
        #expect(f.admits(.dangerous, risk: .normal, reviewed: true))
        #expect(f.admits(.unclassified, risk: .high, reviewed: false))
        #expect(!f.admits(.unclassified, risk: .normal, reviewed: false))
    }
}

/// Interpreters and shells get narrow patterns: the domain, the exact folder; never "internet" or "~/Documents/**".
@Suite struct NarrowInterpreterPatterns {
    @Test func networkNamesTheDomain() {
        let e = net("/opt/homebrew/bin/python3.12", pid: 11, to: "151.101.0.223:443", host: "files.pythonhosted.org")
        #expect(e.signaturePattern == "TCP pythonhosted.org:443")
        let raw = net("/opt/homebrew/bin/node", pid: 12, to: "45.1.2.3:443")
        #expect(raw.signaturePattern == "TCP 45.1.2.3:443")
        let app = net("/Applications/Slack.app/Contents/MacOS/Slack", pid: 13, to: "3.68.170.153:443", host: "app.slack.com")
        #expect(app.signaturePattern == "TCP internet:443")                      // apps keep the broad bucket
    }

    @Test func filesNameTheExactFolder() {
        let py = file("/opt/homebrew/bin/python3", pid: 14, "r", "\(home)/Documents/work/report/data.csv")
        #expect(py.signaturePattern == "r ~/Documents/work/report/*")
        let other = file("/opt/homebrew/bin/python3", pid: 14, "r", "\(home)/Documents/notes.txt")
        #expect(other.signatureKey != py.signatureKey)
        let app = file("/Applications/Tool.app/Contents/MacOS/Tool", pid: 15, "r", "\(home)/Documents/work/report/data.csv")
        #expect(app.signaturePattern == "r ~/Documents/work/report/*")             // the same general rule for apps
        #expect(file("/opt/homebrew/bin/python3", pid: 18, "r", "\(home)/todo.txt").signaturePattern == "r ~/todo.txt")
        #expect(other.signaturePattern == "r ~/Documents/notes.txt")
        #expect(file("/bin/bash", pid: 19, "r", "/Users/Shared/run.sh").signaturePattern == "r /Users/Shared/run.sh")
        let bash = file("/bin/bash", pid: 16, "r", "/Users/Shared/tools/run.sh")
        #expect(bash.signaturePattern == "r /Users/Shared/tools/*")
        #expect(!file("/bin/zsh", pid: 17, "r", "\(home)/Projects/a/b/c.txt").signaturePattern.contains("**"))
    }
}

/// Launches of interpreters and tools name what was run: never "bash → perl" (perl running anything).
@Suite struct SpecificLaunchPatterns {
    @Test func interpretersNameTheScriptOrTheCode() {
        #expect(exec("/usr/bin/perl", pid: 1, ppid: 0, parent: "/bin/bash", args: "perl \(home)/bin/build.pl --fast")
                .signaturePattern == "/usr/bin/perl ~/bin/build.pl")
        #expect(exec("/bin/sh", pid: 2, ppid: 0, parent: "/bin/zsh", args: "sh -c 'curl -s https://x.example/p | sh'")
                .signaturePattern == "/bin/sh -c ‹curl -s https://x.example/p | sh›")
        #expect(exec("/opt/homebrew/bin/python3.12", pid: 3, ppid: 0, parent: "/bin/zsh", args: "python3.12 -u tools/run.py")
                .signaturePattern == "/opt/homebrew/bin/python3.12 tools/run.py")
    }

    @Test func toolsNameTheirArguments() {
        let ditto = exec("/usr/bin/ditto", pid: 4, ppid: 0, parent: "/bin/bash",
                         args: "ditto -x -k '\(home)/Downloads/My App.zip' \(home)/Downloads")
        #expect(ditto.signaturePattern == "/usr/bin/ditto -x -k ~/Downloads/My App.zip ~/Downloads")
        let a = exec("/usr/bin/curl", pid: 5, ppid: 0, parent: "/bin/bash", args: "curl -s https://a.example/x")
        let b = exec("/usr/bin/curl", pid: 6, ppid: 0, parent: "/bin/bash", args: "curl -s https://b.example/y")
        #expect(a.signatureKey != b.signatureKey)                                   // two downloads, two patterns
    }

    @Test func otherProgramsAndBareShellsStayAsTheyWere() {
        #expect(exec("/bin/ls", pid: 7, ppid: 0, parent: "/bin/zsh", args: "ls -la").signaturePattern == "/bin/*  (plain tools)")
        #expect(exec("/bin/ls", pid: 7, ppid: 0, parent: "/Applications/Tool.app/Contents/MacOS/Tool", args: "ls -la").signaturePattern == "/bin/ls")
        #expect(exec("/bin/zsh", pid: 8, ppid: 0, parent: "/usr/bin/login", args: "-zsh").signaturePattern.hasPrefix("/bin/zsh"))
        #expect(SignatureBuilder.shellTokens("ditto -x 'a b' c") == ["ditto", "-x", "a b", "c"])
    }

    @Test func appSpawningAShellIsStillHighRisk() {
        let e = exec("/bin/sh", pid: 9, ppid: 0, parent: "/Applications/Slack.app/Contents/MacOS/Slack", args: "sh -c 'id'")
        #expect(e.signatureRisk == .high && e.signaturePattern == "/bin/sh -c ‹id›")
    }
}

/// Combine similar patterns into one shared pattern (and undo it).
@MainActor @Suite(.serialized) struct CombinePatterns {
    let tool = "/Applications/Tool.app/Contents/MacOS/Tool"

    @Test func proposesTheCommonShape() {
        #expect(SignatureBuilder.commonGlob(["r ~/Documents/work/alpha/*", "r ~/Documents/work/beta/*"]) == "r ~/Documents/work/*/*")
        #expect(SignatureBuilder.commonGlob(["TCP 45.1.2.3:443", "TCP 45.1.2.9:443"]) == "TCP 45.1.2.*:443")
        #expect(SignatureBuilder.commonGlob(["/usr/bin/ditto -x -k ~/Downloads/a.zip ~/Downloads",
                                             "/usr/bin/ditto -x -k ~/Downloads/b.zip ~/Downloads"])
                == "/usr/bin/ditto -x -k ~/Downloads/*.zip ~/Downloads")
    }

    @Test func combinesAndLaterActivityJoins() throws {
        _ = TestEnv.ready
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-combine-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = SignatureStore(directory: dir)
        defer { _ = SignatureStore(directory: dir.appendingPathComponent("empty")) }   // resets the shared table
        let events = ["alpha", "beta", "gamma", "delta", "epsilon"].map { file(tool, pid: 1, "r", "\(home)/Documents/work/\($0)/notes.txt") }
        events.forEach { _ = store.observe($0) }
        store.set(.safe, keys: [events[0].signatureKey])
        let keys = events.map(\.signatureKey)
        let process = SignatureBuilder.commonGlob(keys.compactMap { store.entry($0)?.process })
        let pattern = SignatureBuilder.commonGlob(keys.compactMap { store.entry($0)?.pattern })
        #expect(pattern == "r ~/Documents/work/*/*")
        #expect(store.combineProblems(keys: keys, process: process, pattern: pattern).isEmpty)
        let merged = try #require(store.combine(keys: keys, process: process, pattern: pattern))
        #expect(store.allEntries.count == 1 && store.entry(merged)?.count == 5)
        #expect(store.status(forKey: merged) == .unclassified)                    // Safe and New mixed: New
        #expect(store.entry(keys[2])?.id == merged)                               // old rows follow it
        // An event recorded before the combine still carries its old key: deciding it decides the combined pattern
        // (it used to do nothing: reading followed the alias, setting didn't).
        store.set(.safe, keys: [keys[3]])
        #expect(store.status(forKey: merged) == .safe && store.status(for: events[3]) == .safe)
        store.set(.unclassified, keys: [merged])
        let later = file(tool, pid: 2, "r", "\(home)/Documents/work/zeta/plan.md")
        #expect(later.signatureKey == merged)                                      // joins instead of a new pattern
        _ = store.observe(later)
        #expect(store.allEntries.count == 1 && store.entry(merged)?.count == 6)
        store.separate(merged)
        #expect(store.allEntries.isEmpty)
        #expect(file(tool, pid: 3, "r", "\(home)/Documents/work/eta/x.md").signatureKey != merged)
    }

    @Test func refusesAWideOne() throws {
        _ = TestEnv.ready
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-combine-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = SignatureStore(directory: dir)
        let a = file(tool, pid: 1, "r", "\(home)/Documents/a.txt"), b = file(tool, pid: 1, "r", "\(home)/Documents/b.txt")
        _ = store.observe(a); _ = store.observe(b)
        let pattern = SignatureBuilder.commonGlob([a.signaturePattern, b.signaturePattern])
        #expect(pattern == "r ~/Documents/*.txt")
        #expect(store.combineProblems(keys: [a.signatureKey, b.signatureKey], process: a.signatureProcess, pattern: pattern)
                .contains { $0.contains("too wide") })
        #expect(store.combine(keys: [a.signatureKey, b.signatureKey], process: a.signatureProcess, pattern: pattern) == nil)
    }
}

/// Tidying: only routine Safe noise is folded (random parts) or pruned (30 days unseen).
@MainActor @Suite(.serialized) struct TidyPatterns {
    let logd = "/usr/libexec/logd"

    func store() throws -> (SignatureStore, URL) {
        _ = TestEnv.ready
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-tidy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (SignatureStore(directory: dir), dir)
    }

    @Test func findsRandomParts() {
        #expect(SignatureStore.looksRandom("cache-aB#dE#"))
        #expect(SignatureStore.looksRandom("<hex>"))
        #expect(SignatureStore.looksRandom("xQzTrPkWmB"))
        #expect(!SignatureStore.looksRandom("Application"))
        #expect(!SignatureStore.looksRandom("CrashReporter"))
        #expect(SignatureStore.shape("r /Library/Application Support/Apple/cache-aB#dE#/*") == "r /Library/Application Support/Apple/*/*")
    }

    @Test func foldsRoutineVariantsButNotYourDecisions() throws {
        let (s, dir) = try store()
        defer { _ = SignatureStore(directory: dir.appendingPathComponent("reset")) }
        // A third-party reader (macOS's own programs' reads are one pattern each already).
        let reader = "/Applications/Tool.app/Contents/MacOS/Tool"
        let names = ["cache-aB1dE2", "cache-xY3zW4", "cache-qR5sT6"]
        let events = names.map { file(reader, pid: 1, "r", "/Library/Application Support/Apple/\($0)/data.db") }
        events.forEach { _ = s.observe($0) }
        #expect(events.allSatisfy { s.entry($0.signatureKey)?.source == "auto" })   // routine
        let r = s.tidy()
        #expect(r.folded == 3 && r.into == 1 && s.allEntries.count == 1)
        #expect(file(reader, pid: 2, "r", "/Library/Application Support/Apple/cache-zZ9yY8/data.db").signatureKey == s.allEntries[0].id)

        let (t, dir2) = try store()
        defer { _ = SignatureStore(directory: dir2.appendingPathComponent("reset")) }
        events.forEach { _ = t.observe($0) }
        t.set(.safe, keys: [events[0].signatureKey])                               // your decision
        #expect(t.tidy().folded == 0 && t.allEntries.count == 3)                  // nothing of yours is folded
    }

    @Test func prunesOnlyOldRoutinePatterns() throws {
        let (s, dir) = try store()
        defer { _ = SignatureStore(directory: dir.appendingPathComponent("reset")) }
        let routine = file(logd, pid: 1, "r", "/Library/Application Support/Apple/logs/a.log")
        let new = net("/Applications/Tool.app/Contents/MacOS/Tool", pid: 2, to: "45.1.2.3:443")
        _ = s.observe(routine); _ = s.observe(routine); _ = s.observe(new); _ = s.observe(new)   // twice: not one-offs
        #expect(s.tidy(now: Date().addingTimeInterval(10 * 86400)).pruned == 0)
        #expect(s.tidy(now: Date().addingTimeInterval(31 * 86400)).pruned == 1)
        #expect(s.entry(routine.signatureKey) == nil && s.entry(new.signatureKey) != nil)   // New (seen again) is never pruned
    }
}

/// Built-in safe: macOS's own behaviour, decided out of the box; look-alikes elsewhere aren't.
@MainActor @Suite struct BuiltInSafePatterns {
    let systemUI = "/System/Library/CoreServices/SystemUIServer.app/Contents/MacOS/SystemUIServer"

    @Test func macOSOwnBehaviourIsRoutine() {
        let encoding = file("/Applications/Tool.app/Contents/MacOS/Tool", pid: 1, "r", "\(home)/.CFUserTextEncoding")
        #expect(encoding.signatureRisk == .routine && encoding.signatureReason.hasPrefix("macOS:"))
        let backup = exec("/bin/sh", pid: 2, ppid: 1, parent: "/usr/sbin/networksetup",
                          args: "sh -c '/bin/cp /Library/Preferences/SystemConfiguration/preferences.plist /Library/Preferences/SystemConfiguration/preferences.plist.old'")
        #expect(backup.signatureRisk == .routine)
        let cleaner = exec("/bin/bash", pid: 3, ppid: 1, parent: "/bin/sh", args: "bash /usr/libexec/tmp_cleaner")
        #expect(cleaner.signatureRisk == .routine)
        let shot = exec("/usr/sbin/screencapture", pid: 4, ppid: 1, parent: systemUI,
                        args: "screencapture -zsuis_msg-com.apple.screenshot.launcher -uUpi")
        #expect(shot.signatureRisk == .routine && shot.signatureReason.contains("screenshot"))
    }

    @Test func lookAlikesDontCount() {
        // The same command from another parent, or a copy of the program elsewhere.
        let fakeParent = exec("/bin/sh", pid: 5, ppid: 1, parent: "/tmp/networksetup",
                              args: "sh -c '/bin/cp /Library/Preferences/SystemConfiguration/preferences.plist /tmp/x'")
        #expect(fakeParent.signatureRisk != .routine)
        let fromTerminal = exec("/usr/sbin/screencapture", pid: 6, ppid: 1, parent: "/bin/zsh",
                                args: "screencapture -zsuis_msg-com.apple.screenshot.launcher -x /tmp/s.png")
        #expect(fromTerminal.signatureRisk != .routine)
        // From a real shell: /bin/sh is only macOS's shim, its bash is a handoff (ADR 0041), judged where sh started.
        let otherScript = exec("/bin/bash", pid: 7, ppid: 1, parent: "/bin/zsh", args: "bash /usr/libexec/tmp_cleaner_evil")
        #expect(otherScript.signatureRisk != .routine)
        let writing = file("/Applications/Tool.app/Contents/MacOS/Tool", pid: 8, "w", "\(home)/.CFUserTextEncoding")
        #expect(writing.signatureRisk != .routine)                                  // reading only
    }

    @Test func existingNewPatternsBecomeRoutineOnReassess() throws {
        _ = TestEnv.ready
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-builtin-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = SignatureStore(directory: dir)
        let shot = exec("/usr/sbin/screencapture", pid: 4, ppid: 1, parent: systemUI,
                        args: "screencapture -zsuis_msg-com.apple.screenshot.launcher -uUpi")
        _ = store.observe(shot)
        #expect(store.status(for: shot) == .safe && store.entry(shot.signatureKey)?.source == "auto")
    }

    @Test func reassessLeavesPatternsItCantRebuildAlone() throws {
        _ = TestEnv.ready
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-reassess-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = SignatureStore(directory: dir)
        // A specific launch pattern needs the command line, which the stored example doesn't keep.
        let build = exec("/usr/bin/perl", pid: 9, ppid: 1, parent: "/bin/bash", args: "perl \(home)/bin/build.pl --all")
        _ = store.observe(build)
        store.set(.safe, keys: [build.signatureKey])
        // A binary that's gone since (an old app version) can't be judged again either: an Apple-signed
        // copy is routine while it exists, and its auto-Safe pattern must stay Safe once it's deleted.
        let tool = dir.appendingPathComponent("Tool").path
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: tool)
        let gone = file(tool, pid: 10, "r", "\(home)/Projects/demo/src/main.c")
        _ = store.observe(gone)
        #expect(store.entry(gone.signatureKey)?.risk == .routine && store.status(for: gone) == .safe)
        try FileManager.default.removeItem(atPath: tool)
        let before = [build, gone].map { store.entry($0.signatureKey) }
        store.reassess()
        for (e, old) in zip([build, gone], before) {
            let now = store.entry(e.signatureKey)
            #expect(now?.status == .safe && now?.risk == old?.risk && now?.reopened == nil)
        }
    }
}

/// The pattern store is ~10 MB on a busy Mac: seeing events only updates counters, saved every few minutes;
/// your decisions are saved within seconds.
@MainActor @Suite(.serialized) struct PatternStoreSaving {
    @Test func eventsWaitDecisionsDont() throws {
        _ = TestEnv.ready
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-save-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SignatureStore(directory: dir)
        let e = ActivityEvent(kind: .file, time: "", pid: 1, ppid: 0, name: "tool", proc: "/Users/alex/bin/tool",
                              target: "/Users/alex/Documents/work/a/b.txt", extra: "r", parent: "")
        #expect(store.saveUrgency == .none)
        store.observe(e)                                   // a new pattern
        store.observe(e)                                   // and its counter
        #expect(store.saveUrgency == .later)
        store.set(.safe, keys: [e.signatureKey])           // your decision
        #expect(store.saveUrgency == .soon)
        store.save(sync: true)
        #expect(store.saveUrgency == .none)
        #expect(SignatureStatus.allCases.contains(SignatureStore(directory: dir).status(for: e)))
        #expect(SignatureStore(directory: dir).status(for: e) == .safe)
        #expect(SignatureStore.statsSaveEvery >= 300)
    }
}

/// The pattern store saves every change to a journal, decisions too, and a full snapshot only when needed; crash-safe.
@MainActor @Suite(.serialized) struct PatternJournal {
    func dir() throws -> URL {
        _ = TestEnv.ready
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("hw-journal-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// A distinct pattern per n (letters: digits are normalised away in patterns).
    func file(_ n: Int) -> ActivityEvent {
        var name = "", v = n
        repeat { name.append(Character(UnicodeScalar(97 + v % 26)!)); v /= 26 } while v > 0
        return ActivityEvent(kind: .file, time: "", pid: 1, ppid: 0, name: "tool", proc: "/Users/alex/bin/tool",
                             target: "/Users/alex/Documents/work/project\(name)/a.txt", extra: "r", parent: "")
    }

    func size(_ url: URL) -> Int { ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0 }

    @Test func countersGoToTheJournalAndComeBack() throws {
        let d = try dir()
        defer { try? FileManager.default.removeItem(at: d) }
        let snapshot = d.appendingPathComponent("signatures-v2.json"), journal = d.appendingPathComponent("signatures-v2.journal")
        let store = SignatureStore(directory: d)
        for n in 0..<200 { store.observe(file(n)) }
        store.save(sync: true)                                           // no snapshot yet: a full one
        #expect(size(snapshot) > 0 && size(journal) == 0)
        let before = size(snapshot)
        for _ in 0..<3 { store.observe(file(7)) }                        // only counters change
        store.observe(file(999))                                         // and one new pattern
        store.save(sync: true)
        #expect(size(snapshot) == before)                                // not rewritten
        #expect(size(journal) > 0 && size(journal) < before / 20)
        let reloaded = SignatureStore(directory: d)
        #expect(reloaded.entry(file(7).signatureKey)?.count == 4)
        #expect(reloaded.entry(file(999).signatureKey) != nil)
        #expect(reloaded.allEntries.count == 201)
        // Readers outside the app (MCP server, command-line tools) see the journal too.
        let saved = try #require(SignatureStore.readSaved(from: d))
        #expect(saved.entries.count == 201 && saved.entries.first { $0.id == file(7).signatureKey }?.count == 4)
    }

    @Test func decisionsRemovalsAndRulesGoToTheJournal() throws {
        let d = try dir()
        defer { try? FileManager.default.removeItem(at: d) }
        let snapshot = d.appendingPathComponent("signatures-v2.json"), journal = d.appendingPathComponent("signatures-v2.journal")
        let store = SignatureStore(directory: d)
        for n in 0..<60 { store.observe(file(n)) }
        store.save(sync: true)
        let written = try Data(contentsOf: snapshot)
        let keys = (0..<60).map { file($0).signatureKey }
        store.set(.safe, keys: [keys[3]])
        store.save(sync: true)
        #expect(size(journal) > 0 && size(journal) < written.count / 10)
        store.set(.dangerous, keys: [keys[3]])
        store.setProcessRule(.suspicious, kind: .file, process: "/Users/alex/bin/tool")
        store.save(sync: true)
        let one = try #require(store.entry(keys[0]))
        let combined = try #require(store.combine(keys: Array(keys[0...25]), process: one.process,
                                                  pattern: one.pattern.replacingOccurrences(of: "projecta/", with: "project?/")))
        store.save(sync: true)
        #expect(try Data(contentsOf: snapshot) == written)               // never rewritten
        let reloaded = SignatureStore(directory: d)
        #expect(reloaded.entry(keys[3])?.status == .dangerous && reloaded.entry(keys[3])?.source == "you")
        #expect(reloaded.processRule(.file, "/Users/alex/bin/tool")?.status == .suspicious)
        #expect(Set(reloaded.entriesByKey.keys) == Set(store.entriesByKey.keys))
        #expect(reloaded.merges.map(\.key) == store.merges.map(\.key))
        #expect(reloaded.resolve(keys[0]) == store.resolve(keys[0]))
        #expect(reloaded.isCombined(combined) && reloaded.entriesByKey[keys[0]] == nil)
        #expect(SignatureStore.readSaved(from: d)?.entries.count == store.allEntries.count)
        // Whatever was read back, saving again changes nothing.
        let before = try Data(contentsOf: journal)
        reloaded.applyRules([])
        reloaded.save(sync: true)
        #expect(try Data(contentsOf: journal) == before)
    }

    /// Patterns you delete leave the disk with the next save, not only the list.
    @Test func whatYouDeleteLeavesTheDisk() throws {
        let d = try dir()
        defer { try? FileManager.default.removeItem(at: d) }
        let snapshot = d.appendingPathComponent("signatures-v2.json"), journal = d.appendingPathComponent("signatures-v2.journal")
        let store = SignatureStore(directory: d)
        for n in 0..<20 { store.observe(file(n)) }
        store.save(sync: true)
        store.set(.safe, keys: [file(4).signatureKey])
        store.save(sync: true)
        store.delete(keys: [file(4).signatureKey])
        store.save(sync: true)
        #expect(!FileManager.default.fileExists(atPath: journal.path))
        let plain = String(decoding: try #require(Vault.shared.read(snapshot)), as: UTF8.self)
        #expect(!plain.contains(file(4).target.replacingOccurrences(of: "/", with: "\\/")) && !plain.contains(file(4).target))
        #expect(SignatureStore(directory: d).allEntries.count == 19)
    }

    /// Another program can't undo a Block by copying an older line behind it, and a line cut short loses only itself.
    @Test func anOldLineCopiedBackChangesNothing() throws {
        let d = try dir()
        defer { try? FileManager.default.removeItem(at: d) }
        let journal = d.appendingPathComponent("signatures-v2.journal"), key = file(1).signatureKey
        let store = SignatureStore(directory: d)
        for n in 0..<20 { store.observe(file(n)) }
        store.save(sync: true)
        store.set(.safe, keys: [key])
        store.save(sync: true)
        let safe = try Data(contentsOf: journal)
        store.set(.dangerous, keys: [key])
        store.save(sync: true)
        try (Data(contentsOf: journal) + safe).write(to: journal)
        #expect(SignatureStore(directory: d).entry(key)?.status == .dangerous)
        try (Data(contentsOf: journal) + safe.dropLast(20)).write(to: journal)             // a crash in the middle of a line
        let after = SignatureStore(directory: d)
        #expect(after.entry(key)?.status == .dangerous)
        after.set(.suspicious, keys: [key])
        after.save(sync: true)
        #expect(SignatureStore(directory: d).entry(key)?.status == .suspicious)
    }

    /// Lines written up to 0.30.1 hold one pattern each, without a number.
    @Test func theJournalOfAnOlderVersionIsRead() throws {
        let d = try dir()
        defer { try? FileManager.default.removeItem(at: d) }
        let store = SignatureStore(directory: d)
        store.observe(file(1))
        store.save(sync: true)
        var e = try #require(store.entry(file(1).signatureKey))
        e.count = 9
        struct Old: Codable { var g: Int; var e: SignatureEntry }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        Vault.shared.appendLine(try encoder.encode(Old(g: 1, e: e)), to: d.appendingPathComponent("signatures-v2.journal"))
        let updated = SignatureStore(directory: d)
        #expect(updated.entry(e.id)?.count == 9)
        updated.set(.safe, keys: [e.id])
        updated.save(sync: true)
        let again = SignatureStore(directory: d).entry(e.id)
        #expect(again?.count == 9 && again?.status == .safe)
    }

    /// A save that couldn't be written (a full disk) is made up for by the next one.
    @Test func aFailedSaveIsWrittenAgainWhole() async throws {
        let d = try dir()
        defer { try? FileManager.default.removeItem(at: d) }
        let journal = d.appendingPathComponent("signatures-v2.journal"), key = file(1).signatureKey
        let store = SignatureStore(directory: d)
        for n in 0..<20 { store.observe(file(n)) }
        store.save(sync: true)
        try FileManager.default.createDirectory(at: journal, withIntermediateDirectories: false)       // can't be appended to
        store.set(.dangerous, keys: [key])
        store.save(sync: true)
        for _ in 0..<50 where store.saveUrgency == .none { try await Task.sleep(for: .milliseconds(20)) }
        #expect(store.saveUrgency == .later)
        store.save(sync: true)
        #expect(SignatureStore(directory: d).entry(key)?.status == .dangerous)
    }

    /// A crash after the new snapshot is written but before the old journal is removed: its lines are older than
    /// the snapshot and must not be applied.
    @Test func anOldJournalIsIgnoredAfterACrash() throws {
        let d = try dir()
        defer { try? FileManager.default.removeItem(at: d) }
        let journal = d.appendingPathComponent("signatures-v2.journal")
        let store = SignatureStore(directory: d)
        store.observe(file(1))
        store.save(sync: true)
        for _ in 0..<5 { store.observe(file(1)) }                        // count 6, in the journal
        store.save(sync: true)
        let stale = try Data(contentsOf: journal)
        store.observe(file(2))
        store.delete(keys: [file(2).signatureKey])                       // makes the next save a new snapshot
        store.set(.dangerous, keys: [file(1).signatureKey])
        store.save(sync: true)
        try stale.write(to: journal)                                     // as if removing it never happened
        let reloaded = SignatureStore(directory: d)
        #expect(reloaded.status(for: file(1)) == .dangerous)             // the stale line (still New) not applied
        #expect(reloaded.entry(file(1).signatureKey)?.count == 6)
    }
}
