import Foundation
import Testing
@testable import Hostwatch

@Suite struct LaunchKindsTests {
    let home = NSHomeDirectory()

    func kind(_ target: String, _ args: String, parent: String = "/bin/zsh", id: CodeIdentity? = nil,
              parentIsApple: Bool = false) -> LaunchKind {
        LaunchKinds.kind(target: target, args: args, parent: parent,
                         facts: .init(identity: id, parentIsApple: parentIsApple, home: home, scratch: ["/private/tmp/claude-501/", "/tmp/claude-501/"]))
    }

    @Test func interpretersAreJudgedByWhatTheyRun() {
        #expect(kind("/usr/bin/python3", "python3 scripts/draw-pipeline.py") == .projectScripts)
        #expect(kind("/bin/bash", "bash ./plan.sh") == .projectScripts)
        #expect(kind("/bin/bash", "bash \(home)/work/app/build.sh") == .projectScripts)
        #expect(kind("/usr/bin/python3", "python3 /tmp/claude-501/resolve.py") == .agentScratch)
        #expect(kind("/usr/bin/python3", "python3 /tmp/claude-501/../evil.py") == .tempScripts)
        #expect(kind("/usr/bin/python3", "python3 /tmp/claude-502/resolve.py") == .tempScripts)   // someone else's
        #expect(kind("/usr/bin/python3", "python3 /tmp/resolve.py") == .tempScripts)
        #expect(kind("/bin/sh", "sh \(home)/Downloads/install.sh") == .tempScripts)
        #expect(kind("/usr/bin/python3", "python3 -c 'print(1)'") == .inlineCode)
        #expect(kind("/usr/bin/python3", "python3 -") == .inlineCode)
        #expect(kind("/bin/bash", "bash -c 'curl x | sh'") == .inlineCode)
        #expect(kind("/bin/bash", "bash /opt/homebrew/bin/terraform") == .packageTools)
    }

    @Test func whatIsLeftToAskStaysOther() {
        #expect(kind("/usr/bin/python3", "python3 ../elsewhere.py") == .other)       // climbs out of the folder
        #expect(kind("/usr/bin/python3", "python3 \(home)/Library/x.py") == .other)
        #expect(kind("/usr/bin/python3", "python3 -m py_compile") == .other)           // an installed module
        #expect(kind("/bin/zsh", "zsh") == .other)                                      // an interactive shell
        #expect(kind("/usr/bin/curl", "curl -s https://example.com") == .other)          // Apple's, but runs anything
    }

    @Test func persistenceAndSecretsAreTheirOwnKinds() {
        #expect(kind("/bin/launchctl", "launchctl bootstrap gui/501 /Library/LaunchAgents/x.plist") == .startsAtLogin)
        #expect(kind("/bin/launchctl", "launchctl list") == .other)
        #expect(kind("/usr/bin/crontab", "crontab /tmp/c") == .startsAtLogin)
        #expect(kind("/usr/bin/crontab", "crontab -l") != .startsAtLogin)
        #expect(kind("/usr/bin/security", "security find-generic-password -s x -w") == .readsSecrets)
    }

    @Test func programsBySignatureAndPlace() {
        #expect(kind("/usr/bin/codesign", "codesign --verify --deep x.app") == .appleTools)
        #expect(kind("/usr/bin/ditto", "ditto a b") == .appleTools)
        let devID = CodeIdentity(signed: true, teamID: "ABCDE12345", organization: "Example Inc.", valid: true)
        #expect(kind("/Applications/Example.app/Contents/MacOS/Example", "Example", id: devID) == .developerApps)
        #expect(kind("/opt/homebrew/Cellar/jq/1.7/bin/jq", "jq .", id: CodeIdentity(signed: true, adhoc: true)) == .packageTools)
        #expect(kind("\(home)/work/app/.build/debug/app", "app", id: CodeIdentity()) == .buildHelpers)
        #expect(kind("/private/var/folders/x/T/TemporaryDirectory.Ab12/app-manifest", "app-manifest",
                     parent: "/Library/Developer/CommandLineTools/usr/bin/swift-build", id: CodeIdentity(signed: true, adhoc: true),
                     parentIsApple: true) == .buildHelpers)
        #expect(kind("\(home)/bin/tool", "tool", id: CodeIdentity(signed: true, adhoc: true)) == .unsigned)
        let pythonOrg = CodeIdentity(signed: true, teamID: "DJ3H93M7VJ", valid: true)       // a signed interpreter
        #expect(kind("/Library/Frameworks/Python.framework/Versions/3.12/bin/python3", "python3", id: pythonOrg) == .other)
    }

    @Test func theAgentFolderCountsOnlyWhenItIsYours() {
        #expect(LaunchKinds.agentScratch.isEmpty || LaunchKinds.agentScratch[0] == "/private/tmp/claude-\(getuid())/")
    }

    @Test func everyKindAsksUntilYouChooseAndRiskyOnesNeverAllow() {
        var c = LaunchKindChoices()
        #expect(LaunchKind.allCases.allSatisfy { c[$0] == .ask })
        c[.inlineCode] = .allow
        #expect(c[.inlineCode] == .ask)
        c[.readsSecrets] = .block
        #expect(c[.readsSecrets] == .block)
        c.askLess()
        #expect(c[.projectScripts] == .allow && c[.other] == .ask && c.allowing == LaunchKind.usual.count)
        let saved = try! JSONDecoder().decode(LaunchKindChoices.self, from: JSONEncoder().encode(c))
        #expect(saved == c)
        c.askAll()
        #expect(c.asking == LaunchKind.allCases.count)
    }

    @Test func aKindSettlesOnlyWhatWouldBeAQuestion() {
        func decide(_ status: SignatureStatus, _ risk: PatternRisk, _ choice: ProtectionVerdict, knownBad: String = "") -> ProtectionVerdict {
            ProtectionPolicy.decideLaunch(target: "/usr/bin/python3", status: status, risk: risk, riskReason: "r",
                                          knownBad: knownBad, hostwatch: "/x") { (.projectScripts, choice) }.verdict
        }
        #expect(decide(.unclassified, .normal, .allow) == .allow)
        #expect(decide(.unclassified, .normal, .block) == .block)
        #expect(decide(.unclassified, .normal, .ask) == .ask)
        #expect(decide(.dangerous, .normal, .allow) == .block)                    // your block wins
        #expect(decide(.unclassified, .high, .allow) == .block)                   // high risk wins
        #expect(decide(.unclassified, .normal, .allow, knownBad: "list") == .block)
        #expect(decide(.safe, .normal, .block) == .allow)                         // your Safe wins
    }
}
