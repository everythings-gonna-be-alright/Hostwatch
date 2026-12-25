import Foundation
import Testing

/// The machine-checkable rules of docs/DESIGN.md, so they hold for every new view. Each failure says which rule and
/// where.
@Suite struct DesignRules {
    /// The app's views and settings: what people see.
    static func uiFiles() throws -> [(name: String, text: String)] {
        try CodebaseStructure.files().filter { ["Views", "App", "AI"].contains($0.area) }.map { ($0.name, $0.text) }
    }

    /// DESIGN.md §1: an action is a button. Blue link text means "go somewhere".
    @Test func actionsAreButtonsNotLinks() throws {
        for f in try Self.uiFiles() {
            #expect(!f.text.contains(".buttonStyle(.link)"), "\(f.name): use .buttonStyle(.glass).controlSize(.small) for an action (DESIGN.md §1)")
        }
    }

    /// DESIGN.md §6: no semicolons in anything a person reads (Text, Button, Label, Toggle, help, Footnote, and the
    /// pieces joined to them).
    @Test func noSemicolonsOnScreen() throws {
        let call = try Regex(#"(Text|Button|Label|Toggle|help|Footnote)\("[^"\n]*;[^"\n]*""#)
        let piece = try Regex(#"(?m)^\s*\+ "[^"\n]*;[^"\n]*""#)
        for f in try Self.uiFiles() where f.name != "AskAI.swift" {          // AskAI.swift holds prompts for the model
            #expect(f.text.firstMatch(of: call) == nil, "\(f.name): a semicolon in on-screen text (DESIGN.md §6)")
            #expect(f.text.firstMatch(of: piece) == nil, "\(f.name): a semicolon in on-screen text (DESIGN.md §6)")
        }
    }

    /// DESIGN.md §3: the agent views take their type from the text styles and `DS.Face`. They had thirteen sizes by hand.
    @Test func agentViewsTakeTheirTypeFromTheTokens() throws {
        for f in try Self.uiFiles() where f.name.hasPrefix("Agent") {
            #expect(!f.text.contains(".system(size:"), "\(f.name): use a text style or DS.Face (DESIGN.md §3)")
        }
    }

    /// DESIGN.md §1: a segmented switch that needs icons uses IconSegments: the system one drops them on macOS.
    @Test func segmentedPickersDontPromiseIcons() throws {
        for f in try Self.uiFiles() {
            let lines = f.text.split(separator: "\n", omittingEmptySubsequences: false)
            for (i, line) in lines.enumerated() where line.contains(".pickerStyle(.segmented)") {
                let before = lines[max(0, i - 12)..<i].joined(separator: "\n")
                #expect(!before.contains("labelStyle(.titleAndIcon)"), "\(f.name): segmented pickers show no icons, use IconSegments (DESIGN.md §1)")
            }
        }
    }

    /// DESIGN.md §12: a resizable window with a clear title bar comes from SecondaryWindow, which gives it the blur
    /// under its title. Made by hand, the page scrolled into the traffic lights.
    @Test func secondaryWindowsUseTheFactory() throws {
        for f in try Self.uiFiles() where f.name != "DesignSystem.swift" {
            for line in f.text.split(separator: "\n") where line.contains("styleMask:") {
                let byHand = line.contains(".resizable") && line.contains(".fullSizeContentView")
                #expect(!byHand, "\(f.name): make this window with SecondaryWindow.make (DESIGN.md §12)")
            }
        }
    }

    /// DESIGN.md §4: every state has its room. A mark on a corner pushed out with `.offset` is cut by a scroll view or a
    /// card's clip (the Agents rail's count was): `cornerMark` puts the overhang inside the frame.
    /// DESIGN.md §1: a window's title is its kind (Story, Watch Closely), never the thing's name: a story's or a
    /// prompt's long title filled the title bar, and the page under it says it anyway.
    @Test func windowTitlesNameTheKindOnly() throws {
        let named = try Regex(#"SecondaryWindow\.make\(title: "[^"\n]*\\\("#)
        for f in try Self.uiFiles() {
            #expect(f.text.firstMatch(of: named) == nil, "\(f.name): a window titled with a name, use its kind only (DESIGN.md §1)")
        }
    }

    /// No view gets the whole live history: a table's rows keep what their closures captured, and Running Now's each
    /// kept a copy of every event (4 GB in 0.30.0). Pass what the view shows, built from it (`LaunchIndex`).
    @Test func noViewHoldsTheWholeHistory() throws {
        for f in try Self.uiFiles() where f.name.hasSuffix("View.swift") {
            #expect(!f.text.contains(": model.history,") && !f.text.contains(": model.history)"),
                    "\(f.name): a view is handed model.history, pass what it shows instead (MemoryLeakTests, RunningNowMemory)")
        }
    }

    /// JSONSerialization hands its strings to the autorelease pool: a loop over lines with no pool of its own keeps
    /// every one until the whole read ends (about a gigabyte for the agent transcripts read at launch in 0.30.0).
    @Test func lineParsersDrainTheirStrings() throws {
        for f in try CodebaseStructure.files() where f.text.contains("JSONSerialization.jsonObject(with: line") {
            #expect(f.text.contains("autoreleasepool"),
                    "\(f.name): parses lines with JSONSerialization but never drains an autorelease pool (MemoryLeakTests, TranscriptMemory)")
        }
    }

    @Test func cornerMarksStayInTheirFrame() throws {
        let corner = try Regex(#"\.overlay\(alignment: \.(top|bottom)(Leading|Trailing)\)"#)
        let pushed = try Regex(#"\.offset\(x: -?[1-9]"#)
        for f in try Self.uiFiles() {
            let lines = f.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            for (i, line) in lines.enumerated() where line.contains(corner) {
                let block = lines[(i + 1)..<min(lines.count, i + 12)].prefix { !$0.contains(".overlay(") }
                #expect(!block.contains { $0.contains(pushed) },
                        "\(f.name):\(i + 1): a corner mark pushed out with .offset, use cornerMark (DESIGN.md §4)")
            }
        }
    }

    /// DESIGN.md §11: controls in a page header are one size, set by HeaderActions.
    @Test func headerControlsShareOneSize() throws {
        for f in try Self.uiFiles() {
            let lines = f.text.split(separator: "\n", omittingEmptySubsequences: false)
            for (i, line) in lines.enumerated() where line.contains("AreaHero(") {
                let block = lines[i..<min(lines.count, i + 12)]
                let controls = block.prefix { !$0.contains("} notice:") }.joined(separator: "\n")
                #expect(!controls.contains(".controlSize("), "\(f.name): HeaderActions sets the size of a header's controls (DESIGN.md §11)")
            }
        }
    }

    /// DESIGN.md §11: one design system in every window. Environment stops at a hosting boundary, so every SwiftUI
    /// root wears hostwatchStyle() (capsule buttons), or a new window drifts back to bordered rectangles.
    @Test func everyHostedRootWearsTheStyle() throws {
        let host = try Regex(#"NSHosting(View|Controller)\(rootView:|\.rootView = "#)
        for f in try Self.uiFiles() {
            let roots = f.text.matches(of: host).count
            let styled = f.text.components(separatedBy: "hostwatchStyle()").count - 1
                - (f.name == "DesignSystem.swift" ? 1 : 0)                         // its declaration
            #expect(styled >= roots, "\(f.name): \(roots) hosted roots, \(styled) with .hostwatchStyle() (DESIGN.md §11)")
        }
    }

    /// A form's rows centre their label on the control (DESIGN.md §4): only `Pane` makes a grouped form, and it sets the style.
    @Test func formRowsAreCentred() throws {
        for f in try Self.uiFiles() where f.text.contains(".formStyle(.grouped)") {
            #expect(f.name == "SettingsParts.swift", "\(f.name) makes a grouped form of its own: use Pane, whose rows are centred")
            #expect(f.text.contains(".labeledContentStyle(SettingsRow())"), "Pane must centre its rows with SettingsRow")
        }
    }

    /// SettingsRow would lay out each radio button as a row of its own: label left, button far right, all in one
    /// tall line. Radio buttons go through `radioChoices()`, which gives them the system's own layout back.
    @Test func radioButtonsKeepTheirLayout() throws {
        for f in try Self.uiFiles() where f.text.contains(".pickerStyle(.radioGroup)") {
            #expect(f.name == "SettingsParts.swift", "\(f.name) styles radio buttons itself: use .radioChoices()")
        }
    }

    /// A bare field in a Settings form loses its name to `SettingsRow`: Settings pages use `SettingsField`.
    @Test func settingsFieldsKeepTheirName() throws {
        for f in try Self.uiFiles() where f.name.contains("Settings") && f.name != "SettingsParts.swift" {
            for field in f.text.components(separatedBy: "\n").filter({ $0.contains(" TextField(\"") || $0.contains(" SecureField(\"") }) {
                // The window's search and the key's sheet are no form rows.
                #expect(field.contains("\"Search\"") || field.contains("\"Key\""), "\(f.name): use SettingsField for \(field.trimmingCharacters(in: .whitespaces))")
            }
        }
    }
}
