import CryptoKit
import Foundation
import Testing
@testable import Hostwatch

/// Urgent notices (ADR 0027): shown only when they are plain text signed with the developer's key.
@Suite struct UrgentNoticeTests {
    static let key = Curve25519.Signing.PrivateKey()
    static var pub: String { key.publicKey.rawRepresentation.base64EncodedString() }
    static let draft = "Hostwatch notice\nid: 2026-12-03-a\nbelow: 0.26.1\n\nUpdate now: a serious flaw\nVersion 0.26.1 fixes it.\nSee the release page.\n"

    static func signed(_ draft: String = draft) throws -> Data { Data(try NoticeFormat.sign(Data(draft.utf8), with: key).utf8) }

    @Test func aSignedNoticeReads() throws {
        let n = try NoticeFormat.verify(Self.signed(), key: Self.pub)
        #expect(n.id == "2026-12-03-a" && n.title == "Update now: a serious flaw" && n.below == "0.26.1")
        #expect(n.body == "Version 0.26.1 fixes it.\nSee the release page.")
    }

    @Test func unsignedAlteredOrSomeoneElsesIsIgnored() throws {
        #expect(throws: NoticeFormat.Problem.unsigned) { try NoticeFormat.verify(Data(Self.draft.utf8), key: Self.pub) }
        let altered = String(decoding: try Self.signed(), as: UTF8.self).replacingOccurrences(of: "release page", with: "evil.example")
        #expect(throws: NoticeFormat.Problem.badSignature) { try NoticeFormat.verify(Data(altered.utf8), key: Self.pub) }
        let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        #expect(throws: NoticeFormat.Problem.badSignature) { try NoticeFormat.verify(Self.signed(), key: other) }
        #expect(throws: NoticeFormat.Problem.badSignature) { try NoticeFormat.verify(Self.signed(), key: NoticeFormat.publicKey) }
    }

    @Test func onlyPlainText() throws {
        // Direction overrides make text read differently than it is, zero-width and control characters hide things.
        for bad in ["\u{202E}", "\u{200B}", "\u{0007}", "\u{E000}", "\r"] {
            #expect(throws: NoticeFormat.Problem.notText) { try NoticeFormat.parse(Data(Self.draft.replacingOccurrences(of: "flaw", with: "fl\(bad)aw").utf8)) }
        }
        #expect(throws: NoticeFormat.Problem.notText) { try NoticeFormat.parse(Data([0xFF, 0xFE, 0x00])) }
        #expect(throws: NoticeFormat.Problem.tooLarge) { try NoticeFormat.parse(Data(repeating: 65, count: NoticeFormat.maxBytes + 1)) }
        #expect(throws: NoticeFormat.Problem.tooLong) { try NoticeFormat.parse(Data((Self.draft + String(repeating: "x\n", count: 50)).utf8)) }
        // Other languages and punctuation are text.
        #expect(try NoticeFormat.parse(Data(Self.draft.replacingOccurrences(of: "flaw", with: "вразливість — «важливо»").utf8)).notice.title.contains("вразливість"))
    }

    @Test func strictShape() {
        #expect(throws: NoticeFormat.Problem.notANotice) { try NoticeFormat.parse(Data("<html>\nid: x\n\nHi\n".utf8)) }
        #expect(throws: NoticeFormat.Problem.noID) { try NoticeFormat.parse(Data("Hostwatch notice\n\nHi\n".utf8)) }
        #expect(throws: NoticeFormat.Problem.noTitle) { try NoticeFormat.parse(Data("Hostwatch notice\nid: a\n\n\n".utf8)) }
        for field in ["url: https://example.com", "id: a b", "until: soon", "signature: abc"] {
            #expect(throws: (any Error).self) { try NoticeFormat.parse(Data("Hostwatch notice\nid: a\n\(field)\n\nHi\n".utf8)) }
        }
    }

    @Test func aWindowsEditorAndATrailingLineStillVerify() throws {
        let crlf = String(decoding: try Self.signed(), as: UTF8.self).replacingOccurrences(of: "\n", with: "\r\n") + "\r\n"
        #expect(try NoticeFormat.verify(Data(crlf.utf8), key: Self.pub).id == "2026-12-03-a")
    }

    @Test func whoSeesIt() {
        let n = UrgentNotice(id: "a", title: "t", body: "", below: "0.26.1", until: Date(timeIntervalSince1970: 2_000_000_000))
        #expect(n.applies(version: "0.26.0", now: Date(timeIntervalSince1970: 1_900_000_000)))
        #expect(!n.applies(version: "0.26.1", now: Date(timeIntervalSince1970: 1_900_000_000)))     // fixed already
        #expect(!n.applies(version: "0.26.0", now: Date(timeIntervalSince1970: 2_000_000_001)))     // expired
    }

    @MainActor @Test func theCheckerShowsANewNoticeOnceUntilRead() async throws {
        let defaults = UserDefaults(suiteName: "UrgentNoticeTests-\(UUID())")!
        let checker = NoticeChecker(version: "0.26.0", defaults: defaults)
        checker.publicKey = Self.pub
        let body = try Self.signed()
        let status = Box(200)
        checker.fetch = { req in
            #expect(req.url == NoticeChecker.url)
            return (body, HTTPURLResponse(url: req.url!, statusCode: status.value, httpVersion: nil, headerFields: nil)!)
        }
        var shown: [String] = []
        checker.onNew = { shown.append($0.id) }
        let t0 = Date()
        #expect(await checker.check(now: t0)?.id == "2026-12-03-a")
        _ = await checker.check(now: t0.addingTimeInterval(60))                 // put off: not at every check
        #expect(shown == ["2026-12-03-a"])
        _ = await checker.check(now: t0.addingTimeInterval(3 * 3600))           // the next scheduled check: again
        #expect(shown.count == 2)
        checker.markRead("2026-12-03-a")
        _ = await checker.check(now: t0.addingTimeInterval(7 * 3600))
        #expect(shown.count == 2 && checker.current?.id == "2026-12-03-a")
        status.value = 404                                                      // withdrawn
        #expect(await checker.check() == nil && checker.current == nil)
    }

    @MainActor @Test func aForgedNoticeIsNeverShown() async {
        let checker = NoticeChecker(version: "0.26.0", defaults: UserDefaults(suiteName: "UrgentNoticeTests-\(UUID())")!)
        checker.publicKey = Self.pub
        let forged = Data("Hostwatch notice\nid: x\nsignature: \(Data(repeating: 1, count: 64).base64EncodedString())\n\nRun this to fix your Mac\n".utf8)
        checker.fetch = { req in (forged, HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!) }
        var shown = 0
        checker.onNew = { _ in shown += 1 }
        #expect(await checker.check() == nil)
        #expect(shown == 0 && checker.lastProblem?.contains("signature") == true)
    }

    final class Box: @unchecked Sendable {      // set by the test between checks, read by the fetch it awaits
        var value: Int
        init(_ v: Int) { value = v }
    }
}
