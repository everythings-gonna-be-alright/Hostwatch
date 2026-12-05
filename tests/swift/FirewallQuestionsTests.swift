import AppKit
import SwiftUI
import Testing
@testable import Hostwatch

extension QuestionWindowSuites {
    /// The firewall's questions in one window: the card for one, a deck for more, never a window each.
    @MainActor @Suite(.serialized) struct FirewallQuestionWindow {
        func firewall() -> FirewallMonitor {
            _ = TestEnv.ready
            let fw = FirewallMonitor(defaults: scratchDefaults("hw-fq"),
                                     fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("fq-\(UUID()).json"))
            fw.answer = { _, _, _ in }
            fw.mode = .ask
            return fw
        }

        /// Distinct destinations and patterns, so one answer doesn't answer the others.
        func ask(_ fw: FirewallMonitor, _ proc: String, pid: Int, _ n: Int) {
            fw.handleAsk(key: "k\(pid)-\(n)", event: net(proc, pid: pid, to: "93.184.\(n).34:443", host: "host\(n).example\(n).com"))
        }

        /// Awaited, not a run loop turned by hand: the window's next steps are queued on the main thread, which a nested
        /// run loop inside a main-thread test never reaches.
        func settle() async {
            try? await Task.sleep(for: .milliseconds(900))
        }

        /// Until `done`, up to 5 s: a fixed pause failed when the whole suite ran beside a release build.
        func settle(until done: () -> Bool) async {
            let end = Date().addingTimeInterval(5)
            while !done(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
        }

        @Test func oneQuestionIsTodaysCardAtItsSize() async throws {
            let fw = firewall()
            ask(fw, "/usr/bin/curl", pid: 7, 1)
            let window = FirewallQuestionsPanel(questions: FirewallQuestions(firewall: fw))
            window.refresh()
            defer { fw.prompts.forEach { fw.resolve($0.id, allow: false, once: true) }; window.refresh() }
            let panel = try #require(window.panel)
            // Today's window, as shown: it fits itself again once its text settles.
            let card = QuestionPanel.make(FirewallPromptView(firewall: fw, id: try #require(fw.prompts.first?.id)))
            QuestionPanel.show(card, slot: 0)
            await settle()
            defer { card.orderOut(nil) }
            // Within a point: today's window measures its card again inside the window (half points on a Retina screen),
            // this one measures it before. The card itself is the same view at the same width.
            #expect(panel.frame.width == card.frame.width && abs(panel.frame.height - card.frame.height) <= 1,
                    "\(panel.frame.size) vs today's \(card.frame.size)")
            #expect(panel.frame.width == QuestionCard.width + 2 * DS.floatingRoom)
        }

        @Test func tenQuestionsAreOneDeck() async throws {
            let fw = firewall()
            for n in 1...10 { ask(fw, n <= 6 ? "/opt/homebrew/bin/node" : "/usr/bin/curl", pid: n <= 6 ? 7 : 8, n) }
            let window = FirewallQuestionsPanel(questions: FirewallQuestions(firewall: fw))
            window.refresh()
            await settle()
            defer { fw.prompts.forEach { fw.resolve($0.id, allow: false, once: true) }; window.refresh() }
            let panel = try #require(window.panel)
            #expect(panel.frame.width == QuestionCard.width + 2 * DS.floatingRoom)      // as wide as one question
            #expect(window.questions.shown?.id == fw.prompts[0].id)                       // the oldest in front
            #expect(NSApp.windows.filter { $0.isVisible && $0 is GlassPanel }.count == 1)
        }

        /// Answered, the one after it comes forward. Down to one, the card keeps its height: the buttons stay put.
        @Test func answeredTheNextComesForwardAndTheButtonsStayPut() async throws {
            let fw = firewall()
            for n in 1...3 { ask(fw, "/usr/bin/curl", pid: 8, n) }
            let window = FirewallQuestionsPanel(questions: FirewallQuestions(firewall: fw))
            fw.onPromptsChange = { window.refresh() }
            window.refresh()
            await settle()
            let deck = try #require(window.panel).frame
            let second = fw.prompts[1].id
            window.questions.step(1)
            #expect(window.questions.shown?.id == second)
            window.questions.answer([second], allow: false, once: true)
            await settle()
            #expect(window.questions.shown?.id == fw.prompts[1].id)                       // the third, in its place
            window.questions.answer([fw.prompts[1].id], allow: false, once: true)
            await settle()
            defer { fw.prompts.forEach { fw.resolve($0.id, allow: false, once: true) } }
            let panel = try #require(window.panel)
            #expect(fw.prompts.count == 1 && window.questions.shown?.id == fw.prompts[0].id)
            #expect(panel.frame.width == deck.width)
            // Where it was (within the half point a rounded origin can move), as tall: the answers haven't moved.
            #expect(abs(panel.frame.midX - deck.midX) <= 1 && abs(panel.frame.midY - deck.midY) <= 1)
            #expect(panel.frame.height >= deck.height - 1, "\(panel.frame.size) vs \(deck.size)")
        }

        @Test func steppingGoesRoundTheDeck() {
            let fw = firewall()
            for n in 1...3 { ask(fw, "/usr/bin/curl", pid: 8, n) }
            let questions = FirewallQuestions(firewall: fw)
            questions.tidy()
            #expect(questions.shown?.id == fw.prompts[0].id)
            questions.step(-1)
            #expect(questions.shown?.id == fw.prompts[2].id)
            questions.step(1)
            #expect(questions.shown?.id == fw.prompts[0].id)
            fw.prompts.forEach { fw.resolve($0.id, allow: false, once: true) }
        }

        @Test func aProgramsQuestionsAreAnsweredTogether() {
            let fw = firewall()
            for n in 1...4 { ask(fw, "/usr/bin/curl", pid: 8, n) }
            let questions = FirewallQuestions(firewall: fw)
            questions.answerOnce(fw.prompts.prefix(3).map(\.id), allow: true)
            #expect(fw.prompts.count == 1)
            fw.prompts.forEach { fw.resolve($0.id, allow: false, once: true) }
        }

        @Test func aProgramWhoseLaunchIsAskedAboutWaits() {
            let fw = firewall()
            ask(fw, "/usr/bin/curl", pid: 8, 1)
            ask(fw, "/opt/homebrew/bin/node", pid: 9, 2)
            let waiting = FirewallQuestions.waiting(fw.prompts, held: [9])
            #expect(waiting.map(\.event.pid) == [8])
            #expect(FirewallQuestions.shown(waiting, current: nil, position: 0)?.event.pid == 8)
            fw.prompts.forEach { fw.resolve($0.id, allow: false, once: true) }
        }

        @Test func theSameProgramsQuestionsGoTogether() {
            let fw = firewall()
            for n in 1...3 { ask(fw, "/opt/homebrew/bin/node", pid: 7, n) }
            ask(fw, "/usr/bin/curl", pid: 8, 4)
            let same = FirewallQuestions.sameProgram(as: fw.prompts[0], in: fw.prompts)
            #expect(same.count == 3 && same.allSatisfy { $0.event.name == "node" })
            fw.prompts.forEach { fw.resolve($0.id, allow: false, once: true) }
        }
    }
}
