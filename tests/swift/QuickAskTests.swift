import Foundation
import Testing
@testable import Hostwatch

/// A double-click asks in the quick window where the app offers one, else in the full window.
@MainActor @Suite struct QuickAskTests {
    final class Log { var asked: [String] = [] }

    @Test func aDoubleClickAsksQuicklyWhereItCan() {
        let log = Log()
        let event = ActivityEvent(kind: .exec, time: "", pid: 1, ppid: 0, name: "ls", proc: "/bin/ls", target: "",
                                  extra: "", parent: "", host: "", args: "")
        var actions = HUDActions(openFullScreen: {}, openExclusions: {}, toggleCollector: {}, quit: {},
                                 askAI: { _ in log.asked.append("full") })
        actions.askQuickly(event)
        actions.quickAsk = { _ in log.asked.append("quick") }
        actions.askQuickly(event)
        #expect(log.asked == ["full", "quick"])
        // The short shape keeps the lines the verdict and the pattern's note are read from.
        #expect(AIAnalysis.briefNote.contains("VERDICT") && AIAnalysis.briefNote.contains("What it is:"))
    }
}
