import AppKit
import SwiftUI
import Testing
@testable import Hostwatch

/// macOS 27.3 lists no app in Full Disk Access by itself: the setup window has to say every step.
@Suite struct FullDiskAccessGuideTests {
    private func version(_ major: Int, _ minor: Int) -> OperatingSystemVersion { .init(majorVersion: major, minorVersion: minor, patchVersion: 0) }

    @Test func from27_3YouAddTheApp() {
        #expect(!FullDiskAccessGuide.mustAdd(version(26, 5)) && !FullDiskAccessGuide.mustAdd(version(27, 2)))
        #expect(FullDiskAccessGuide.mustAdd(version(27, 3)) && FullDiskAccessGuide.mustAdd(version(28, 0)))
    }

    /// 27.3 dropped `com.apple.preference.security?Privacy_AllFiles`.
    @Test func theLinkIsApplesCurrentOne() {
        #expect(FullDiskAccessGuide.settings.absoluteString == "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles")
    }

    @Test func theButtonsAreNamedAsTheMacShowsThem() {
        let table: [String: Any] = [
            "LocProvenance": ["x": 1],
            "en": ["ALL_FILES": "Full Disk Access", "FDA_ASK_BYPASS": "Bypass System Protections"],
            "uk": ["ALL_FILES": "Повний доступ до диска", "FDA_ASK_BYPASS": "Обхід системних захистів", "FDA_REVIEW_ALLOW": "%@ odd"],
        ]
        let uk = FullDiskAccessGuide.Names(table: table, languages: ["uk-UA", "en-GB"])
        #expect(uk.page == "Повний доступ до диска" && uk.bypass == "Обхід системних захистів")
        #expect(uk.turnOn == "Turn On Full Disk Access" && uk.folders == "Choose Folders")      // odd or missing: English
        #expect(FullDiskAccessGuide.Names(table: table, languages: ["en-GB"]) == .init())
        #expect(FullDiskAccessGuide.Names(table: [:], languages: ["uk-UA"]) == .init())
        let steps = FullDiskAccessGuide.steps(uk, mustAdd: true)
        #expect(steps.map(\.control) == [.row(uk.page), .add, .button(uk.bypass), .button("OK"), .button(uk.turnOn)])
        #expect(steps[2].title == "Click Обхід системних захистів" && steps[2].place.contains(uk.folders))
    }

    /// The first place that exists decides. Safari's folder alone, shared by "Choose Folders", isn't the whole disk.
    @Test func aSharedFolderIsNotTheWholeDisk() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hw-fda-\(UUID().uuidString)")
        let safari = dir.appendingPathComponent("Safari"), db = dir.appendingPathComponent("TCC.db")
        try FileManager.default.createDirectory(at: safari, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("x".utf8).write(to: db)
        #expect(FullDiskAccessGuide.canRead([db.path, safari.path]))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: db.path)
        #expect(!FullDiskAccessGuide.canRead([db.path, safari.path]))
        #expect(FullDiskAccessGuide.canRead([dir.appendingPathComponent("none").path, safari.path]))
    }

    /// Every press says where it is and why, in short lines.
    @Test func everyStepSaysWhereAndWhy() {
        for mustAdd in [true, false] {
            let steps = FullDiskAccessGuide.steps(.init(), mustAdd: mustAdd)
            #expect(steps.count == (mustAdd ? 5 : 2))
            for s in steps {
                #expect(!s.place.isEmpty && !s.why.isEmpty && s.place.count < 80 && s.why.count < 120, "\(s.title)")
                #expect(!s.place.contains(";") && !s.why.contains(";"))
            }
        }
        #expect(FullDiskAccessGuide.steps(.init(), mustAdd: true, folder: "Tools")[1].place.contains("Hostwatch in Tools"))
        #expect(FullDiskAccessGuide.ifAskedToQuit(.init(), mustAdd: true).contains("Quit Later"))
        #expect(FullDiskAccessGuide.folder(of: "/private/var/folders/x/AppTranslocation/1/d/Hostwatch.app") == "the folder you keep it in")
    }

    /// Beside System Settings, whole on the screen, a small one too.
    @Test func theGuideStandsAtTheEdge() {
        let size = CGSize(width: 440, height: 660)
        let f = FullDiskAccessGuide.frame(size, on: CGRect(x: 0, y: 80, width: 1465, height: 770))
        #expect(f.maxX == 1449 && f.midY == 465)
        let small = CGRect(x: -1024, y: 0, width: 1024, height: 700)
        #expect(small.contains(FullDiskAccessGuide.frame(size, on: small)))
        #expect(FullDiskAccessGuide.frame(size, on: CGRect(x: 0, y: 0, width: 400, height: 600)).origin == .zero)
    }

    /// Both pages have one size: the longest language must not push the buttons out.
    @MainActor @Test func thePagesFitTheWindow() {
        var de = FullDiskAccessGuide.Names(), el = FullDiskAccessGuide.Names()
        de.bypass = "Schutzfunktionen des Systems umgehen"; de.turnOn = "Festplattenvollzugriff aktivieren"
        de.page = "Festplattenvollzugriff"; de.folders = "Ordner auswählen"; de.quitLater = "Später beenden"
        el.turnOn = "Ενεργοποίηση της Πλήρους πρόσβασης στον δίσκο"; el.bypass = "Bỏ qua các biện pháp bảo vệ hệ thống"
        el.quitLater = "Închideți aplicația mai târziu"
        for (page, mustAdd, names) in [(FullDiskAccessSetup.Page.why, true, FullDiskAccessGuide.Names()), (.guide, true, .init()), (.guide, true, de), (.guide, true, el), (.guide, false, .init())] {
            let setup = FullDiskAccessSetup(afterFailure: false, previewGranted: false, mustAdd: mustAdd)
            setup.preview(page, names)
            let size = FullDiskAccessView.size(page, mustAdd: mustAdd)
            let view = FullDiskAccessView(setup: setup, start: {}, close: {}, startAnyway: {})
            // What it needs, with room to breathe, and in its real window: the title bar takes nothing from the page.
            let needs = NSHostingView(rootView: view.content.frame(width: size.width).hostwatchStyle()).fittingSize.height
            #expect(needs <= size.height - 8, "\(page) \(mustAdd) \(needs)")
            let host = FullDiskAccessView.host(view), window = FullDiskAccessView.window(size: size, content: host)
            host.sizingOptions = [.intrinsicContentSize]
            window.layoutIfNeeded()
            #expect(host.fittingSize == size, "\(page) \(host.fittingSize)")
            window.close()
        }
    }

    /// Opening System Settings turns to the guide, Back returns, and the window hears of each.
    @MainActor @Test func theWindowFollowsThePage() {
        let setup = FullDiskAccessSetup(afterFailure: false, previewGranted: false, mustAdd: true)
        var turned: [FullDiskAccessSetup.Page] = []
        setup.turned = { turned.append($0) }
        setup.preview(.guide)
        setup.preview(.guide)
        setup.back()
        #expect(turned == [.guide, .why] && FullDiskAccessSetup(afterFailure: false, previewGranted: true).page == .ready)
    }
}
