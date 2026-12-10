import Foundation

// A command an AI agent ran. Claude Code starts a shell for each one, always with the same long wrapper around it.
// source: docs/adr/0031-command-lines-read-as-a-shell.md

enum AgentCommand {
    /// The patterns an agent's ordinary commands share: what each starts has a pattern of its own.
    static let group = "‹a command Claude Code ran›"
    /// Cut by the collector, so its end is unknown: never the same decision as the ones read whole.
    static let long = "‹a long command Claude Code ran›"

    /// The shared pattern of an agent's shell launch. Nil when it isn't one, or when the command hides or pipes what it
    /// runs: that one keeps its own text, so a Safe on the group never covers `curl … | sh`.
    static func pattern(target: String, args: String) -> String? {
        guard CommandShape.shells.contains((target as NSString).lastPathComponent.lowercased()),
              ShellEvidence.script(in: args) != nil, !ShellEvidence.isEncoded(name: "sh", args: args) else { return nil }
        return "\(target) -c \(args.hasSuffix("…") ? long : group)"
    }

    /// The wrapper without its housekeeping, which alone can be longer than the collector keeps of a command line.
    /// Only these exact words go. Anything else in their place stays, so nothing hides by looking like them.
    static func trimmed(_ argument: String) -> String {
        guard argument.hasPrefix("source "), argument.contains("shell-snapshots/"),
              let m = wrapper.firstMatch(in: argument, range: NSRange(argument.startIndex..., in: argument)),
              let keep = Range(m.range(at: 1), in: argument), let all = Range(m.range, in: argument) else { return argument }
        return String(argument[keep]) + argument[all.upperBound...]
    }

    private static let wrapper = try! NSRegularExpression(pattern:
        #"^(source (?:'[^'\n]*'|[^\s']+) 2>/dev/null \|\| true && )"#
        + #"(?:\\?(?:builtin )?setopt (?:[A-Z_]+ )+2>/dev/null \|\| true && "#
        + #"|\{ \\?builtin unalias -- '[\w.-]+'; \\?builtin unset -f -- '[\w.-]+'; \} >/dev/null 2>&1 \|\| true && )+"#
        + #"(?=\\?(?:builtin )?eval ')"#)

    /// A pattern saved from the wrapper's own words: "/bin/zsh -c ‹source ~/.claude/shell-snapshots/…›", the same for
    /// every command of a session. Its shell, or nil.
    static func wrappedShell(_ pattern: String) -> String? {
        guard let r = pattern.range(of: " -c ‹source ") else { return nil }
        return CommandShape.shells.contains((String(pattern[..<r.lowerBound]) as NSString).lastPathComponent) ? String(pattern[..<r.lowerBound]) : nil
    }
}

extension SignatureBuilder {
    /// A coding agent, by its install path or by its maker's signature wherever it is: the Claude app keeps its own copy
    /// of Claude Code, and any program can be called `claude.app`.
    static func isAgent(_ path: String, signing: SigningCache = .shared) -> Bool {
        agentHosts.contains(where: path.contains) || VerifiedAgent.proven(path, signing: signing)
    }

    /// Why a launch by an app is worth a look: "an app started a shell", "an app started curl".
    static func appStarted(_ target: String) -> String {
        let name = (target as NSString).lastPathComponent
        return "an app started " + (CommandShape.shells.contains(name) || ["fish", "tcsh", "csh"].contains(name) ? "a shell" : name)
    }
}

// MARK: - Warnings the old rule left

extension SignatureStore {
    /// The reason as earlier versions wrote it.
    nonisolated static let oldAppReason = "app spawned a shell/interpreter/LOLBin"

    nonisolated static func isOldWarning(_ e: SignatureEntry) -> Bool {
        e.kind == .exec && e.note?.contains(oldAppReason) == true
    }

    /// The programs among saved launches that are really agents. Reads signatures from disk: off the main thread.
    nonisolated static func agentProcesses(_ entries: [SignatureEntry],
                                           isAgent: (String) -> Bool = { SignatureBuilder.isAgent($0) }) -> Set<String> {
        var known: [String: Bool] = [:]
        return Set(entries.filter { $0.kind == .exec && (isOldWarning($0) || AgentCommand.wrappedShell($0.pattern) != nil) }
            .filter { e in
                if let hit = known[e.exampleParent] { return hit }
                let hit = isAgent(e.exampleParent)
                known[e.exampleParent] = hit
                return hit
            }.map(\.process))
    }

    /// What an agent's saved launch becomes: its commands in the group, the rest as they are, without the warning. Nil
    /// for one that stays: decided by anyone, reopened, combined, or not an agent's.
    nonisolated static func cleared(_ e: SignatureEntry, agents: Set<String>) -> SignatureEntry? {
        guard agents.contains(e.process), e.status == .unclassified, e.source == nil, e.reopened == nil else { return nil }
        let shell = AgentCommand.wrappedShell(e.pattern)
        guard isOldWarning(e) || shell != nil else { return nil }
        var c = e
        if let shell {
            c.pattern = "\(shell) -c \(AgentCommand.group)"
            c.id = "\(e.kind.rawValue)|\(e.process)|\(c.pattern)"
        }
        if isOldWarning(e) { c.risk = .normal; c.note = nil }
        return c
    }

    /// Every such entry cleared, those that become one added up, and where each key went.
    nonisolated static func clearing(_ entries: [String: SignatureEntry], combined: Set<String>, agents: Set<String>)
        -> (entries: [String: SignatureEntry], moved: [String: String]) {
        var out = entries, moved: [String: String] = [:]
        for e in entries.values where !combined.contains(e.id) {
            guard var now = cleared(e, agents: agents) else { continue }
            if now.id != e.id {
                out[e.id] = nil
                // The group may be decided already: it keeps its decision and only counts more.
                if var there = out[now.id] {
                    there.count += e.count
                    there.firstSeen = min(there.firstSeen, e.firstSeen)
                    there.lastSeen = max(there.lastSeen, e.lastSeen)
                    now = there
                }
            }
            out[now.id] = now
            moved[e.id] = now.id
        }
        return (out, moved)
    }
}
