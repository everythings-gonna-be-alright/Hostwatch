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
            out.append(AgentNode(id: "prog|\(name)|\(n.id)", kind: .program, title: name,
                                 detail: "\(group.count) different commands", count: group.reduce(0) { $0 + $1.total },
                                 first: group.map(\.first).min() ?? 0, last: group.map(\.last).max() ?? 0,
                                 flagged: group.contains(where: \.flagged), children: newestFirst(group),
                                 event: group.max { $0.last < $1.last }?.event))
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

    /// Connections by where they went: the domain a name gave, else the address.
    private static func destinations(_ events: [ActivityEvent], id: String, flag: (ActivityEvent) -> String?) -> [AgentNode] {
        var out: [String: AgentNode] = [:]
        var ports: [String: Set<String>] = [:]
        for e in events {
            let place = e.host.isEmpty ? (e.remoteHost ?? e.target) : (DomainRegistry.registrable(e.host) ?? e.host)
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

    // MARK: Over time

    /// One minute of a session: its calls by kind.
    struct Minute: Identifiable, Equatable {
        var start: Date
        var exec = 0, file = 0, net = 0
        var id: Date { start }
        var total: Int { exec + file + net }
        func count(_ kind: EventKind) -> Int { kind == .exec ? exec : kind == .file ? file : net }
    }

    /// The `count` minutes up to `end`, oldest first: what the session's chart draws.
    static func minutes(_ events: [ActivityEvent], end: Date, count: Int = 30) -> [Minute] {
        let last = floor(end.timeIntervalSince1970 / 60) * 60
        var out = (0..<count).map { Minute(start: Date(timeIntervalSince1970: last - Double(count - 1 - $0) * 60)) }
        let first = last - Double(count - 1) * 60
        for e in events where e.ts >= first && e.ts < last + 60 {
            let i = Int((e.ts - first) / 60)
            guard out.indices.contains(i) else { continue }
            switch e.kind {
            case .exec: out[i].exec += 1
            case .file: out[i].file += 1
            case .net: out[i].net += 1
            }
        }
        return out
    }

    // MARK: Words

    static func isFlagged(_ e: ActivityEvent, project: String = "") -> Bool {
        flagReason(e, project: project) != nil
    }

    /// Why a call is worth a look, in words, or nil.
    static func flagReason(_ e: ActivityEvent, project: String = "") -> String? {
        if !e.knownBad.isEmpty { return "on a threat list: \(e.knownBad)" }
        if e.protection != .none { return "protection: " + (e.protectionReason.isEmpty ? "would be stopped" : e.protectionReason) }
        if e.signatureRisk == .high { return "high-risk pattern" + (e.signatureReason.isEmpty ? "" : ": \(e.signatureReason)") }
        if !e.beacon.isEmpty { return "connects \(e.beacon) (beacon)" }
        if writesOutside(e, project: project) { return "wrote outside its project folder" }
        return nil
    }

    /// Where agents write by design: temporary folders, caches, and their own settings and transcripts.
    static let ownPlaces = ["/tmp/", "/private/tmp/", "/var/folders/", "/private/var/folders/", "/dev/"]
    static let ownHomePlaces = ["/.claude", "/.codex", "/.cursor", "/.gemini", "/Library/Caches/", "/.cache/", "/.npm/",
                                "/Library/Application Support/Claude/", "/Library/Application Support/Cursor/"]

    /// A write outside the session's project folder (its working directory), except where agents write by design.
    /// Unknown when the agent started in your home folder or nowhere known.
    static func writesOutside(_ e: ActivityEvent, project: String) -> Bool {
        let home = AppPaths.userHome
        guard e.kind == .file, e.extra.contains("w"), !project.isEmpty, project != home, project != "/" else { return false }
        let path = e.target
        if path == project || path.hasPrefix(project.hasSuffix("/") ? project : project + "/") { return false }
        if ownPlaces.contains(where: { path.hasPrefix($0) }) { return false }
        if ownHomePlaces.contains(where: { path.hasPrefix(home + $0) }) { return false }
        return true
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
    static func shortPath(_ path: String) -> String {
        let home = AppPaths.userHome
        return path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}
