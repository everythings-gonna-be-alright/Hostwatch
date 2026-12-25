import AppKit
import SwiftUI
import Testing
@testable import Hostwatch

/// A text field in a Settings form is a labelled row as well. Under `SettingsRow` it was 96 pt tall and had no name
/// (Settings ▸ Models with a custom server).
@MainActor @Suite struct SettingsRowTests {
    private final class Box { var height: CGFloat = 0 }

    /// The row's height and its field's frame, on a real Settings page 640 pt wide.
    private func measure(_ row: some View) -> (height: CGFloat, field: CGRect) {
        let box = Box()
        let page = Pane { Section { row.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { box.height = $0 } } }
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 640, height: 400), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: page)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        host.layoutSubtreeIfNeeded()
        func find(_ v: NSView) -> NSTextField? {
            if let f = v as? NSTextField, f.isEditable { return f }
            for s in v.subviews { if let f = find(s) { return f } }
            return nil
        }
        let field = find(host)
        return (box.height, field.map { $0.convert($0.bounds, to: host) } ?? .zero)
    }

    /// The name keeps its place on the left, the row its normal height, with a button beside the field too.
    @Test func aFieldKeepsItsNameAndANormalHeight() {
        let text = Binding.constant("http://127.0.0.1:11434/v1")
        let rows: [(String, AnyView)] = [
            ("address", AnyView(SettingsField(title: "Server", text: text, data: true))),
            ("empty", AnyView(SettingsField(title: "Server", text: .constant(""), prompt: "http://127.0.0.1:11434/v1", data: true))),
            ("key", AnyView(SettingsField(title: "API key", text: text, secret: true))),
            ("with a button", AnyView(HStack { SettingsField(title: "Model", text: text); Button("Load Models") {} })),
        ]
        let bare = measure(TextField("", text: text).labelsHidden().labeledContentStyle(.automatic)).field.minX
        for (name, row) in rows {
            let (height, field) = measure(row)
            #expect(height > 0 && height < 30, "\(name): \(height) pt tall")
            #expect(field.minX > bare + 30, "\(name): no room for its name, the field starts at \(field.minX)")
        }
    }
}
