import Foundation
import Testing
@testable import Hostwatch

/// Links, clones, copies, renames and swaps held like opens: a protected file given a second name outside its place
/// would be read from there without a question, so each is judged by the file it starts from and where it ends up.
@Suite struct HoldFileOps {
    let ssh = "/Users/me/.ssh/id_ed25519"
    let chrome = "/Users/me/Library/Application Support/Google/Chrome/Default/"
    var config: HoldConfig {
        HoldConfig(launches: true, files: true, places: [
            HoldPlace(id: "ssh", prefixes: ["/Users/me/.ssh"], owners: ["ssh", "git"]),
            HoldPlace(id: "browsers", prefixes: ["/Users/me/Library/Application Support/Google/Chrome"],
                      names: ["Cookies", "Login Data"]),
            HoldPlace(id: "autostart", prefixes: ["/Users/me/Library/LaunchAgents"], writesOnly: true),
            HoldPlace(id: "mine", prefixes: ["/Users/me/Documents/contracts"], blocked: ["/opt/homebrew/bin/rclone"]),
        ], hostwatch: "/Applications/Hostwatch.app/Contents/MacOS/Hostwatch")
    }

    func op(_ op: HoldOp, _ program: String, _ source: String, _ destination: String, uid: uid_t = 501) -> HoldRequest {
        HoldRequest.fileOp(op, program: program, pid: 901, ppid: 800, source: source, destination: destination,
                           uid: uid, seconds: 30)
    }

    func local(_ r: HoldRequest) -> (allow: Bool, reason: String)? {
        config.local(r, userUID: 501, ours: { _ in false })
    }

    @Test func theSourceIsReadAndTheDestinationWritten() {
        let link = op(.link, "/bin/ln", ssh, "/tmp/k")
        #expect(link.file == ssh && link.mode == "r" && link.other == "/tmp/k" && link.otherMode == "w")
        #expect(op(.clone, "/bin/cp", ssh, "/tmp/k").mode == "r")
        #expect(op(.copy, "/bin/cp", ssh, "/tmp/k").mode == "r")
        let move = op(.rename, "/bin/mv", ssh, "/tmp/k")
        #expect(move.mode == "w" && move.otherMode == "w")
        #expect(op(.exchange, "/usr/bin/python3", ssh, "/tmp/k").mode == "w")
    }

    @Test func aSecondNameOutsideThePlaceIsAskedEvenFromMacOSTools() {
        // `cat` reading the key passes (its risk is the app's), but a link out of ~/.ssh would let anything read it later.
        #expect(local(op(.link, "/bin/ln", ssh, "/tmp/k")) == nil)
        #expect(local(op(.link, "/usr/bin/python3", ssh, "/tmp/k")) == nil)
        #expect(local(op(.clone, "/bin/cp", chrome + "Cookies", "/tmp/c")) == nil)
        #expect(local(op(.copy, "/bin/cp", chrome + "Login Data", "/tmp/l")) == nil)
        #expect(local(op(.rename, "/bin/mv", ssh, "/tmp/k")) == nil)
        #expect(local(op(.exchange, "/usr/bin/python3", "/tmp/k", ssh)) == nil)
    }

    @Test func housekeepingInsideThePlacePassesAsBefore() {
        #expect(local(op(.rename, "/usr/bin/ssh", "/Users/me/.ssh/known_hosts.tmp", "/Users/me/.ssh/known_hosts"))?.allow == true)
        #expect(local(op(.rename, "/bin/mv", ssh, "/Users/me/.ssh/id_ed25519.old"))?.allow == true)   // macOS's tool, same place
        #expect(local(op(.link, "/usr/bin/git", ssh, "/tmp/k"))?.allow == true)                          // expected there
        #expect(local(op(.clone, "/bin/cp", chrome + "History", "/tmp/h"))?.allow == true)               // not a credential store
        #expect(local(op(.rename, "/bin/mv", "/tmp/a", "/tmp/b"))?.allow == true)                       // nothing protected
        #expect(local(op(.link, "/usr/bin/python3", ssh, "/tmp/k", uid: 0))?.allow == true)              // not your process
    }

    @Test func aProtectedDestinationIsAWriteIntoIt() {
        #expect(local(op(.link, "/usr/bin/python3", "/tmp/evil.plist", "/Users/me/Library/LaunchAgents/x.plist")) == nil)
        #expect(local(op(.rename, "/usr/bin/python3", "/tmp/evil.plist", "/Users/me/Library/LaunchAgents/x.plist")) == nil)
        // Moving a file out of a writes-only place isn't a read of anything secret, it is a change there.
        #expect(local(op(.rename, "/usr/bin/python3", "/Users/me/Library/LaunchAgents/x.plist", "/tmp/x")) == nil)
    }

    @Test func yourBlockWinsOnEitherSide() {
        let out = local(op(.copy, "/opt/homebrew/bin/rclone", "/Users/me/Documents/contracts/a.pdf", "/tmp/a.pdf"))
        #expect(out?.allow == false)
        let into = local(op(.rename, "/opt/homebrew/bin/rclone", "/tmp/a.pdf", "/Users/me/Documents/contracts/a.pdf"))
        #expect(into?.allow == false)
    }

    /// The fields the app is sent, as plain text ("true" for a flag): JValue has no equality of its own.
    func sent(_ r: HoldRequest) -> [String: String] {
        var out: [String: String] = [:]
        for (k, v) in r.fields where out[k] == nil {
            switch v {
            case .str(let s): out[k] = s
            case .bool(let b): out[k] = b ? "true" : "false"
            case .int(let i): out[k] = String(i)
            default: break
            }
        }
        return out
    }

    @Test func theAppIsAskedAboutThePathThatDecides() {
        let out = sent(config.focused(op(.link, "/bin/ln", ssh, "/tmp/k")))
        #expect(out["file"] == ssh && out["mode"] == "r" && out["other"] == "/tmp/k")
        #expect(out["op"] == "link" && out["escapes"] == "true")

        let into = sent(config.focused(op(.link, "/usr/bin/python3", "/tmp/evil.plist", "/Users/me/Library/LaunchAgents/x.plist")))
        #expect(into["file"] == "/Users/me/Library/LaunchAgents/x.plist" && into["mode"] == "w")
        #expect(into["other"] == "/tmp/evil.plist" && into["escapes"] == "false")

        // An open is asked about as before: no operation, no second path.
        let open = HoldRequest(what: .open, path: "/usr/bin/python3", pid: 1, ppid: 1, file: ssh, mode: "r", uid: 501, seconds: 30)
        let plain = sent(config.focused(open))
        #expect(plain["op"] == nil && plain["other"] == nil && plain["file"] == ssh)
    }

    @Test func anAnswerIsReusedOnlyForTheSameOperation() {
        let open = HoldRequest(what: .open, path: "/bin/ln", pid: 1, ppid: 1, file: ssh, mode: "r", uid: 501, seconds: 30)
        let link = op(.link, "/bin/ln", ssh, "/tmp/k")
        #expect(open.key != link.key)
        #expect(link.key != op(.link, "/bin/ln", ssh, "/tmp/other").key)
        #expect(link.key == op(.link, "/bin/ln", ssh, "/tmp/k").key)
    }

    @Test func theQuestionSaysWhatHappensToTheFile() {
        #expect(HoldOp.link.title == "link to")
        #expect(HoldOp.rename.title == "move")
        #expect(HoldOp.open.sentence(other: "") == nil)
        let s = HoldOp.link.sentence(other: "/tmp/k") ?? ""
        #expect(s.contains("/tmp/k") && !s.contains(";"))
        for o in [HoldOp.clone, .copy, .rename, .exchange] {
            #expect(o.sentence(other: "/tmp/k")?.contains(";") == false)
        }
    }

    @Test func theSSHCardAsksWhenAMacOSToolLinksAKeyOut() {
        let key = NSHomeDirectory() + "/.ssh/id_ed25519"
        let (pattern, risk, _) = SignatureBuilder.fileTarget(key, mode: "r", actor: "/bin/ln")
        #expect(risk != .high)                                                         // a macOS tool's read is expected
        func decide(_ escapes: Bool) -> ProtectionVerdict? {
            ProtectionPolicy.decideFileAccess(path: key, actor: "/bin/ln", pattern: pattern, status: .unclassified, risk: risk,
                                              writes: false, settings: [:], places: [], apps: [], hostwatch: "/H",
                                              escapes: escapes)?.verdict
        }
        #expect(decide(false) == .allow)
        #expect(decide(true) == .ask)
    }

    @MainActor @Test func theAppReadsTheOperationFromTheCollector() {
        let ask = AppDelegate.protectionAsk(["id": 3, "what": "open", "path": "/bin/ln", "pid": 901, "file": ssh, "mode": "r",
                                             "op": "link", "other": "/tmp/k", "escapes": true, "into": false, "deadline": 20])
        #expect(ask?.area == .files && ask?.op == .link && ask?.other == "/tmp/k" && ask?.escapes == true && ask?.into == false)
        #expect(ask?.event.target == ssh && ask?.event.extra == "r")
        let open = AppDelegate.protectionAsk(["id": 4, "what": "open", "path": "/bin/cat", "file": ssh, "mode": "r"])
        #expect(open?.op == .open && open?.escapes == false)
    }

    @MainActor @Test func macOSToolsDoNotPassYourOwnPlacesForASecondName() {
        let place = CustomPlace(path: "/Users/me/Projects/secret", isFolder: true)
        let finder = "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder"
        let open = ProtectionPolicy.decideCustom(path: "/Users/me/Projects/secret/a", actor: finder, status: .unclassified,
                                                 places: [place])
        #expect(open?.verdict == .allow)
        let link = ProtectionPolicy.decideCustom(path: "/Users/me/Projects/secret/a", actor: "/bin/ln", status: .unclassified,
                                                 places: [place], escapes: true)
        #expect(link?.verdict == .ask)
    }
}
