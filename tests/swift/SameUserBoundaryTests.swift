import Foundation
import Testing
@testable import Hostwatch

/// A program running as you must not be able to hide from Hostwatch, or pass for something it trusts, by what it
/// names itself, where it puts itself or what it asks its DNS server. One test per way found in the audit.
@Suite struct SameUserBoundary {
    // MARK: What the app starts is hidden only if it can't run your code

    func execMessage(_ pid: Int, _ ppid: Int, _ path: String, _ args: [String]) -> [String: Any] {
        ["event": ["exec": ["target": ["audit_token": ["pid": pid], "ppid": ppid, "executable": ["path": path]], "args": args]],
         "process": ["audit_token": ["pid": pid], "ppid": ppid, "executable": ["path": "/bin/sh"]]]
    }

    @Test func claudeFromYourFoldersIsNotHostwatch() {
        let agent = Agent()
        agent.addToOurTree(500)                                                    // the verified app
        let claude = "\(home)/.local/bin/claude"
        #expect(agent.normalize(execMessage(601, 500, claude, [claude, "-p"]))?.kind == "exec")
        #expect(!agent.isOurs(601))
        #expect(agent.normalize(execMessage(602, 601, "/usr/bin/curl", ["/usr/bin/curl", "x"])) != nil)   // nor its children
    }

    @Test func loginShellIsNotHostwatchButFixedScriptsAre() {
        let agent = Agent()
        agent.addToOurTree(500)
        #expect(agent.normalize(execMessage(611, 500, "/bin/zsh", ["/bin/zsh", "-l", "-c", "command -v claude"])) != nil)
        #expect(agent.normalize(execMessage(612, 500, "/bin/zsh", ["/bin/zsh", "-lc", "x"])) != nil)
        #expect(agent.normalize(execMessage(613, 500, "/bin/sh", ["/bin/sh", "-c", "sleep 30; kill -CONT 9"])) == nil)   // Hold's watchdog
        #expect(agent.normalize(execMessage(614, 500, "/usr/bin/codesign", ["/usr/bin/codesign", "-dv", "/x"])) == nil)
    }

    @Test func whatTheCollectorStartsStaysItsOwn() {
        let agent = Agent()                                                          // the collector's own pid is ignored
        #expect(agent.normalize(execMessage(621, agent.selfPid, "/bin/sh", ["/bin/sh", "-c", "nettop"])) == nil)
    }

    // MARK: A program named launchd is not launchd

    @Test func lookAlikeLaunchdStartsNoSystemService() {
        let fake = exec("/usr/bin/whoami", pid: 30, ppid: 29, parent: "\(home)/Library/x/launchd")
        #expect(fake.signaturePattern != "macOS system service")
        let real = exec("/usr/libexec/keyboardservicesd", pid: 31, ppid: 1, parent: "/sbin/launchd")
        #expect(real.signaturePattern == "macOS system service" && real.signatureRisk == .routine)
        let agentScript = exec("/bin/bash", pid: 32, ppid: 1, parent: "/sbin/launchd", args: "bash \(home)/.x/run.sh")
        #expect(agentScript.signaturePattern != "macOS system service")             // a launch agent running bash
        #expect(agentScript.signatureRisk != .routine)
    }

    // MARK: An editor's name in the path is not an editor

    @MainActor @Test func holdExemptsOnlyGenuineEditors() {
        let fakeBundle = Binaries.dir.appendingPathComponent("JetBrains.app/Contents/MacOS")
        try? FileManager.default.createDirectory(at: fakeBundle, withIntermediateDirectories: true)
        let adhoc = Binaries.make("adhoc-editor", adhoc: true)
        let fake = fakeBundle.appendingPathComponent("idea").path
        try? FileManager.default.removeItem(atPath: fake)
        try? FileManager.default.copyItem(atPath: adhoc, toPath: fake)
        #expect(!ProcessSafety.isProtected(fake))                                      // ad-hoc: anyone can make it
        let shell = fakeBundle.appendingPathComponent("zsh").path
        try? FileManager.default.removeItem(atPath: shell)
        try? FileManager.default.copyItem(atPath: "/bin/zsh", toPath: shell)
        #expect(!ProcessSafety.isProtected(shell))                                     // Apple's shell, copied: still a shell
        #expect(ProcessSafety.isProtected("/Applications/iTerm.app/Contents/MacOS/iTerm2", isGenuine: { _ in true }))
        #expect(ProcessSafety.isGenuinelySigned("/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal"))
        #expect(!ProcessSafety.isGenuinelySigned(adhoc))
    }

    // MARK: The admin job is the command you authorized

    @MainActor @Test func adminJobTravelsInTheCommand() throws {
        let plist: [String: Any] = ["Label": "tech.hostwatch.test", "ProgramArguments": ["/x", "--collector"]]
        let command = try #require(Collector.bootstrapCommand(plist: plist))
        #expect(!command.contains(FileManager.default.temporaryDirectory.path))
        #expect(!command.contains(" cp "))
        let b64 = try #require(command.split(separator: "'").first { $0.count > 40 && !$0.contains(" ") })
        let decoded = try #require(Data(base64Encoded: String(b64)))
        let back = try PropertyListSerialization.propertyList(from: decoded, format: nil) as? [String: Any]
        #expect(back?["Label"] as? String == "tech.hostwatch.test")
    }

    // MARK: A program can't exclude itself by its name

    @Test func exclusionsMatchProgramsByWholeName() {
        let rules = ExclusionRules(text: "mdworker\nproc:/opt/tool\nnet:example.com\n*helper*\n")
        func run(_ path: String) -> ActivityEvent { exec(path, pid: 40, ppid: 1, parent: "/sbin/launchd") }
        #expect(!rules.excludes(run("\(home)/Library/x/mdworker_evil")))
        #expect(!rules.excludes(run("\(home)/Library/x/evil-mdworker")))
        #expect(rules.excludes(run("/usr/libexec/mdworker")))                        // the exact name still works
        #expect(rules.excludes(run("/opt/tool/bin/x")))                              // a folder of it
        #expect(!rules.excludes(run("/opt/toolkit/x")))
        #expect(rules.excludes(run("/x/my-helper-app")))                            // a glob is what you asked for
        #expect(rules.excludes(net("/usr/bin/curl", pid: 41, to: "1.2.3.4:443", host: "api.example.com")) == false)
        let defaults = ExclusionRules(text: defaultExclusions)
        #expect(!defaults.excludes(run("\(home)/Library/x/mdworker_shared")))
        #expect(defaults.excludes(run(spotlightHelpers[1])))
    }

    @Test func oldDefaultLinesBecomeSystemPaths() {
        let upgraded = ExclusionRules.upgradingDefaults("file:/dev/*\nmdworker\nmds_stores\nmine\n")
        #expect(!upgraded.split(separator: "\n").contains("mdworker") && upgraded.contains(spotlightHelpers[2]))
        #expect(upgraded.hasPrefix("file:/dev/*\n") && upgraded.contains("\nmine\n"))
        #expect(ExclusionRules.upgradingDefaults("mine\n") == "mine\n")
    }

    @Test func collectorMatchesTheSameWay() {
        let rules = Agent.compileRules(["mdworker", "net:127.0.0.1:*"])
        let evil = AgentEvent([("kind", .str("exec")), ("name", .str("mdworker_evil")), ("proc", .str("/tmp/mdworker_evil")),
                               ("target", .str("/tmp/mdworker_evil"))])
        #expect(!Agent.isExcluded(rules, evil))
        let named = AgentEvent([("kind", .str("net")), ("name", .str("x")), ("proc", .str("/tmp/x")),
                                ("target", .str("93.184.216.34:443")), ("host", .str("127.0.0.1"))])
        #expect(!Agent.isExcluded(rules, named))                                     // an address rule sees the address
    }

    // MARK: A DNS answer the program chose doesn't name its connection

    @Test func onlyRealHostNamesFromDNS() {
        for bad in ["127.0.0.1", "loopback", "localhost", "lan", "x.1", "-a.com", "a..com"] {
            let line = "    10.0.0.1.53 > 10.0.0.5.61234: [udp sum ok] 4660 q: A? \(bad). 1/0/0 \(bad). A 93.184.216.34 (60)"
            #expect(AgentParse.dnsLine(line) == nil, "\(bad)")
        }
        for good in ["www.google.com", "a-b.example.co.uk", "_dns.resolver.arpa", "xn--80ak6aa92e.xn--p1ai"] {
            #expect(AgentParse.isHostName(good), "\(good)")
        }
    }

    @Test func aNameIsNeverTheLoopbackBucket() {
        let e = net("/bin/bash", pid: 50, to: "93.184.216.34:8443", host: "loopback")
        #expect(e.signatureRisk != .routine)
        #expect(SignatureBuilder.hostBucket("loopback") == "name loopback")
        #expect(SignatureBuilder.hostBucket("127.0.0.1") == "loopback")
    }
}
