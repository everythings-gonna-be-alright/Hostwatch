import Foundation

/// A program your test run started (ADR 0042): Swift's test helper or xctest from Xcode or the Command Line Tools.
/// Tests start dozens of tools in a few seconds, and an unanswered question blocked them, which failed the run and
/// left Block decisions nobody made. Such a question still asks, but no answer lets the program go on, watched.
/// Only the time-out changes: a Block, a dangerous pattern or a drop-zone launch is stopped as before.
enum TestRun {
    private static let runner = try! NSRegularExpression(
        pattern: #"^(/Applications/Xcode[^/]*\.app/Contents/Developer|/Library/Developer/CommandLineTools)/.*/(swiftpm-testing-helper|xctest)$"#)

    static func isRunner(_ parent: String) -> Bool {
        runner.firstMatch(in: parent, range: NSRange(parent.startIndex..., in: parent)) != nil
    }

    /// Answered this long before the collector's deadline, so the allow arrives before it blocks.
    static let lead: TimeInterval = 1
}
