import Foundation

/// Everything the assistant can do, in plain words with an example each: the column beside the full-window chat.
/// A test keeps it whole: every lookup the assistant has (the MCP server's tools) and every action has a line here.
struct AssistantAbility: Identifiable, Equatable, Sendable {
    let tool: String          // the lookup or action behind it, or `UICommand.tool` for one Hostwatch does itself
    let symbol: String
    let title: String
    let text: String
    let example: String
    var id: String { tool + title }
    var needsAI: Bool { tool != UICommand.tool }
}

struct AssistantAbilityGroup: Identifiable, Sendable {
    let title: String
    let caption: String
    let items: [AssistantAbility]
    var id: String { title }
}

enum AssistantAbilities {
    static let groups: [AssistantAbilityGroup] = [
        .init(title: "UI Commands", caption: "Done at once by Hostwatch. No AI, nothing leaves this Mac.", items: [
            .init(tool: UICommand.tool, symbol: "macwindow", title: "Open a page", text: "Any tab, Protection page or setting.", example: "Open the firewall"),
            .init(tool: UICommand.tool, symbol: "line.3.horizontal.decrease", title: "Filter a list", text: "On the page you're on, or one you name.", example: "Filter by curl"),
            .init(tool: UICommand.tool, symbol: "scope", title: "Light something up", text: "A process, pattern, domain, story, button or setting.", example: "Select Slack"),
            .init(tool: UICommand.tool, symbol: "xmark.circle", title: "Clear the filter", text: "Shows the whole list again.", example: "Clear the filter"),
        ]),
        .init(title: "Look Things Up", caption: "In what Hostwatch recorded on this Mac. Read only.", items: [
            .init(tool: "hostwatch_overview", symbol: "gauge.with.dots.needle.33percent", title: "Overview", text: "Patterns, open stories, new domains and how far history goes.", example: "What needs a look today?"),
            .init(tool: "search_events", symbol: "list.bullet.rectangle", title: "Events", text: "Programs started, files opened and connections made, each with its CPU then, and a chart. Press one to see it in Time Travel.", example: "What did node run this morning, and how much CPU did it use?"),
            .init(tool: "search_patterns", symbol: "square.stack.3d.up", title: "Patterns", text: "What programs usually do, and whether it's Safe, New or Suspicious.", example: "Which patterns are still new?"),
            .init(tool: "list_stories", symbol: "book.pages", title: "Stories", text: "Chains of suspicious steps, like a download that ran and then phoned home.", example: "Any stories this week?"),
            .init(tool: "get_story", symbol: "text.book.closed", title: "One story in full", text: "Every step with its time and why it counts.", example: "Walk me through the latest story"),
            .init(tool: "list_domains", symbol: "globe", title: "Domains", text: "Where programs connected, and which domains are new.", example: "Which new domains were contacted, and by what?"),
            .init(tool: "network_devices", symbol: "wifi", title: "Devices and knocks", text: "Devices on your networks, and who tried to connect to this Mac.", example: "Who tried to connect to this Mac?"),
            .init(tool: "blocked_connections", symbol: "nosign", title: "What was blocked", text: "Connections the firewall stopped, who decided and why.", example: "Why is gmail.com blocked?"),
            .init(tool: "threat_hits", symbol: "exclamationmark.shield", title: "Threat lists", text: "Connections and files that matched a list of known bad ones.", example: "Any threat-list matches this week?"),
            .init(tool: "top_processes", symbol: "chart.bar", title: "Top processes", text: "Most CPU, memory or disk, now or at any recorded moment.", example: "Show me the top 5 processes by CPU"),
            .init(tool: "process_usage", symbol: "chart.xyaxis.line", title: "Use as a chart", text: "An app's CPU, memory or disk over time, or two apps compared.", example: "Compare Chrome and Slack by memory today"),
            .init(tool: "find_processes", symbol: "clock.arrow.circlepath", title: "What ran", text: "Processes in a time range, with their use and command lines.", example: "What ran at 3 am?"),
            .init(tool: "process_tree", symbol: "point.3.connected.trianglepath.dotted", title: "Who started what", text: "A process's parents and children, its files and connections.", example: "What started the last python process?"),
            .init(tool: "trace_process", symbol: "point.3.connected.trianglepath.dotted", title: "What a process does", text: "A map of what started it, what it ran, opened and connected to, and why it uses CPU and memory.", example: "Why does node use so much CPU?"),
            .init(tool: "agent_sessions", symbol: "terminal", title: "Coding agents", text: "Claude Code, Cursor, Codex and Gemini sessions.", example: "What did my agents do today?"),
            .init(tool: "signing_info", symbol: "signature", title: "Who made a program", text: "Its signature and developer, and whether it was replaced.", example: "Who signed node?"),
            .init(tool: "protection_findings", symbol: "lock.shield", title: "What protection stopped", text: "Launches and file reads stopped, or waiting for you.", example: "What did protection stop today?"),
            .init(tool: "decision_log", symbol: "list.clipboard", title: "Decisions", text: "Who allowed or blocked what, and when.", example: "What did I decide yesterday?"),
            .init(tool: "list_rules", symbol: "checklist.checked", title: "Your rules", text: "What each rule matches and decides.", example: "Which rules do I have?"),
        ]),
        .init(title: "Have Things Done", caption: "Nothing changes until you confirm it.", items: [
            .init(tool: AssistantTools.open, symbol: "clock.arrow.circlepath", title: "Go back in time", text: "Opens Time Travel at the moment you name.", example: "Take me back to 10 am in Time Travel"),
            .init(tool: AssistantTools.highlight, symbol: "sparkle.magnifyingglass", title: "Show it on screen", text: "Opens the right page and lights up what it found.", example: "Highlight what uses the most CPU"),
            .init(tool: AssistantTools.watch, symbol: "binoculars", title: "Watch a process closely", text: "Records what it does from now on, here in the chat, then draws a map.", example: "Trace node for 30 seconds"),
            .init(tool: AssistantTools.quit, symbol: "xmark.app", title: "Quit a program", text: "Shows a card. You quit it with Touch ID.", example: "Close Chrome"),
            .init(tool: AssistantTools.forget, symbol: "eraser", title: "Clear Found", text: "Shows a card. You forget the entries with Touch ID.", example: "Clear everything in Found"),
            .init(tool: AssistantTools.propose, symbol: "checklist", title: "Patterns of your work", text: "Finds them for Pattern Composer, where you approve.", example: "I do iOS development, find its patterns"),
        ]),
    ]
}
