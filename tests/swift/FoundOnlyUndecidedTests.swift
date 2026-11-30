import Foundation
import Testing
@testable import Hostwatch

/// Protection ▸ Found lists only what nobody decided yet: what your rule about a program, or your own mark on its
/// pattern, already decides is in the Decision Log, not waiting for you again.
@MainActor @Suite struct FoundOnlyUndecided {
    func facts(_ program: String = "/usr/bin/curl", host: String = "evil.example") -> FirewallFacts {
        FirewallFacts(program: program, proto: "TCP", ip: "93.184.216.34", port: "443", host: host, risk: .normal, riskReason: "",
                      knownBad: "", patternKey: "net|\(program)|TCP internet:443")
    }

    @Test func yourAppRuleDecidesButTheBlanketBlockDoesNot() {
        var card = AppRules(app: "/usr/bin/curl")
        card.everywhere = .block
        #expect(FirewallPolicy.decide(facts(), status: .unclassified, app: card, hostwatch: "/hw").byYou)
        // Any other program: Block covers programs nobody decided: Found is where you spot one to allow.
        let blanket = FirewallPolicy.decide(facts(), status: .unclassified, blockedEverywhere: true, hostwatch: "/hw")
        #expect(blanket.verdict == .block && !blanket.byYou)
    }

    @Test func aMarkedPatternIsYoursOnlyWhenYouMarkedIt() {
        #expect(FirewallPolicy.decide(facts(), status: .dangerous, statusByYou: true, hostwatch: "/hw").byYou)
        #expect(!FirewallPolicy.decide(facts(), status: .dangerous, statusByYou: false, hostwatch: "/hw").byYou)   // an AI's
    }

    @Test func anAppsFileRuleIsYours() {
        var r = AppFileRules(app: "/Applications/Cursor.app")
        r.everywhere = .block
        let path = NSHomeDirectory() + "/.ssh/id_ed25519"
        let actor = "/Applications/Cursor.app/Contents/MacOS/Cursor"
        let (pattern, risk, _) = SignatureBuilder.fileTarget(path, mode: "r", actor: actor)
        let d = ProtectionPolicy.decideFileAccess(path: path, actor: actor, pattern: pattern, status: .unclassified, risk: risk,
                                                  writes: false, settings: [:], places: [], apps: [r], hostwatch: "/hw")
        #expect(d?.verdict == .block && d?.byYou == true)
    }

    @Test func toReviewLeavesOutWhatYouDecided() {
        let suite = "found-\(UUID().uuidString)"
        let m = ProtectionMonitor(defaults: UserDefaults(suiteName: suite)!,
                                  fileURL: FileManager.default.temporaryDirectory.appendingPathComponent(suite))
        m.launchMode = .watch
        func launch(_ path: String, pid: Int) -> ActivityEvent {
            ActivityEvent(kind: .exec, time: "12:00:00", pid: pid, ppid: 9, name: (path as NSString).lastPathComponent,
                          proc: path, target: path, extra: "", parent: "/bin/zsh")
        }
        var mine = launch("/tmp/marked-by-you", pid: 1)
        var open = launch("/tmp/nobody-decided", pid: 2)
        m.consider(&mine, status: .dangerous)
        m.consider(&open, status: .unclassified)
        #expect(m.findings.count == 2)
        m.decidedByYou = { $0 == mine.signatureKey }
        #expect(m.toReview.map(\.patternKey) == [open.signatureKey])
    }
}
