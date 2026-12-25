import AppKit
import SwiftUI
import Testing
@testable import Hostwatch

/// Settings ▸ Models with Apple On-Device chosen: Apple's own state, never a server's fields as if they were Apple's.
@MainActor @Suite struct AIModelSettingsTests {
    /// The fields to type in on a Settings page.
    private func fields(_ content: some View) -> Int {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 640, height: 900), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: Pane { content })
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        func count(_ v: NSView) -> Int { ((v as? NSTextField)?.isEditable == true ? 1 : 0) + v.subviews.reduce(0) { $0 + count($1) } }
        return count(host)
    }

    @Test func theAssistantsServerIsSetWithTheAssistant() {
        let settings = AssistantSettings(defaults: scratchDefaults("hw-assistant-server"))
        settings.engine = .server
        #expect(LocalModelChoice.current == .apple)
        #expect(fields(AIModelSettings(assistant: settings)) == 0, "a server's fields under Apple's model")
        #expect(fields(AssistantSettingsSection(settings: settings)) == 3, "address, model and key where the server is chosen")
        settings.commandsOnly = true
        #expect(fields(AssistantSettingsSection(settings: settings)) == 0)
    }

    @Test func appleSaysWhyItCantBeUsed() {
        let why = "this Mac does not support Apple Intelligence"
        #expect(AIModelSettings.appleNote(.general, .unavailable(why)).contains(why))
        #expect(AIModelSettings.appleNote(.general, .ready) == AppleModelChoice.general.help)
    }
}
