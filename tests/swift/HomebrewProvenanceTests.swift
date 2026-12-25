import Foundation
import Testing
@testable import Hostwatch

/// ADR 0025: provenance proves a Homebrew binary is the one homebrew/core poured, and vouches only for that tool's
/// own files and project reads. What calls it, where it connects and anything sensitive stay yours.
@Suite struct HomebrewProvenanceTests {
    let keg = "/opt/homebrew/Cellar/helm/4.3.2"
    let installed = Date(timeIntervalSince1970: 1_795_834_735)
    let adhoc = CodeIdentity(signed: true, adhoc: true, cdhash: "aa")

    func facts(tap: String = "homebrew/core", bottle: Bool = true, rb: Bool = true, fileTime: Date? = nil) -> HomebrewProvenance.Facts {
        let receipt = try! JSONSerialization.data(withJSONObject: ["poured_from_bottle": bottle, "source": ["tap": tap]])
        return HomebrewProvenance.Facts(
            receipt: { $0 == keg + "/INSTALL_RECEIPT.json" ? receipt : nil },
            exists: { rb && $0 == keg + "/.brew/helm.rb" },
            modified: { $0.hasSuffix("INSTALL_RECEIPT.json") ? installed : (fileTime ?? installed.addingTimeInterval(-86400 * 15)) })
    }

    @Test func aGenuineBottleIsVerified() {
        #expect(HomebrewProvenance.verify(keg + "/bin/helm", identity: adhoc, facts: facts()) == "helm")
    }

    @Test func anythingElseIsNot() {
        let bin = keg + "/bin/helm"
        #expect(HomebrewProvenance.verify(bin, identity: adhoc, facts: facts(tap: "someone/tap")) == nil)      // third-party tap
        #expect(HomebrewProvenance.verify(bin, identity: adhoc, facts: facts(bottle: false)) == nil)           // built from source
        #expect(HomebrewProvenance.verify(bin, identity: adhoc, facts: facts(rb: false)) == nil)               // no formula file
        #expect(HomebrewProvenance.verify(bin, identity: adhoc, facts: facts(fileTime: installed.addingTimeInterval(3600))) == nil)
        var quarantined = adhoc; quarantined.quarantined = true
        #expect(HomebrewProvenance.verify(bin, identity: quarantined, facts: facts()) == nil)
        var invalid = adhoc; invalid.valid = false
        #expect(HomebrewProvenance.verify(bin, identity: invalid, facts: facts()) == nil)
        #expect(HomebrewProvenance.verify("/usr/local/bin/helm", identity: adhoc, facts: facts()) == nil)       // not in a Cellar
    }

    @Test func theReceiptIsReadOnceButTheSignatureCheckedEveryTime() {
        let reads = MemoCache<String, Int>(limit: 5)
        var counted = facts()
        let receipt = counted.receipt
        counted.receipt = { reads.set("n", (reads.get("n") ?? 0) + 1); return receipt($0) }
        let bin = keg + "/bin/helm-\(UUID().uuidString)"
        #expect(HomebrewProvenance.remembered(bin, identity: adhoc, facts: counted) == "helm")
        #expect(HomebrewProvenance.remembered(bin, identity: adhoc, facts: counted) == "helm")
        #expect(reads.get("n") == 1)
        var quarantined = adhoc; quarantined.quarantined = true
        #expect(HomebrewProvenance.remembered(bin, identity: quarantined, facts: counted) == nil)
        #expect(HomebrewProvenance.remembered(bin, identity: nil, facts: counted) == nil)
    }

    @Test func itVouchesOnlyForTheToolsOwnFilesAndProjectReads() {
        #expect(HomebrewProvenance.coversFile(pattern: "rw ~/Library/Application Support/go/telemetry/**", formula: "go", program: "go"))
        #expect(HomebrewProvenance.coversFile(pattern: "r ~/go/pkg/mod/cache/**", formula: "go", program: "go"))
        #expect(HomebrewProvenance.coversFile(pattern: "r ~/Documents/git/devops/**", formula: "flux", program: "flux"))
        #expect(!HomebrewProvenance.coversFile(pattern: "w ~/Documents/git/devops/**", formula: "flux", program: "flux"))   // writes in projects
        #expect(!HomebrewProvenance.coversFile(pattern: "r ~/Library/Mobile Documents/com~apple~CloudDocs/**", formula: "flux", program: "flux"))
        #expect(!HomebrewProvenance.coversFile(pattern: "r ~/.config/gh/*  [GitHub token]", formula: "gh", program: "gh"))
        #expect(!HomebrewProvenance.coversFile(pattern: "r ~/.config/go/*", formula: "helm", program: "helm"))    // another tool's data
        #expect(!HomebrewProvenance.coversFile(pattern: "r ~/*", formula: "go", program: "go"))                  // wide
    }

    // MARK: In the baseline policy

    func entry(_ kind: EventKind, process: String, pattern: String, proc: String, target: String, parent: String = "") -> SignatureEntry {
        SignatureEntry(id: "\(kind.rawValue)|\(process)|\(pattern)", kind: kind, process: process, pattern: pattern, count: 5,
                       firstSeen: Date(), lastSeen: Date(), status: .unclassified, source: nil, note: nil,
                       exampleName: (proc as NSString).lastPathComponent, examplePid: 1, exampleProc: proc,
                       exampleTarget: target, exampleExtra: "", exampleParent: parent, exampleHost: nil, exampleHostSource: nil)
    }
    let helm = "/opt/homebrew/Cellar/helm/4.3.2/bin/helm"
    var identify: BaselinePolicy.Identify {
        { path in path.hasPrefix("/opt/homebrew/") ? (CodeIdentity(signed: true, adhoc: true), false)
                                                 : (CodeIdentity(signed: true, apple: true), true) }
    }
    let genuine: BaselinePolicy.Provenance = { path, _ in path.contains("/Cellar/helm/") ? "helm" : nil }

    @Test func aGenuineToolsOwnFilesBecomeOneRulePerFormula() {
        let e = entry(.file, process: "/opt/homebrew/Cellar/helm/#.#.#/bin/helm", pattern: "r ~/Library/Caches/helm/**",
                      proc: helm, target: "/x")
        #expect(BaselinePolicy.decide(e, identify: identify, provenance: genuine)
                == .trust(BaselineKey(id: "homebrew:helm", name: "helm (Homebrew)", signer: "homebrew/core bottle")))
    }

    @Test func whatCallsItWhereItConnectsAndForgeriesStayYours() {
        let launch = entry(.exec, process: "/bin/zsh via Claude Code", pattern: "/opt/homebrew/Cellar/helm/#.#.#/bin/helm",
                           proc: "/bin/zsh", target: helm, parent: "/bin/zsh")
        #expect(BaselinePolicy.decide(launch, identify: identify, provenance: genuine) != .trust(BaselineKey(id: "homebrew:helm", name: "helm (Homebrew)", signer: "homebrew/core bottle")))
        let net = entry(.net, process: "/opt/homebrew/Cellar/helm/#.#.#/bin/helm", pattern: "TCP internet:443", proc: helm, target: "1.2.3.4:443")
        if case .trust = BaselinePolicy.decide(net, identify: identify, provenance: genuine) { Issue.record("a connection passed on provenance") }
        let file = entry(.file, process: "/opt/homebrew/Cellar/helm/#.#.#/bin/helm", pattern: "r ~/Library/Caches/helm/**",
                         proc: helm, target: "/x")
        if case .trust = BaselinePolicy.decide(file, identify: identify, provenance: { _, _ in nil }) {
            Issue.record("an unverified tool's files passed")
        }
    }

    @Test func aRewrittenHomebrewBinaryIsASwap() {
        var now = adhoc; now.cdhash = "bb"
        #expect(SigningCache.rewritten(helm, old: adhoc, now: now) == "changed after Homebrew installed it")
        #expect(SigningCache.rewritten(helm, old: adhoc, now: adhoc) == nil)
        #expect(SigningCache.rewritten("/Applications/X.app/Contents/MacOS/X", old: adhoc, now: now) == nil)
    }

    // MARK: Your builds

    @Test func buildsAreGroupedByPlaceNeverWhenDownloaded() {
        let built = CodeIdentity(signed: true, adhoc: true)
        let project: (String) -> String? = { $0.hasPrefix(AppPaths.userHome + "/Documents/game/") ? "~/Documents/game" : nil }
        func group(_ p: String, _ id: CodeIdentity = built) -> String? { BaselinePolicy.buildGroup(p, identity: id, project: project) }
        #expect(group("/private/tmp/claude-504/x/scratch/tune") == "Built by Claude Code in a temporary folder")
        #expect(group(AppPaths.userHome + "/Library/Caches/go-build/ab/cd-d/shot") == "Go builds (go run and go test)")
        #expect(group(AppPaths.userHome + "/Documents/game/build/tests/test_menu") == "Built in game")
        #expect(group(AppPaths.userHome + "/Documents/game/tools/run") == nil)                 // not build output
        #expect(group("/private/tmp/claude-504/x/scratch/gone", CodeIdentity(missing: true)) == "Built by Claude Code in a temporary folder")
        var downloaded = built; downloaded.quarantined = true
        #expect(group(AppPaths.userHome + "/Documents/game/build/x", downloaded) == nil)
        #expect(group(AppPaths.userHome + "/Documents/game/build/x", CodeIdentity(signed: true, teamID: "T")) == nil)
    }
}
