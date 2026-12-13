import AppKit
import SwiftUI
import Testing
@testable import Hostwatch

/// Pointing at something shows it and changes nothing.
@MainActor @Suite struct SpotlightTests {
    @Test func readsWhatTheModelNames() {
        #expect(AssistantHighlight(["processes": [7, "8", -1, "x"], "sort": "cpu"]) == .processes([7, 8], by: "cpu"))
        #expect(AssistantHighlight(["processes": 7, "sort": "rm -rf"]) == .processes([7], by: ""))
        #expect(AssistantHighlight(["element": "Record_History"]) == .element(.recordHistory))
        #expect(AssistantHighlight(["element": "delete_everything"]) == nil)
        #expect(AssistantHighlight(["domains": ["Example.com", "not a domain"]]) == .domains(["example.com"]))
        #expect(AssistantHighlight(["stories": ["1", "1a2b3c4d"]]) == .stories(["1a2b3c4d"]))
        #expect(AssistantHighlight(["patterns": "simulator\u{202E}"]) == .patterns(search: "simulator"))
        #expect(AssistantHighlight([:]) == nil)
        #expect(AssistantCall(tool: "highlight", arguments: #"{"agents": [42]}"#).target == .highlight(.agents([42])))
    }

    @Test func onlyWhatWasAskedForIsLit() {
        let light = Spotlight()
        light.show(.processes([7, 8], by: ""))
        #expect(light.lights(process: 7) && !light.lights(process: 9) && !light.lights(agent: 7) && !light.lights(.pause))
        let id = UUID()
        light.show(.stories([String(id.uuidString.lowercased().prefix(8))]))
        #expect(light.lights(story: id) && !light.lights(story: UUID()) && !light.lights(process: 7))
        let turn = light.shown?.turn
        light.show(light.shown!.what)
        #expect(light.shown?.turn != turn)                  // asked twice, it scrolls there again
        light.clear()
        #expect(light.shown == nil)
    }

    /// A control named in the list but never marked in a view would open its page and light nothing.
    @Test func everyElementIsSomewhereOnScreen() throws {
        let src = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("src/hostwatch")
        let files = try #require(FileManager.default.enumerator(at: src, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
        let text = try files.map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        for e in AssistantElement.allCases {
            #expect(text.contains(".spotlight(.\(e)") || text.contains(": .\(e))\n") || text.contains("? .\(e) :"), "\(e)")
        }
    }

    /// A long list scrolls to the row once it is there.
    @Test func theListScrollsToWhatIsLit() async throws {
        struct Row: Identifiable { let id: String }
        let rows = (0..<200).map { Row(id: "r\($0)") }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 300), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        Spotlight.shared.show(.processes([1], by: ""))
        defer { Spotlight.shared.clear() }
        window.contentView = NSHostingView(rootView: Table(rows) { TableColumn("A") { Text($0.id) } }
            .scrollsToSpotlight("r150").frame(width: 300, height: 300))
        func offset(_ v: NSView) -> CGFloat? { (v as? NSScrollView).map { $0.contentView.bounds.minY } ?? v.subviews.lazy.compactMap(offset).first }
        // It stops as soon as the list has scrolled. The long limit is for the gate, where hundreds of tests at once
        // starved this one's layout past 3 s.
        let end = Date().addingTimeInterval(15)
        while (offset(window.contentView!) ?? 0) < 1_000, Date() < end {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect((offset(window.contentView!) ?? 0) > 1_000)
    }
}
