import AppKit
import Foundation

@main
enum Entry {
    static func main() {
        let args = CommandLine.arguments
        #if DEMO
        Demo.configure(args)                                 // --demo <folder>: made-up data (demo build only)
        #endif
        // Claude Code's PreToolUse hook: first, and before anything else loads (it runs for every tool call).
        if args.count > 1, args[1] == ClaudeHook.flag { ClaudeHook.run() }
        Migration.run()                                      // settings from the old bundle identifier, before any read
        if args.contains(FirewallProbe.flag) { FirewallProbe.run() }
        if let i = args.firstIndex(of: FirewallRelayTest.flag) { FirewallRelayTest.run(Array(args[(i + 1)...])) }
        if let i = args.firstIndex(of: AgentWatch.testFlag) { AgentWatch.runTest(Array(args[(i + 1)...])) }
        if args.contains("--mcp") { MCPServer().run() }      // read-only MCP server for Claude Code
        // The developer's signing key for urgent notices, and signing one (ADR 0027).
        if args.contains(NoticeSigning.keyFlag) { NoticeSigning.runKey() }
        if let i = args.firstIndex(of: NoticeSigning.signFlag) {
            guard i + 1 < args.count else { print("usage: Hostwatch \(NoticeSigning.signFlag) draft.txt"); exit(64) }
            NoticeSigning.runSign(args[i + 1])
        }
        if let i = args.firstIndex(of: NoticeSigning.previewFlag), i + 1 < args.count { NoticeSigning.runPreview(args[i + 1]) }
        // Modes that print or send what the key opens: you allow each run (CommandLineAccess).
        let ask = CommandLineAccess.requireYou
        if args.contains("--suggest-rules") {
            ask("--suggest-rules", "send your decisions to Claude"); runRuleSuggestionDryRun()
        }
        if args.contains("--triage-benchmark") {                                         // local models against your decisions
            ask("--triage-benchmark", "read your decisions"); runTriageBenchmark()
        }
        if let i = args.firstIndex(of: "--signature-report"), i + 1 < args.count {
            ask("--signature-report", "read your activity history"); runSignatureReport(args[i + 1])
        }
        if let i = args.firstIndex(of: "--export-history") {
            ask("--export-history", "print your whole activity history"); runExportHistory(i + 1 < args.count ? args[i + 1] : nil)
        }
        if let i = args.firstIndex(of: "--regroup-report") {
            ask("--regroup-report", "read your patterns and history"); runRegroupReport(i + 1 < args.count ? args[i + 1] : nil)
        }
        if let i = args.firstIndex(of: "--pattern-census") {   // who decided the patterns, what is left
            ask("--pattern-census", "read your patterns"); runPatternCensus(i + 1 < args.count && !args[i + 1].hasPrefix("-") ? args[i + 1] : nil)
        }
        if let i = args.firstIndex(of: "--origin-report") {
            ask("--origin-report", "read your patterns and history"); runOriginReport(i + 1 < args.count ? args[i + 1] : nil)
        }
        if let i = args.firstIndex(of: "--signing-check"), i + 1 < args.count {
            runSigningCheck(Array(args[(i + 1)...]))
        }
        if let i = args.firstIndex(of: "--story-replay"), i + 1 < args.count {
            ask("--story-replay", "read your activity history"); MainActor.assumeIsolated { runStoryReplay(args[i + 1]) }
        }
        if let i = args.firstIndex(of: "--story-report") {   // the stories as text, to study noise
            ask("--story-report", "print your stories"); runStoryReport(i + 1 < args.count ? Int(args[i + 1]) ?? 60 : 60)
        }
        // Reads your projects' packages, not what the key opens: no question.
        if let i = args.firstIndex(of: "--package-scan") {   // malicious packages in your projects, with scratch lists
            MainActor.assumeIsolated { runPackageScan(i + 1 < args.count ? args[i + 1] : nil) }
        }
        if args.contains("--metrics-probe") { ask("--metrics-probe", "read your resource history"); runMetricsProbe() }
        // Only whether the key opens, none of the data: no question, it is how you find out why the data won't open.
        if args.contains("--vault-probe") { print(Vault.probe()); exit(0) }
        if args.contains("--guard-report") {                // what the Claude Code guard stopped, by reason
            ask("--guard-report", "print what the Claude Code guard stopped")
            MainActor.assumeIsolated { print(ClaudeGuard().report()) }
            exit(0)
        }
        if let i = args.firstIndex(of: "--compress-history"), i + 1 < args.count {
            runCompressHistory(args[i + 1])
        }
        if let i = args.firstIndex(of: "--time-travel-probe") {
            ask("--time-travel-probe", "read your activity history"); runTimeTravelProbe(i + 1 < args.count ? args[i + 1] : nil)
        }
        // The collector itself (root, started by the launcher below): the flag comes first.
        if args.count > 1, args[1] == collectorFlag { runCollectorAgent(Array(args.dropFirst(2))) }
        if let i = args.firstIndex(of: collectorLauncherFlag) {
            runCollectorLauncher(Array(args[(i + 1)...]))
        }
        // A flag nothing above took: a mistyped one opened a second Hostwatch over the same data.
        if let (text, code) = CommandLineHelp.answer(args) { print(text); exit(code) }
        // Plain AppKit lifecycle: a SwiftUI App needs a scene, and its only one (an empty Settings
        // window) was shown on every launch/reopen.
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            app.delegate = appDelegate
            app.mainMenu = appDelegate.makeMainMenu()
            app.run()
        }
    }

    @MainActor private static let appDelegate = AppDelegate()
}
