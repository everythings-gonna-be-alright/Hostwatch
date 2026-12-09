import Foundation
import Testing
@testable import Hostwatch

/// re2's install script checks its downloaded build with `npm run verify-build`: a second npm, inside the contained
/// script, that reads ~/.npmrc as it starts. It was stopped as a Dangerous story, with no program and pid 0.
@MainActor @Suite(.serialized) struct NestedPackageManagerTests {
    static let node = "/opt/homebrew/bin/node"
    static let npm = "/opt/homebrew/lib/node_modules/npm/bin/npm-cli.js"
    let re2 = InstallTarget(package: PackageRef(ecosystem: .npm, name: "re2", version: "1.26.1"), how: .script, detail: "install")

    func run(_ args: [String], path: String = node, options: String = "", manager: String = npm, interpreter: String = node) -> Bool {
        InstallContainment.managerRun(path: path, args: args, nodeOptions: options, manager: manager, interpreter: interpreter,
                                      resolve: { $0 == "/opt/homebrew/bin/npm" ? Self.npm : $0 })
    }

    @Test func onlyTheRealManagerRunningAScript() {
        #expect(run(["node", Self.npm, "run", "verify-build"]))
        #expect(run(["node", "/opt/homebrew/bin/npm", "test"]))                       // through its link
        #expect(run(["node", "--max-old-space-size=4096", Self.npm, "run-script", "x"]))
        #expect(!run(["node", Self.npm, "publish"]))                                    // what a worm does with your token
        #expect(!run(["node", Self.npm, "config", "get", "//registry.npmjs.org/:_authToken"]))
        #expect(!run(["node", Self.npm, "whoami"]))
        #expect(!run(["node", "/tmp/x/node_modules/npm/bin/npm-cli.js", "run", "x"]))  // a file named like npm
        #expect(!run(["node", "--require", "/tmp/steal.js", Self.npm, "run", "x"]))
        #expect(!run(["node", "--import=/tmp/steal.mjs", Self.npm, "run", "x"]))
        #expect(!run(["node", Self.npm, "run", "x"], options: "--require /tmp/steal.js"))
        #expect(!run(["node", Self.npm, "run", "x"], path: "/tmp/node"))               // another program as node
        #expect(!run(["node", Self.npm, "run", "x"], manager: ""))                      // no manager known
        #expect(!run(["node", "/tmp/evil.js", "run", "x"], manager: "/tmp/evil.js"))    // not a package manager's file
        #expect(run(["bun", "run", "x"], path: "/Users/me/.bun/bin/bun", manager: "/Users/me/.bun/bin/bun", interpreter: "/Users/me/.bun/bin/bun"))
        #expect(!run(["bun", "x"], path: "/Users/me/.bun/bin/bun", manager: "/Users/me/.bun/bin/bun"))
    }

    @Test func re2sCheckReadsItsSettingsAndNothingElse() {
        let rig = PackageContainTests.Rig(mode: "ask")
        // npm (not contained) runs the install script with its own npm_execpath.
        rig.exec("script", pid: 701, ppid: 700, path: "/bin/sh", argv: ["sh", "-c", "install-from-cache --artifact x || node-gyp rebuild"],
                 installs: [re2], parent: Self.node, npmExecpath: Self.npm)
        rig.exec("cache", pid: 702, ppid: 701, path: Self.node, argv: ["node", "/p/node_modules/.bin/install-from-cache"], installs: [re2],
                 parent: "/bin/sh", npmExecpath: Self.npm)
        rig.exec("check", pid: 703, ppid: 702, path: Self.node, argv: ["node", Self.npm, "run", "verify-build"], installs: [re2],
                 parent: Self.node, npmExecpath: Self.npm)
        rig.open("npmrc", pid: 703, file: "/Users/me/.npmrc")
        rig.open("npmrc-write", pid: 703, file: "/Users/me/.npmrc", mode: "w")
        rig.open("ssh", pid: 703, file: "/Users/me/.ssh/id_rsa")
        rig.open("npmrc-by-script", pid: 702, file: "/Users/me/.npmrc")
        #expect(rig.results["npmrc"] == true)
        #expect(rig.results["npmrc-write"] == false && rig.results["ssh"] == false && rig.results["npmrc-by-script"] == false)
        // What the check runs is contained as before.
        rig.exec("verify", pid: 704, ppid: 703, path: "/bin/sh", argv: ["sh", "-c", "node scripts/verify-build.js"], installs: [re2],
                 parent: Self.node, npmExecpath: Self.npm)
        rig.open("npmrc-by-verify", pid: 704, file: "/Users/me/.npmrc")
        #expect(rig.results["npmrc-by-verify"] == false)
        // The story names who did it (the write, reported once a minute for the package and the file).
        let line = rig.contained().first { $0["target"] as? String == "/Users/me/.npmrc" }
        #expect(line?["pid"] as? Int == 703 && line?["args"] as? String == "node \(Self.npm) run verify-build")
        let ssh = rig.contained().first { $0["target"] as? String == "/Users/me/.ssh/id_rsa" }
        #expect(ssh?["path"] as? String == "/usr/local/bin/node" && ssh?["ppid"] as? Int == 1)
    }

    @Test func theScriptCantNameItsOwnManager() {
        let rig = PackageContainTests.Rig(mode: "ask")
        rig.exec("script", pid: 801, ppid: 800, path: "/bin/sh", argv: ["sh", "-c", "node x.js"], installs: [re2],
                 parent: Self.node, npmExecpath: Self.npm)
        // A child that says its npm is a file of its own: the manager stays the one npm set.
        rig.exec("fake", pid: 802, ppid: 801, path: Self.node, argv: ["node", "/tmp/npm-cli.js", "run", "x"], installs: [re2],
                 parent: Self.node, npmExecpath: "/tmp/npm-cli.js")
        rig.open("fake-npmrc", pid: 802, file: "/Users/me/.npmrc")
        // Left to launchd, then started with the install's environment: nothing to trust.
        rig.exec("orphan", pid: 803, ppid: 1, path: Self.node, argv: ["node", "/tmp/npm-cli.js", "run", "x"], installs: [re2],
                 parent: Self.node, npmExecpath: "/tmp/npm-cli.js")
        rig.open("orphan-npmrc", pid: 803, file: "/Users/me/.npmrc")
        #expect(rig.results["fake-npmrc"] == false && rig.results["orphan-npmrc"] == false)
        rig.g.packages.forked(parent: 801, child: 804)
        rig.exec("publish", pid: 804, ppid: 801, path: Self.node, argv: ["node", Self.npm, "publish"], installs: [re2],
                 parent: Self.node, npmExecpath: Self.npm)
        rig.open("publish-npmrc", pid: 804, file: "/Users/me/.npmrc")
        #expect(rig.results["publish-npmrc"] == false)
    }

    @Test func theStoryHasTheProgramAndKeepsItsExceptionKey() throws {
        let engine = StoryEngine(persistent: false)
        engine.raise(.installScript, origin: "re2", note: "n", target: "/Users/me/.npmrc", severity: .dangerous, kind: .exec)
        let before = try #require(engine.stories.first?.steps.first)
        engine.delete(try #require(engine.stories.first?.id))            // else the second joins it, as one package's story
        engine.raise(.installScript, origin: "re2", note: "n", target: "/Users/me/.npmrc", severity: .dangerous, kind: .exec,
                     by: .init(pid: 703, ppid: 702, program: Self.node, args: "node \(Self.npm) run verify-build"))
        let story = try #require(engine.stories.first)
        let step = try #require(story.steps.first)
        #expect(story.rootPid == 703 && step.event.pid == 703 && step.event.ppid == 702 && step.event.proc == Self.node)
        #expect(step.event.args.contains("run verify-build") && step.event.name == "re2")
        #expect(StoryEvidence.exceptionKey(step) == StoryEvidence.exceptionKey(before))  // an exception you made still holds
    }
}
