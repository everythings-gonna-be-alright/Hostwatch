import Foundation
import Testing
@testable import Hostwatch

/// Settings: every setting the assistant can point at has its page, search finds settings by the words people use,
/// Overview's checks say Ready only with the collector, and Undo and Restore Defaults put values back.
@Suite struct SettingsWindowTests {
    @Test func everySettingTheAssistantPointsAtHasAPage() {
        let settingsPlaces: Set<AssistantPlace> = [.settings, .settingsNotifications, .settingsHUD, .settingsDetection,
                                                   .settingsAI, .settingsHistory]
        for e in AssistantElement.allCases {
            let inSettings = e.place.map(settingsPlaces.contains) ?? false
            #expect((SettingsPage.of(e) != nil) == inSettings, "\(e)")
        }
        for place in settingsPlaces { #expect(SettingsPage.of(place) != nil) }
    }

    @Test func pagesOfAGroupSitTogether() {
        let groups = SettingsPage.allCases.compactMap(\.group)
        var seen: [SettingsPage.Group] = []
        for g in groups where seen.last != g {
            #expect(!seen.contains(g), "\(g) is split in the sidebar")
            seen.append(g)
        }
        #expect(SettingsPage.allCases.first == .overview && SettingsPage.overview.group == nil)
    }

    @Test func searchFindsSettingsByTheirOtherWords() {
        #expect(SettingsIndex.search("password").first?.title == "ThreatFox and MalwareBazaar")
        #expect(SettingsIndex.search("freeze").first?.element == .hold)
        #expect(SettingsIndex.search("cpu").contains { $0.element == .heavyProcesses })
        #expect(SettingsIndex.search("microphone").first?.page == .assistant)
        #expect(SettingsIndex.search("   ").isEmpty)
        #expect(SettingsIndex.search("zzzz nothing").isEmpty)
    }

    @Test func aTitleThatStartsWithTheQuestionComesFirst() {
        #expect(SettingsIndex.search("hold").first?.title == "Hold suspicious processes")
        #expect(SettingsIndex.search("history size").first?.element == .historySize)
        let all = SettingsIndex.search("e", limit: 500)
        #expect(Set(all.map { "\($0.page)|\($0.title)" }).count == all.count, "a result is listed twice")
    }

    @Test @MainActor func theSearchMarksWhatYouTyped() {
        let text = SettingsWindowView.marked("Hold suspicious processes", "SUSP")
        let bold = text.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }.map { String(text[$0.range].characters) }
        #expect(bold == ["susp"])
    }

    @Test func theFlowShowsWhatLeavesTheMac() {
        let hybrid = AIFlow.nodes(engine: .hybrid, local: .apple, server: nil, serverIsLocal: true)
        #expect(hybrid.map(\.title) == ["This Mac", "Apple On-Device", "Claude"])
        #expect(hybrid.map(\.leavesMac) == [false, false, true])
        let local = AIFlow.nodes(engine: .onDevice, local: .custom, server: "127.0.0.1", serverIsLocal: true)
        #expect(local.count == 2 && !local.contains { $0.leavesMac })
        let remote = AIFlow.nodes(engine: .onDevice, local: .custom, server: "gpu.example", serverIsLocal: false)
        #expect(remote.last?.leavesMac == true)
        #expect(AIFlow.nodes(engine: .claude, local: .apple, server: nil, serverIsLocal: true).map(\.title) == ["This Mac", "Claude"])
        let codex = AIFlow.nodes(engine: .claude, local: .apple, server: nil, serverIsLocal: true, strong: "Codex", strongCompany: "OpenAI")
        #expect(codex.last == AIFlowNode(title: "Codex", detail: "sent to OpenAI", leavesMac: true))
        let ownServer = AIFlow.nodes(engine: .hybrid, local: .apple, server: nil, serverIsLocal: true, strong: "127.0.0.1",
                                     strongCompany: "127.0.0.1", strongLeaves: false)
        #expect(ownServer.last == AIFlowNode(title: "127.0.0.1", detail: "the rest, on this Mac", leavesMac: false))
        #expect(SettingsIndex.search("codex").first?.title == "Cloud provider")
    }

    private func facts(collector: Bool = true, fda: Bool = true, update: String? = nil) -> SettingsFacts {
        let now = Date()
        return SettingsFacts(collectorRunning: collector, collectorStatus: "Running", fullDiskAccess: fda, sealed: true,
                             notificationsOn: true, listsOn: true, listsUpdated: now.addingTimeInterval(-3600),
                             version: "0.30.0", update: update, aiReady: true, aiDetail: "Local Model", now: now)
    }

    @Test func readyNeedsTheCollector() {
        let all = SettingsChecks.checks(facts())
        #expect(all.allSatisfy { $0.ok })
        #expect(SettingsChecks.headline(all) == ("Ready", "Everything Hostwatch needs is in place."))
        let noFDA = SettingsChecks.checks(facts(fda: false))
        #expect(SettingsChecks.headline(noFDA).title == "Ready")
        #expect(SettingsChecks.headline(noFDA).sentence.hasPrefix("One thing needs you: Full Disk Access."))
        #expect(noFDA.first { !$0.ok }?.fix == .fullDiskAccess)
        let down = SettingsChecks.checks(facts(collector: false, update: "0.31.0"))
        #expect(SettingsChecks.headline(down).title == "Not protected")
        #expect(down.first { $0.id == "update" }?.fix == .openRelease)
    }

    @Test func staleListsAskForAnUpdate() {
        var f = facts()
        f.listsUpdated = f.now.addingTimeInterval(-3 * 86_400)
        #expect(SettingsChecks.checks(f).first { $0.id == "lists" }.map { !$0.ok && $0.fix == .updateLists } == true)
    }

    @MainActor final class Box { var size = 2, sound = true }

    @MainActor private func state(_ box: Box) -> SettingsState {
        let ui = SettingsState()
        ui.values = [
            .make("t.size", .hud, "Text size", default: 2, get: { box.size }, set: { box.size = $0 }),
            .make("t.sound", .notifications, "Sounds", default: true, get: { box.sound }, set: { box.sound = $0 }),
        ]
        ui.tick()
        return ui
    }

    @Test @MainActor func undoPutsBackWhereADragBegan() {
        let box = Box(), ui = state(box)
        #expect(ui.changed.isEmpty && ui.toast == nil)
        box.size = 3; ui.tick()
        box.size = 4; ui.tick()
        #expect(ui.toast?.text == "Text size changed" && ui.changed == ["t.size"] && ui.changedCount(.hud) == 1)
        ui.undo()
        #expect(box.size == 2 && ui.toast == nil && ui.changed.isEmpty)
    }

    @Test @MainActor func restoreDefaultsTouchesOnlyItsPage() {
        let box = Box(), ui = state(box)
        box.size = 5; box.sound = false; ui.tick()
        #expect(ui.toast == nil, "two settings changed at once is no single change to undo")
        ui.restoreDefaults(.hud)
        #expect(box.size == 2 && !box.sound && ui.changed == ["t.sound"])
        #expect(ui.toast?.text == "Text size restored")
        ui.undo()
        #expect(box.size == 5)
    }
}
