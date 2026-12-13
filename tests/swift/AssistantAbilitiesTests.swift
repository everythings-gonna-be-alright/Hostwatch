import Testing
@testable import Hostwatch

/// The column beside the full-window chat says all the assistant can do, and only what it can.
@Suite struct AssistantAbilitiesList {
    private var all: [AssistantAbility] { AssistantAbilities.groups.flatMap(\.items) }

    @Test func everyLookupAndActionHasALine() {
        let listed = Set(all.map(\.tool))
        let wanted = Set(AssistantTools.lookups + [AssistantTools.open, AssistantTools.highlight, AssistantTools.quit, AssistantTools.forget, AssistantTools.propose, AssistantTools.watch])
        #expect(wanted.subtracting(listed).isEmpty, "Not in the list: \(wanted.subtracting(listed).sorted())")
        #expect(listed.subtracting(wanted + [UICommand.tool]).isEmpty)     // nothing it can't do
        #expect(Set(all.map(\.id)).count == all.count)
    }

    /// A UI command's example is one, so pressing it needs no AI. A lookup's example is a question for the model.
    @Test func examplesDoWhatTheySay() {
        for item in all {
            let parsed = UICommand.parse(item.example, on: .events) != nil
            #expect(parsed == !item.needsAI, "\(item.example)")
        }
    }
}
