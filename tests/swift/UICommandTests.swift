import Testing
@testable import Hostwatch

/// Short commands Hostwatch carries out by itself, without a model or the chat.
@MainActor @Suite struct UICommandTests {
    private func p(_ s: String, on page: AssistantPlace = .events) -> UICommand? { UICommand.parse(s, on: page) }

    @Test func pagesOpenByNameAlone() {
        #expect(p("Open the firewall") == .open(.firewall) && p("network") == .open(.network) && p("Settings AI") == .open(.settingsAI))
        #expect(p("running now please") == .open(.runningNow))
    }

    @Test func filtersTakeThePageNamedOrTheOneShown() {
        #expect(p("filter by curl") == .filter(.events, "curl"))
        #expect(p("Filter events by curl") == .filter(.events, "curl"))
        #expect(p("search the network for apple.com") == .filter(.network, "apple.com"))
        #expect(p("show only Google Chrome", on: .runningNow) == .filter(.runningNow, "Google Chrome"))
        #expect(p("filter curl in stories") == .filter(.stories, "curl"))
        #expect(p("clear the filter", on: .network) == .filter(.network, ""))
        #expect(p("filter by curl", on: .firewall) == nil)                     // a page without a list to filter
    }

    @Test func selectionsNameWhatToLightUp() {
        #expect(p("select Slack") == .select(.events, "Slack"))
        #expect(p("highlight apple.com on the network page") == .select(.network, "apple.com"))
        #expect(p("please highlight the pause button") == .select(.events, "pause button"))
    }

    /// A question stays a question: the assistant answers it in the chat.
    @Test func questionsAreNotCommands() {
        for q in ["highlight what uses the most CPU", "what ran today?", "select the processes that connected to x.com",
                  "filter", "search for a very long phrase with many words in it", "show events of curl", "open the story about curl"] {
            #expect(p(q) == nil, "\(q)")
        }
    }
}

/// The empty chat's examples of things to have done: each a UI command, or one of the few that need the assistant.
@MainActor @Suite struct ActionExampleTests {
    @Test func everyExampleIsACommandOrAnAction() {
        for page in AssistantPlace.allCases {
            let commands = page.actions.filter { UICommand.parse($0, on: page) != nil }
            #expect(commands.count >= 2, "\(page)")
            for a in page.actions where UICommand.parse(a, on: page) == nil {
                #expect(a.hasPrefix("Quit ") || a.hasSuffix("usage"), "\(page): \(a)")
            }
        }
    }
}
