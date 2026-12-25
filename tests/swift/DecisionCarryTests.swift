import Foundation
import Testing
@testable import Hostwatch

/// Your decision counts where the same thing comes back under another name (ADR 0048).
@MainActor @Suite struct DecisionCarryAcrossStarters {
    let guardScript = NSHomeDirectory() + "/.claude/rm-guard/c4c4260f0020c25f617c8b782c85aef9/rm"

    func store() -> SignatureStore {
        SignatureStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("carry-\(UUID().uuidString)"))
    }

    /// `/bin/sh <the guard> -f`, started by `parent`.
    func launch(from parent: String) -> ActivityEvent {
        ActivityEvent(kind: .exec, time: "12:00:00", pid: 30, ppid: 20, name: "sh", proc: "/bin/sh", target: "/bin/sh",
                      extra: "", parent: parent, args: "/bin/sh \(guardScript) -f")
    }

    @Test func aLaunchYouAllowedIsAllowedWhoeverStartsIt() {
        let s = store()
        let zsh = launch(from: "/bin/zsh"), bash = launch(from: "/bin/bash"), php = launch(from: "/opt/homebrew/bin/php")
        for e in [zsh, bash, php] { _ = s.observe(e) }
        #expect(zsh.signatureKey != bash.signatureKey)                     // one pattern per starter, as before
        s.set(.safe, keys: [zsh.signatureKey])
        #expect(s.status(for: bash) == .safe && s.status(for: php) == .safe)
        #expect(s.status(forKey: bash.signatureKey) == .safe)
        #expect(s.yoursElsewhere(s.entry(bash.signatureKey)!)?.note == "Your decision from zsh")
    }

    @Test func anAllowNeverCarriesOntoAStarterFromADownload() {
        let s = store()
        let zsh = launch(from: "/bin/zsh"), dropped = launch(from: NSHomeDirectory() + "/Downloads/helper")
        for e in [zsh, dropped] { _ = s.observe(e) }
        s.set(.safe, keys: [zsh.signatureKey])
        #expect(s.status(for: dropped) == .unclassified)
    }

    @Test func aBlockCarriesEverywhere() {
        let s = store()
        let zsh = launch(from: "/bin/zsh"), dropped = launch(from: NSHomeDirectory() + "/Downloads/helper")
        for e in [zsh, dropped] { _ = s.observe(e) }
        s.set(.dangerous, keys: [zsh.signatureKey])
        #expect(s.status(for: dropped) == .dangerous)
    }

    @Test func aBlockWinsOverAnAllow() {
        let s = store()
        let zsh = launch(from: "/bin/zsh"), bash = launch(from: "/bin/bash"), php = launch(from: "/opt/homebrew/bin/php")
        for e in [zsh, bash, php] { _ = s.observe(e) }
        s.set(.safe, keys: [zsh.signatureKey])
        s.set(.suspicious, keys: [bash.signatureKey])
        #expect(s.status(for: php) == .suspicious)
    }

    /// Clearing a decision gives it back to your rules (`set`), and so to your decision on the same command elsewhere.
    /// Clearing that one too clears both.
    @Test func clearingFallsBackToYourDecisionElsewhere() {
        let s = store()
        let zsh = launch(from: "/bin/zsh"), bash = launch(from: "/bin/bash")
        for e in [zsh, bash] { _ = s.observe(e) }
        s.set(.suspicious, keys: [bash.signatureKey])
        s.set(.safe, keys: [zsh.signatureKey])
        #expect(s.status(for: bash) == .suspicious)                      // your own decision on it comes first
        s.set(.unclassified, keys: [bash.signatureKey])
        #expect(s.status(for: bash) == .safe)
        s.set(.unclassified, keys: [zsh.signatureKey])
        #expect(s.status(for: bash) == .unclassified && s.status(for: zsh) == .unclassified)
    }
}

/// An identical copy of a program, by its code hash: esbuild in every project's node_modules.
@Suite struct DecisionCarrySameBuild {
    func entry(_ actor: String, _ status: SignatureStatus, risk: PatternRisk = .normal, who: String? = nil) -> SignatureEntry {
        let process = SignatureBuilder.normalize(actor) + (who.map { SignatureBuilder.via + $0 } ?? "")
        return SignatureEntry(id: "file|\(process)|r ~/git/*", kind: .file, process: process, pattern: "r ~/git/*", count: 1,
                              risk: risk, firstSeen: Date(), lastSeen: Date(), status: status, source: "you", exampleName: "esbuild",
                              examplePid: 1, exampleProc: actor, exampleTarget: "", exampleExtra: "", exampleParent: "")
    }
    let a = "/Users/me/git/one/node_modules/@esbuild/darwin-arm64/bin/esbuild"
    let b = "/Users/me/git/two/node_modules/@esbuild/darwin-arm64/bin/esbuild"
    let hashes = ["/Users/me/git/one/node_modules/@esbuild/darwin-arm64/bin/esbuild": "aa",
                  "/Users/me/git/two/node_modules/@esbuild/darwin-arm64/bin/esbuild": "aa",
                  "/Users/me/git/three/node_modules/@esbuild/darwin-arm64/bin/esbuild": "bb"]

    @Test func anIdenticalCopyGetsYourDecision() {
        let got = DecisionCarry.sameBuild([entry(a, .safe)], actor: b, process: SignatureBuilder.normalize(b), risk: .normal) { hashes[$0] }
        #expect(got?.status == .safe)
    }

    @Test func anotherBuildOrAnotherWhoDoesNot() {
        let three = "/Users/me/git/three/node_modules/@esbuild/darwin-arm64/bin/esbuild"
        #expect(DecisionCarry.sameBuild([entry(a, .safe)], actor: three, process: SignatureBuilder.normalize(three), risk: .normal) { hashes[$0] } == nil)
        #expect(DecisionCarry.sameBuild([entry(a, .safe, who: "Cursor")], actor: b, process: SignatureBuilder.normalize(b),
                                        risk: .normal) { hashes[$0] } == nil)
        #expect(DecisionCarry.sameBuild([entry(a, .safe)], actor: b, process: SignatureBuilder.normalize(b), risk: .normal) { _ in nil } == nil)
    }

    @Test func anAllowNeverCarriesOntoARiskierPattern() {
        #expect(DecisionCarry.sameBuild([entry(a, .safe)], actor: b, process: SignatureBuilder.normalize(b), risk: .high) { hashes[$0] } == nil)
        #expect(DecisionCarry.sameBuild([entry(a, .dangerous)], actor: b, process: SignatureBuilder.normalize(b), risk: .high) { hashes[$0] }?.status == .dangerous)
    }
}

/// Always Allow in Folder for one copy covers an identical copy, by its card.
@MainActor @Suite struct DecisionCarryCards {
    @Test func anIdenticalCopySharesTheCard() {
        _ = TestEnv.ready
        let suite = "carry-\(UUID().uuidString)"
        let m = ProtectionMonitor(defaults: UserDefaults(suiteName: suite)!,
                                  fileURL: FileManager.default.temporaryDirectory.appendingPathComponent(suite))
        let one = "/Users/me/git/one/node_modules/.bin/esbuild", two = "/Users/me/git/two/node_modules/.bin/esbuild"
        m.codeHash = { [one: "aa", two: "aa"][$0] }
        var apps: [AppFileRules] = []
        AppFileRulesList.allow(one, in: "/Users/me/git", apps: &apps)
        m.appFiles = apps
        #expect(m.cardProgram(two) == one)
        #expect(m.cardProgram("/Users/me/git/three/node_modules/.bin/esbuild") == "/Users/me/git/three/node_modules/.bin/esbuild")
        m.codeHash = { [one: "aa", two: "bb"][$0] }
        #expect(m.cardProgram(two) == two)                                  // another build: its own question
    }
}
