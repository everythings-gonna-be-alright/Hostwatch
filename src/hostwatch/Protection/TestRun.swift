import Foundation

/// A program your test run started (ADR 0042): Swift's test helper or xctest from Xcode or the Command Line Tools.
/// Tests start dozens of tools in a few seconds: each goes on at once, watched and listed in Found, with no question.
/// A Block, a dangerous pattern or a drop-zone launch is stopped as before.
enum TestRun {
    private static let runner = try! NSRegularExpression(
        pattern: #"^(/Applications/Xcode[^/]*\.app/Contents/Developer|/Library/Developer/CommandLineTools)/.*/(swiftpm-testing-helper|xctest)$"#)

    static func isRunner(_ parent: String) -> Bool {
        runner.firstMatch(in: parent, range: NSRange(parent.startIndex..., in: parent)) != nil
    }

    /// Why it is in Found.
    static let reason = "your test run started it"
}
