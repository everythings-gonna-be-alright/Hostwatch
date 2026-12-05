import Foundation
import Testing
@testable import Hostwatch

/// Settings ▸ AI ▸ Notices: the AI checks' notices as cards (as before), one line, or off, and for some kinds only.
/// Only what you see changes: the checks run, and the Decision Log keeps what the AI let go on.
@Suite struct AINoticePreferences {
    @Test func everythingShowsUntilYouChoose() {
        let p = AINoticePreference.load(scratchDefaults("hw-np1"))
        #expect(p.style == .cards && AINoticePreference.Kind.allCases.allSatisfy(p.shows))
    }

    @Test func offAndUncheckedKindsShowNothing() {
        let d = scratchDefaults("hw-np2")
        d.set(false, forKey: AINoticePreference.key(.file))
        d.set("compact", forKey: AINoticePreference.styleKey)
        let p = AINoticePreference.load(d)
        #expect(p.style == .compact && p.shows(.launch) && !p.shows(.file) && p.shows(.connection))
        d.set("off", forKey: AINoticePreference.styleKey)
        #expect(!AINoticePreference.Kind.allCases.contains(where: AINoticePreference.load(d).shows))
        d.set("something-old", forKey: AINoticePreference.styleKey)
        #expect(AINoticePreference.load(d).style == .cards)                // an unknown value is the default
    }

    @Test func oneLineNamesWhatIsChecked() {
        #expect(AICheckNotices.checkingLine(["curl"]) == "Checking curl")
        #expect(AICheckNotices.checkingLine(["curl", "python3", "curl"]) == "Checking curl and python3")
        #expect(AICheckNotices.checkingLine(["curl", "python3", "node", "git"]) == "Checking curl, python3 and 2 more")
    }

    @MainActor @Test func aHiddenKindGetsNoNotice() {
        let d = scratchDefaults("hw-np3")
        d.set(false, forKey: AINoticePreference.key(.connection))
        let n = AICheckNotices(defaults: d)
        let net = AICheckNotices.Item(id: "n1", kind: .connection, name: "curl", path: "/usr/bin/curl", subject: "x.example:443", state: .checking)
        let file = AICheckNotices.Item(id: "p1", kind: .file, name: "tool", path: "/tmp/tool", subject: "~/notes.txt", state: .checking)
        n.update([.connection], checking: [net], waiting: [:])
        n.update([.file], checking: [file], waiting: [:])
        #expect(n.items.map(\.id) == ["p1"])
        n.allowed(net, note: "Ordinary.")
        #expect(n.items.map(\.id) == ["p1"])                               // not even its outcome
        d.set("off", forKey: AINoticePreference.styleKey)                    // turned off while one shows: it goes
        n.update([.launch], checking: [], waiting: [:])
        #expect(n.items.isEmpty)
    }
}
