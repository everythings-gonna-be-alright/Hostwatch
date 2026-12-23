import Foundation
import Testing
@testable import Hostwatch

/// Your projects' own tools (ADR 0050): in a place you protect, a repository of yours is worked on by its tools without
/// a question. Strangers, secrets and what runs code later stay questions.
@Suite struct ProjectToolsRule {
    let home = "/Users/me"
    let repo = "/Users/me/git/app"
    let place = CustomPlace(path: "/Users/me/git", isFolder: true, projects: true)

    var facts: ProjectTools.Facts {
        var f = ProjectTools.Facts()
        f.home = home
        let repo = repo
        f.yours = { $0 == repo || $0.hasPrefix(repo + "/") ? repo : nil }
        f.quarantined = { _ in false }
        f.isFolder = { ["/Users/me/git", "/Users/me/git/other"].contains($0) }
        f.brewed = { $0.hasPrefix("/opt/homebrew/") }
        f.settled = { _ in true }
        return f
    }

    func expected(_ program: String, _ file: String, writes: Bool = false, place: CustomPlace? = nil) -> Bool {
        ProjectTools.expected(program: program, file: file, writes: writes, place: place ?? self.place, facts: facts) != nil
    }

    @Test func theProjectsToolsGoOn() {
        for program in ["/bin/zsh", "/usr/bin/git", "/usr/bin/python3", "/opt/homebrew/bin/node", "/Users/me/.nvm/versions/node/v22/bin/node",
                        "/Users/me/.local/share/claude/versions/2.1.0", "/Users/me/.local/bin/claude",
                        "/Library/Developer/CommandLineTools/usr/bin/swift-frontend", repo + "/node_modules/@esbuild/darwin-arm64/bin/esbuild"] {
            #expect(expected(program, repo + "/src/index.ts"), "\(program)")
            #expect(expected(program, repo + "/src/index.ts", writes: true), "\(program) writes")
        }
    }

    @Test func strangersAreAsked() {
        #expect(!expected("/Applications/Slack.app/Contents/MacOS/Slack", repo + "/a.ts"))
        #expect(!expected("/usr/bin/curl", repo + "/a.ts"))                                   // a network tool
        #expect(!expected("/usr/bin/osascript", repo + "/a.ts"))
        #expect(!expected("/private/tmp/x/node", repo + "/a.ts"))                              // from temp
        #expect(!expected("/Users/me/Downloads/claude", repo + "/a.ts"))
        #expect(!expected("/Users/me/bin/claude", repo + "/a.ts"))                            // a borrowed name
        #expect(!expected("/Users/me/git/other/node_modules/.bin/esbuild", repo + "/a.ts"))   // another project's own
        var f = facts; f.brewed = { _ in false }
        #expect(ProjectTools.expected(program: "/opt/homebrew/bin/node", file: repo + "/a.ts", writes: false, place: place, facts: f) == nil)
        f = facts; f.settled = { _ in false }                                                  // just put in your home folder
        for program in ["/Users/me/.local/bin/claude", "/Users/me/.local/share/claude/versions/2.1.0", "/Users/me/.cargo/bin/node"] {
            #expect(ProjectTools.expected(program: program, file: repo + "/a.ts", writes: false, place: place, facts: f) == nil, "\(program)")
        }
        #expect(ProjectTools.expected(program: "/bin/zsh", file: repo + "/a.ts", writes: false, place: place, facts: f) != nil)
        f = facts; f.quarantined = { _ in true }
        #expect(ProjectTools.expected(program: "/bin/zsh", file: repo + "/a.ts", writes: false, place: place, facts: f) == nil)
    }

    /// A week from its last change, whatever date the file claims.
    @Test func aBackdatedProgramIsStillNew() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("settled-\(UUID().uuidString)")
        try Data("x".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let old = Date().addingTimeInterval(-90 * 86_400)
        try FileManager.default.setAttributes([.creationDate: old, .modificationDate: old], ofItemAtPath: url.path)
        #expect(!ProjectTools.unchangedForAWeek(url.path) && !ProjectTools.settled(url.path))
        #expect(ProjectTools.unchangedForAWeek(url.path, now: Date().addingTimeInterval(8 * 86_400)))
    }

    @Test func secretsAndCodeForLaterAreAsked() {
        for file in [".env", ".env.production", "certs/server.pem", "id_ed25519", "deploy/terraform.tfstate", ".npmrc",
                     "config/secrets.yml", "keys/service-account-prod.json", "secrets/db"] {
            #expect(!expected("/bin/zsh", repo + "/" + file), "\(file)")
        }
        #expect(expected("/bin/zsh", repo + "/.env.example") && expected("/bin/zsh", repo + "/id_ed25519.pub"))
        #expect(!expected("/bin/zsh", repo + "/.git/hooks/pre-commit", writes: true))
        #expect(!expected("/opt/homebrew/bin/node", repo + "/.git/config", writes: true))
        #expect(expected("/usr/bin/git", repo + "/.git/config", writes: true))
        #expect(expected("/bin/zsh", repo + "/.git/HEAD"))                                    // reading is fine
    }

    @Test func notYoursOrNotTheirsIsAsked() {
        #expect(!expected("/bin/zsh", "/Users/me/git/cloned/a.ts"))                           // not a repository of yours
        var off = place; off.projects = false
        #expect(!expected("/bin/zsh", repo + "/a.ts", place: off))
        let inside = CustomPlace(path: repo + "/private", isFolder: true, projects: true)                      // you protect a folder in it
        #expect(!expected("/bin/zsh", repo + "/private/plan.md", place: inside))
    }

    @Test func lookupsUpTheTree() {
        #expect(expected("/opt/homebrew/bin/node", "/Users/me/git/package.json"))
        #expect(expected("/Users/me/.local/bin/claude", "/Users/me/git/other"))                // a listing
        #expect(!expected("/Users/me/.local/bin/claude", "/Users/me/git/notes.md"))
        #expect(!expected("/opt/homebrew/bin/node", "/Users/me/git/package.json", writes: true))
        #expect(expected(repo + "/node_modules/.bin/esbuild", "/Users/me/git/package.json"))   // above its own project
        #expect(!expected(repo + "/node_modules/.bin/esbuild", "/Users/me/git/other/package.json"))
        #expect(expected(repo + "/node_modules/.bin/esbuild", "/Users/me/git"))                // listing a folder above it
        #expect(!expected(repo + "/node_modules/.bin/esbuild", "/Users/me/git/other"))
    }

    /// Optional: off until you turn it on, also for a place a build that had it on for every place saved.
    @Test func offUntilYouTurnItOn() throws {
        #expect(!CustomPlace(path: "/Users/me/git", isFolder: true).projects)
        let old = #"{"id":"a","path":"/Users/me/git","isFolder":true,"on":true,"others":"ask","projects":true}"#
        #expect(try !JSONDecoder().decode(CustomPlace.self, from: Data(old.utf8)).projects)
        var on = place; on.projects = true
        let back = try JSONDecoder().decode(CustomPlace.self, from: JSONEncoder().encode(on))
        #expect(back.projects)
    }

    @Test func thePolicyAllowsItAndNamesTheProject() {
        let d = ProtectionPolicy.decideCustom(path: repo + "/a.ts", actor: "/bin/zsh", status: .unclassified, places: [place],
                                              hostwatch: "/H", projects: facts)
        #expect(d?.verdict == .allow && d?.reason == "app's own tools")
        #expect(ProtectionPolicy.decideCustom(path: repo + "/a.ts", actor: "/bin/zsh", status: .dangerous, places: [place],
                                              hostwatch: "/H", projects: facts)?.verdict == .block)       // your decision first
        #expect(ProtectionPolicy.decideCustom(path: repo + "/a.ts", actor: "/bin/zsh", status: .unclassified, places: [place],
                                              hostwatch: "/H", escapes: true, projects: facts)?.verdict == .ask)
    }
}

/// A question your projects' own tools would have spared offers to turn them on for that folder.
@MainActor @Suite struct ProjectToolsOffer {
    @Test func theQuestionOffersItAndTurningItOnAnswers() async {
        _ = TestEnv.ready
        let suite = "pto-\(UUID().uuidString)"
        let m = ProtectionMonitor(defaults: UserDefaults(suiteName: suite)!,
                                  fileURL: FileManager.default.temporaryDirectory.appendingPathComponent(suite))
        var answered: [Int: Bool] = [:]
        m.answer = { id, allow, _ in answered[id] = allow }
        let root = FileManager.default.temporaryDirectory.path + "/pto-\(UUID().uuidString)"
        let repo = root + "/app"
        var facts = ProjectTools.Facts()
        facts.yours = { $0.hasPrefix(repo + "/") ? repo : nil }
        facts.quarantined = { _ in false }
        facts.isFolder = { _ in false }
        m.projectFacts = facts
        m.customPlaces = [CustomPlace(path: root, isFolder: true)]
        m.fileMode = .ask
        for (n, (program, file)) in [("/bin/zsh", repo + "/a.ts"), ("/bin/zsh", repo + "/.env"),
                                     ("/Applications/Slack.app/Contents/MacOS/Slack", repo + "/b.ts")].enumerated() {
            let e = ActivityEvent(kind: .file, time: "12:00:00", pid: 60 + n, ppid: 9, name: (program as NSString).lastPathComponent,
                                  proc: program, target: file, extra: "r", parent: "/bin/zsh")
            m.handleAsk(ProtectionAsk(id: n + 1, event: e, area: .files, reason: "", group: nil,
                                      deadline: Date().addingTimeInterval(30)), status: .unclassified)
        }
        try? await Task.sleep(for: .milliseconds(300))
        #expect(m.prompts.map(\.id) == [1, 2, 3])                     // off: everyone is asked
        let place = m.customPlaces[0].id
        #expect(m.prompts.map(\.projectsHere) == [place, nil, nil])   // not for a secret, not for a stranger
        m.trustProjects(in: place)
        #expect(m.customPlaces[0].projects && answered[1] == true && m.prompts.map(\.id) == [2, 3])
        for id in [2, 3] { m.respond(id, .blockOnce) }
    }
}
