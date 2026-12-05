import AppKit
import SwiftUI
import Testing
@testable import Hostwatch

extension QuestionWindowSuites {
    /// Launch and file questions in one window, as the firewall's: the card for one, a list beside it for more.
    @MainActor @Suite(.serialized) struct ProtectionQuestionWindow {
        func monitor() -> ProtectionMonitor {
            _ = TestEnv.ready
            let suite = "pq-\(UUID().uuidString)"
            let m = ProtectionMonitor(defaults: UserDefaults(suiteName: suite)!,
                                      fileURL: FileManager.default.temporaryDirectory.appendingPathComponent(suite))
            m.answer = { _, _, _ in }
            m.launchMode = .ask
            return m
        }

        func inbox(_ m: ProtectionMonitor) -> ProtectionQuestionsPanel {
            let window = ProtectionQuestionsPanel(questions: ProtectionQuestions(protection: m) { e in
                let me = LaunchStep(pid: e.pid, ppid: e.ppid, path: e.target, args: e.args, source: .launch)
                return LaunchChainReport(process: me, steps: [], broken: false, session: nil)
            })
            m.onPromptsChange = { window.refresh() }
            return window
        }

        /// A launch the collector holds, with `seconds` to answer.
        func ask(_ m: ProtectionMonitor, _ n: Int, seconds: TimeInterval = 30) {
            let path = "/usr/bin/curl"
            let e = ActivityEvent(kind: .exec, time: "12:00:00", pid: 4000 + n, ppid: 9, name: "curl", proc: path, target: path,
                                  extra: "", parent: "/bin/zsh", args: "curl https://host\(n).example.com")
            m.handleAsk(ProtectionAsk(id: n, event: e, area: .launches, reason: "", group: nil,
                                      deadline: Date().addingTimeInterval(seconds)), status: .unclassified)
        }

        func settle() async { try? await Task.sleep(for: .milliseconds(900)) }

        @Test func aBurstIsOneWindowWithTheList() async throws {
            let m = monitor()
            let window = inbox(m)
            for n in 1...3 { ask(m, n) }
            await settle()
            defer { m.prompts.map(\.id).forEach { m.respond($0, .blockOnce) } }
            let panel = try #require(window.panel)
            #expect(m.prompts.count == 3 && window.questions.showList)
            #expect(panel.frame.width == QuestionCard.width + QuestionInboxView<ProtectionAsk, ProtectionQuestions>.listWidth + 2 * DS.floatingRoom)
            #expect(window.questions.selection == [1])                              // the oldest, chosen in the list
            #expect(NSApp.windows.filter { $0.isVisible && $0 is GlassPanel }.count == 1)
        }

        @Test func downToOneTheListStays() async throws {
            let m = monitor()
            let window = inbox(m)
            for n in 1...3 { ask(m, n) }
            await settle()
            let wide = try #require(window.panel).frame
            window.questions.answer([2, 3], .allowOnce)
            await settle()
            defer { m.prompts.map(\.id).forEach { m.respond($0, .blockOnce) } }
            let panel = try #require(window.panel)
            #expect(m.prompts.map(\.id) == [1] && window.questions.showList && panel.frame.width == wide.width)
            #expect(window.questions.selection == [1])
        }

        /// Only the card's question used to run out: one waiting in the list leaves it when its time is up.
        @Test func aQuestionInTheListRunsOutToo() async throws {
            let m = monitor()
            let window = inbox(m)
            ask(m, 1)
            ask(m, 2, seconds: 0.3)
            await settle()
            defer { m.prompts.map(\.id).forEach { m.respond($0, .blockOnce) } }
            window.questions.expireDue()
            #expect(m.prompts.map(\.id) == [1])
        }

        @Test func severalChosenAreAnsweredTogether() async throws {
            let m = monitor()
            let window = inbox(m)
            for n in 1...4 { ask(m, n) }
            await settle()
            defer { m.prompts.map(\.id).forEach { m.respond($0, .blockOnce) } }
            window.questions.answerOnce([1, 3], allow: true)
            #expect(m.prompts.map(\.id) == [2, 4])
            #expect(window.questions.sameProgram(as: m.prompts[0], in: window.questions.waiting).count == 2)
        }
    }
}
