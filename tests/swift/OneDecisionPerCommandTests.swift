import Foundation
import Testing
@testable import Hostwatch

/// One command asks once: a macOS shim's handoff is routine, and your decision counts for all your own tools (ADR 0041).
@Suite struct ShimHandoff {
    let xcode = "/Applications/Xcode.app/Contents/Developer"
    let tools = "/Library/Developer/CommandLineTools"

    /// The pattern of a launch of this program, as the builder writes it.
    func pattern(_ program: String, _ args: String = "scripts/build-docs.py") -> String {
        SignatureBuilder.normalizeExecutable(program) + (args.isEmpty ? "" : " " + args)
    }

    @Test func shimsHandTheCommandOn() {
        #expect(Handoff.reason(parent: "/bin/sh", pattern: "/bin/bash -c ‹/bin/ps -o command= -p #›") != nil)
        #expect(Handoff.reason(parent: "/usr/bin/python3", pattern: pattern(xcode + "/usr/bin/python3")) != nil)
        #expect(Handoff.reason(parent: "/usr/bin/python3", pattern: pattern(tools + "/usr/bin/python3", "-c ‹print(1)›")) != nil)
        #expect(Handoff.reason(parent: "/usr/bin/git", pattern: pattern(tools + "/usr/bin/git", "-C ~/p fetch")) != nil)
        let framework = xcode + "/Library/Frameworks/Python3.framework/Versions/3.9"
        #expect(Handoff.reason(parent: xcode + "/usr/bin/python3", pattern: pattern(framework + "/bin/python3.9")) != nil)
        #expect(Handoff.reason(parent: framework + "/bin/python3.9",
                               pattern: pattern(framework + "/Resources/Python.app/Contents/MacOS/Python")) != nil)
        #expect(Handoff.reason(parent: "/Applications/Xcode-16.2.app/Contents/Developer/usr/bin/python3",
                               pattern: pattern("/Applications/Xcode-16.2.app/Contents/Developer/Library/Frameworks/Python3.framework/Versions/3.9/bin/python3.9")) != nil)
    }

    @Test func anythingElseIsALaunchOfItsOwn() {
        #expect(Handoff.reason(parent: "/bin/sh", pattern: "/usr/bin/curl -s https://x") == nil)          // what a shell runs
        #expect(Handoff.reason(parent: "/bin/bash", pattern: "/bin/bash -c ‹x›") == nil)                 // bash is no shim
        #expect(Handoff.reason(parent: "/usr/bin/git", pattern: pattern(tools + "/usr/bin/python3")) == nil)   // another name
        #expect(Handoff.reason(parent: "/usr/bin/python3", pattern: pattern("/tmp/x/usr/bin/python3")) == nil)
        #expect(Handoff.reason(parent: "/usr/bin/python3", pattern: pattern("/Users/me/Xcode.app/Contents/Developer/usr/bin/python3")) == nil)
        // One developer folder to the next is not a handoff.
        #expect(Handoff.reason(parent: tools + "/usr/bin/python3",
                               pattern: pattern(xcode + "/Library/Frameworks/Python3.framework/Versions/3.9/bin/python3.9")) == nil)
    }

    /// Homebrew's Python (the aws CLI) hands on to its own app copy: the same trust as the parent, never another copy.
    @Test func aPythonFrameworkHandsOnToItsOwnAppCopy() {
        let brew = "/opt/homebrew/Cellar/python@3.15/3.15.2/Frameworks/Python.framework/Versions/3.15"
        let app = brew + "/Resources/Python.app/Contents/MacOS/Python"
        #expect(Handoff.reason(parent: brew + "/bin/python3.15", pattern: pattern(app, "/opt/homebrew/bin/aws")) != nil)
        #expect(Handoff.trusted(app, parent: brew + "/bin/python3.15", signing: .shared))
        let other = "/opt/homebrew/Cellar/python@3.12/3.12.1/Frameworks/Python.framework/Versions/3.12/Resources/Python.app/Contents/MacOS/Python"
        #expect(!Handoff.trusted(other, parent: brew + "/bin/python3.15", signing: .shared))
        #expect(!Handoff.trusted(app, parent: "/opt/homebrew/bin/node", signing: .shared))
    }

    @Test func aHandoffIsRoutineAndTheShimsOwnLaunchIsNot() {
        let claude = NSHomeDirectory() + "/.local/share/claude/versions/2.1.346"
        let shim = ActivityEvent(kind: .exec, time: "12:00:00", pid: 20, ppid: 10, name: "sh", proc: "/bin/sh", target: "/bin/sh",
                                 extra: "", parent: claude, args: "/bin/sh -c /bin/ps -o command= -p 123", agent: "Claude Code")
        let bash = ActivityEvent(kind: .exec, time: "12:00:00", pid: 21, ppid: 20, name: "bash", proc: "/bin/bash", target: "/bin/bash",
                                 extra: "", parent: "/bin/sh", args: "/bin/bash -c /bin/ps -o command= -p 123", agent: "Claude Code")
        #expect(bash.signatureRisk == .routine && bash.signatureReason.contains("/bin/sh hands"))
        #expect(!shim.signatureReason.contains("hands"))                       // the command is judged here
        #expect(SignatureStore.handoff(SignatureEntry.seen(bash)) != nil)       // and patterns stored before the rule
        #expect(Handoff.trusted("/bin/bash", parent: "/bin/sh", signing: .shared) && !Handoff.trusted("/tmp/x/bash", parent: "/bin/sh", signing: .shared))
    }
}

@MainActor @Suite struct YourOwnTools {
    let node = "/opt/homebrew/bin/node"
    let cache = NSHomeDirectory() + "/.aws/cli/cache/a2e26700249168f9c14b40af85781793fe890527.json"
    let iterm = "/Applications/iTerm.app/Contents/MacOS/iTerm2"
    let terminal = "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal"

    func read(responsible: String = "", agent: String = "") -> ActivityEvent {
        ActivityEvent(kind: .file, time: "12:00:00", pid: 10, ppid: 9, name: "node", proc: node, target: cache, extra: "r",
                      parent: "", responsible: responsible, agent: agent)
    }

    func store() -> SignatureStore {
        SignatureStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("own-\(UUID().uuidString)"))
    }

    @Test func oneDecisionAnswersYourOtherTools() {
        let s = store()
        let viaITerm = read(responsible: iterm), viaTerminal = read(responsible: terminal)
        let alone = read(), viaSafari = read(responsible: "/Applications/Safari.app/Contents/MacOS/Safari")
        for e in [viaITerm, viaTerminal, alone, viaSafari] { _ = s.observe(e) }
        #expect(SignatureStore.ownTools.isSuperset(of: ["iTerm", "Terminal", "Cursor", "Claude Code"]))
        s.set(.safe, keys: [viaITerm.signatureKey])
        #expect(s.entry(viaTerminal.signatureKey)?.status == .safe && s.entry(viaTerminal.signatureKey)?.source == "you")
        #expect(s.status(for: alone) == .unclassified)                          // nobody proven behind it
        #expect(s.status(for: viaSafari) == .unclassified)                      // not one of your tools
        // Not seen yet from Claude Code: it answers already, and starts with it.
        let viaClaude = read(responsible: terminal, agent: "Claude Code")
        #expect(s.status(for: viaClaude) == .safe && s.decidedByYou(viaClaude.signatureKey))
        #expect(s.observe(viaClaude) == false)
        #expect(s.entry(viaClaude.signatureKey)?.note?.hasPrefix("Your decision from") == true)
    }

    @Test func neverOverADecisionOfYoursAndClearingStaysPut() {
        let s = store()
        let viaITerm = read(responsible: iterm), viaTerminal = read(responsible: terminal)
        for e in [viaITerm, viaTerminal] { _ = s.observe(e) }
        s.set(.suspicious, keys: [viaTerminal.signatureKey])
        s.set(.safe, keys: [viaITerm.signatureKey])
        #expect(s.status(for: viaTerminal) == .suspicious)
        s.set(.unclassified, keys: [viaITerm.signatureKey])
        #expect(s.status(for: viaTerminal) == .suspicious && s.status(for: viaITerm) == .unclassified)
    }

    @Test func decisionsFromBeforeReachTheirNewTwins() {
        let s = store()
        let viaITerm = read(responsible: iterm), viaTerminal = read(responsible: terminal)
        for e in [viaITerm, viaTerminal] { _ = s.observe(e) }
        // Decided before the rule: only the one pattern.
        guard var mine = s.entry(viaITerm.signatureKey) else { Issue.record("no pattern"); return }
        (mine.status, mine.source) = (.safe, "you")
        s.replace(mine)
        #expect(s.entry(viaTerminal.signatureKey)?.status == .unclassified)
        s.reassess()
        #expect(s.entry(viaTerminal.signatureKey)?.status == .safe && s.entry(viaTerminal.signatureKey)?.source == "you")
    }
}
