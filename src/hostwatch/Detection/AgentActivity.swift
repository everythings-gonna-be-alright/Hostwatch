import Foundation

// What one coding-agent session did, as a tree for Events ▸ Agents: the commands it ran (each with what it started,
// read, wrote and reached), or the same calls by kind. Repeated calls fold into one node with a count, so forty
// `git status` read as one line. Pure: built from events, testable without a store.

/// One line of the tree: a command, a program's commands, a folder, a file, a destination or a section.
struct AgentNode: Identifiable {
    enum Kind: String { case section, program, command, folder, file, destination }

    var id: String
    var kind: Kind
    /// "git status", "src/hostwatch/Views", "github.com".
    var title: String
    /// The full command line, path or ports.
    var detail = ""
    /// How many calls the node stands for (merged repeats, a folder's opens).
    var count = 1
    var writes = 0
    /// Seconds since 1970 of the first and latest call.
    var first: Double = 0
    var last: Double = 0
    /// Something in it is worth a look: a high-risk pattern, a threat-list hit, a beacon, a protection stop.
    var flagged = false
    /// Why, in words ("wrote outside its project folder"): this node's own calls. `allReasons` adds the branch's.
    var reasons: Set<String> = []
    var children: [AgentNode] = []
    /// The latest event it stands for: Ask AI and the launch chain take it.
    var event: ActivityEvent?
    /// For a section: what it lists.
    var eventKind: EventKind?
    /// A command's processes, its repeats merged in: how a prompt's tool calls find the commands they ran.
    var pids: Set<Int> = []

    /// Calls in it and below.
    var total: Int { children.isEmpty ? count : children.reduce(0) { $0 + $1.total } }
    var allReasons: Set<String> { children.reduce(reasons) { $0.union($1.allReasons) } }
}

enum AgentActivity {
    enum Mode: String, CaseIterable { case process, kind }

    /// A program's commands fold under it from this many different command lines.
    static let programFold = 4

    /// `project`: the session's working directory, so a write outside it counts as worth a look ("" for none).
    static func tree(_ events: [ActivityEvent], agentPid: Int, mode: Mode, project: String = "") -> [AgentNode] {
        let sorted = events.sorted { ($0.ts, $0.seq) < ($1.ts, $1.seq) }
        let flag = { (e: ActivityEvent) in flagReason(e, project: project) }
        return mode == .process ? byProcess(sorted, agentPid: agentPid, flag: flag) : byKind(sorted, agentPid: agentPid, flag: flag)
    }

    // MARK: By process

    private static func byProcess(_ events: [ActivityEvent], agentPid: Int, flag: (ActivityEvent) -> String?) -> [AgentNode] {
        var launch: [Int: ActivityEvent] = [:]
        var activity: [Int: [ActivityEvent]] = [:]
        var childrenOf: [Int: [Int]] = [:]
        for e in events {
            if e.kind == .exec, e.pid != agentPid {
                if launch[e.pid] == nil { childrenOf[e.ppid, default: []].append(e.pid) }
                launch[e.pid] = e            // a process that execs again keeps its newest program
            } else {
                activity[e.pid, default: []].append(e)
            }
        }
        // A process whose launch wasn't seen (it started before Hostwatch looked) still shows, under the agent.
        for pid in activity.keys where pid != agentPid && launch[pid] == nil {
            childrenOf[agentPid, default: []].append(pid)
        }
        // A parent outside the tree (reparented to launchd, or never seen) leaves its child at the top.
        let known = Set(launch.keys).union(activity.keys).union([agentPid])
        for (pid, e) in launch where !known.contains(e.ppid) && e.ppid != agentPid {
            childrenOf[agentPid, default: []].append(pid)
        }

        var visited: Set<Int> = []
        func process(_ pid: Int) -> AgentNode? {
            guard visited.insert(pid).inserted else { return nil }
            let kids = (childrenOf[pid] ?? []).compactMap(process)
            let own = activity[pid] ?? []
            let e = launch[pid] ?? own.last
            guard let e else { return nil }
            let reason = launch[pid].flatMap(flag)
            var node = AgentNode(id: "p\(pid)", kind: .command, title: launch[pid].map(commandTitle) ?? e.name,
                                 detail: launch[pid]?.args ?? e.proc, first: e.ts, last: e.ts,
                                 flagged: reason != nil, reasons: reason.map { [$0] } ?? [], event: launch[pid] ?? e)
            node.pids = [pid]
            node.children = newestFirst(merge(kids)) + fileFolders(own.filter { $0.kind == .file }, id: node.id, flag: flag)
                + destinations(own.filter { $0.kind == .net }, id: node.id, flag: flag)
            node.last = max(node.last, node.children.map(\.last).max() ?? 0)
            node.flagged = node.flagged || node.children.contains(where: \.flagged)
            return node
        }
        let own = activity[agentPid] ?? []
        let top = (childrenOf[agentPid] ?? []).compactMap(process)
        return newestFirst(foldPrograms(merge(top)) + fileFolders(own.filter { $0.kind == .file }, id: "agent", flag: flag)
            + destinations(own.filter { $0.kind == .net }, id: "agent", flag: flag))
    }

    /// Siblings with the same command and nothing below them fold into one node with a count.
    private static func merge(_ nodes: [AgentNode]) -> [AgentNode] {
        var out: [AgentNode] = []
        var at: [String: Int] = [:]
        for n in nodes {
            let key = n.kind.rawValue + "|" + n.title
            if n.kind == .command, n.children.isEmpty, let i = at[key] {
                out[i].count += n.count
                out[i].first = min(out[i].first, n.first)
                if n.last >= out[i].last { out[i].last = n.last; out[i].event = n.event }
                out[i].flagged = out[i].flagged || n.flagged
                out[i].reasons.formUnion(n.reasons)
                out[i].pids.formUnion(n.pids)
            } else {
                if n.kind == .command, n.children.isEmpty { at[key] = out.count }
                out.append(n)
            }
        }
        return out
    }

    /// Many different commands of one program ("git status", "git diff", "git log") fold under the program.
    private static func foldPrograms(_ nodes: [AgentNode]) -> [AgentNode] {
        let byProgram = Dictionary(grouping: nodes.filter { $0.kind == .command }) { program(of: $0) }
        let folded = Set(byProgram.filter { $0.value.count >= programFold }.keys)
        var out: [AgentNode] = []
        var placed: Set<String> = []
        for n in nodes {
            let name = program(of: n)
            guard n.kind == .command, folded.contains(name) else { out.append(n); continue }
            guard placed.insert(name).inserted, let group = byProgram[name] else { continue }
            var folded = AgentNode(id: "prog|\(name)|\(n.id)", kind: .program, title: name,
                                   detail: "\(group.count) different commands", count: group.reduce(0) { $0 + $1.total },
                                   first: group.map(\.first).min() ?? 0, last: group.map(\.last).max() ?? 0,
                                   flagged: group.contains(where: \.flagged), children: newestFirst(group),
                                   event: group.max { $0.last < $1.last }?.event)
            folded.pids = group.reduce(into: Set<Int>()) { $0.formUnion($1.pids) }
            out.append(folded)
        }
        return out
    }

    private static func program(of n: AgentNode) -> String {
        String(n.title.split(separator: " ", maxSplits: 1).first ?? Substring(n.title))
    }

    // MARK: By kind

    private static func byKind(_ events: [ActivityEvent], agentPid: Int, flag: (ActivityEvent) -> String?) -> [AgentNode] {
        let launches = events.filter { $0.kind == .exec && $0.pid != agentPid }
        let commands = merge(launches.map { e in
            let reason = flag(e)
            return AgentNode(id: "k\(e.id)", kind: .command, title: commandTitle(e), detail: e.args, first: e.ts, last: e.ts,
                             flagged: reason != nil, reasons: reason.map { [$0] } ?? [], event: e)
        })
        var sections: [AgentNode] = []
        func section(_ kind: EventKind, _ title: String, _ children: [AgentNode]) {
            guard !children.isEmpty else { return }
            sections.append(AgentNode(id: "s|\(kind.rawValue)", kind: .section, title: title,
                                      count: children.reduce(0) { $0 + $1.total },
                                      first: children.map(\.first).min() ?? 0, last: children.map(\.last).max() ?? 0,
                                      flagged: children.contains(where: \.flagged), children: children, eventKind: kind))
        }
        section(.exec, "Commands", newestFirst(foldPrograms(commands)))
        section(.file, "Files", fileFolders(events.filter { $0.kind == .file }, id: "k", flag: flag))
        section(.net, "Network", destinations(events.filter { $0.kind == .net }, id: "k", flag: flag))
        return sections
    }

    // MARK: Files and destinations

    /// Files by folder, each file once with how often it was opened and whether it was written.
    private static func fileFolders(_ events: [ActivityEvent], id: String, flag: (ActivityEvent) -> String?) -> [AgentNode] {
        guard !events.isEmpty else { return [] }
        var files: [String: AgentNode] = [:]
        for e in events {
            var f = files[e.target] ?? AgentNode(id: "\(id)|f|\(e.target)", kind: .file,
                                                  title: (e.target as NSString).lastPathComponent, detail: e.target,
                                                  count: 0, first: e.ts, last: e.ts)
            f.count += 1
            if e.extra.contains("w") { f.writes += 1 }
            f.last = max(f.last, e.ts)
            if let r = flag(e) { f.flagged = true; f.reasons.insert(r) }
            f.event = e
            files[e.target] = f
        }
        let byFolder = Dictionary(grouping: files.values) { ($0.detail as NSString).deletingLastPathComponent }
        return newestFirst(byFolder.map { folder, list in
            AgentNode(id: "\(id)|d|\(folder)", kind: .folder, title: shortPath(folder), detail: folder,
                      count: list.reduce(0) { $0 + $1.count }, writes: list.reduce(0) { $0 + $1.writes },
                      first: list.map(\.first).min() ?? 0, last: list.map(\.last).max() ?? 0,
                      flagged: list.contains(where: \.flagged), children: newestFirst(list),
                      event: list.max { $0.last < $1.last }?.event)
        })
    }

    static func place(_ e: ActivityEvent) -> String {
        e.host.isEmpty ? (e.remoteHost ?? e.target) : (DomainRegistry.registrable(e.host) ?? e.host)
    }

    /// Connections by where they went: the domain a name gave, else the address.
    private static func destinations(_ events: [ActivityEvent], id: String, flag: (ActivityEvent) -> String?) -> [AgentNode] {
        var out: [String: AgentNode] = [:]
        var ports: [String: Set<String>] = [:]
        for e in events {
            let place = place(e)
            var d = out[place] ?? AgentNode(id: "\(id)|n|\(place)", kind: .destination, title: place, count: 0,
                                            first: e.ts, last: e.ts)
            d.count += 1
            d.last = max(d.last, e.ts)
            if let r = flag(e) { d.flagged = true; d.reasons.insert(r) }
            d.event = e
            if let port = e.target.split(separator: ":").last { ports[place, default: []].insert(String(port)) }
            out[place] = d
        }
        return newestFirst(out.map { place, d in
            var d = d
            let list = (ports[place] ?? []).sorted { (Int($0) ?? 0) < (Int($1) ?? 0) }
            d.detail = list.isEmpty ? "" : "port\(list.count == 1 ? "" : "s") " + list.joined(separator: ", ")
            return d
        })
    }

    private static func newestFirst(_ nodes: [AgentNode]) -> [AgentNode] {
        nodes.sorted { $0.last != $1.last ? $0.last > $1.last : $0.id < $1.id }
    }

    // MARK: Words

    static func isFlagged(_ e: ActivityEvent, project: String = "") -> Bool {
        flagReason(e, project: project) != nil
    }

    /// Why a call is worth a look, in words, or nil.
    static func flagReason(_ e: ActivityEvent, project: String = "") -> String? {
        AgentFindings.of(e, project: project)?.reason
    }

    /// Where agents and the tools they run write by design: temporary folders, caches, logs, package stores, and the
    /// agents' own settings and transcripts. What starts programs (`~/.cargo/bin`, shell files) is not here.
    static let ownPlaces = ["/tmp/", "/private/tmp/", "/var/folders/", "/private/var/folders/", "/dev/"]
    static let ownHomePlaces = ["/.claude", "/.codex", "/.cursor", "/.gemini", "/Library/Caches/", "/.cache/", "/.npm/",
                                "/Library/Application Support/Claude/", "/Library/Application Support/Cursor/",
                                "/Library/Logs/", "/Library/HTTPStorages/", "/Library/Developer/", "/Library/org.swift.swiftpm/",
                                "/.local/share/claude/", "/.local/state/", "/.local/share/uv/", "/.swiftpm/", "/.cargo/registry/",
                                "/.cargo/git/", "/.cargo/.", "/.rustup/", "/go/pkg/", "/.gradle/", "/.m2/", "/.yarn/", "/.pnpm-store/",
                                "/Library/pnpm/", "/.bun/install/", "/.zsh_history", "/.zsh_sessions/", "/.zcompdump",
                                "/.bash_history", "/.bash_sessions/", "/.python_history", "/.node_repl_history", "/.lesshst"]

    /// Git's own bookkeeping (objects, refs, logs, the index): a worktree keeps it in the main repository, so every
    /// commit there wrote "outside". Its hooks and settings run programs: those count.
    static func isGitBookkeeping(_ path: String) -> Bool {
        guard let r = path.range(of: "/.git/") else { return false }
        let inside = path[r.upperBound...]
        return !inside.contains("hooks/") && (inside as Substring).split(separator: "/").last?.hasPrefix("config") != true
    }

    /// A write outside the session's project folder (its working directory), except where agents write by design.
    /// Unknown when the agent started in your home folder or nowhere known.
    static func writesOutside(_ e: ActivityEvent, project: String) -> Bool {
        let home = AppPaths.userHome
        guard e.kind == .file, e.extra.contains("w"), !project.isEmpty, project != home, project != "/" else { return false }
        let path = e.target
        if path == project || path.hasPrefix(project.hasSuffix("/") ? project : project + "/") { return false }
        return !isOwnPlace(path) && !isGitBookkeeping(path)
    }

    static func isOwnPlace(_ path: String) -> Bool {
        ownPlaces.contains { path.hasPrefix($0) } || ownHomePlaces.contains { path.hasPrefix(AppPaths.userHome + $0) }
    }

    /// The command as you'd type it. Claude Code runs each one as `zsh -c "source <snapshot> && eval '<command>' …"`:
    /// the command is the part inside `eval '…'`. Otherwise the program's name and its arguments.
    static func commandTitle(_ e: ActivityEvent) -> String {
        let args = e.args.trimmingCharacters(in: .whitespaces)
        if let inner = evaluated(args) { return inner }
        guard !args.isEmpty else { return e.name }
        let parts = args.split(separator: " ", maxSplits: 1).map(String.init)
        let head = (parts[0] as NSString).lastPathComponent
        return parts.count > 1 ? "\(head) \(parts[1])" : head
    }

    static func evaluated(_ args: String) -> String? {
        guard let start = args.range(of: "eval '") else { return nil }
        let rest = args[start.upperBound...]
        let ends = ["' \\< /dev/null", "' < /dev/null", "' && pwd -P"]
        let end = ends.compactMap { rest.range(of: $0)?.lowerBound }.min() ?? rest.range(of: "'", options: .backwards)?.lowerBound
        guard let end else { return nil }
        let inner = String(rest[..<end]).replacingOccurrences(of: "'\\''", with: "'").trimmingCharacters(in: .whitespaces)
        return inner.isEmpty ? nil : inner
    }

    /// "~/Documents/ProcessHUD/src" for a folder in your home.
    /// The nodes whose words match, with the branches that lead to them: the graph's search.
    static func filter(_ nodes: [AgentNode], _ query: String) -> [AgentNode] {
        let q = query.lowercased()
        return nodes.compactMap { n in
            if n.title.lowercased().contains(q) || n.detail.lowercased().contains(q) { return n }
            let kids = filter(n.children, query)
            guard !kids.isEmpty else { return nil }
            var copy = n
            copy.children = kids
            return copy
        }
    }

    static func shortPath(_ path: String) -> String {
        let home = AppPaths.userHome
        return path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}
