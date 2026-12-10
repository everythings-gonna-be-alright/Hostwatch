import Foundation

// Events ▸ Agents as a graph, in the Network map's shape: the agent, then its commands, then what they touched
// (folders and destinations), joined by lines weighted by calls. Each column keeps its newest 12, the rest are counted
// and listed in full on request. Pure: built from the by-command tree.

struct AgentGraph {
    struct Node: Identifiable {
        var id: String
        var kind: AgentNode.Kind
        var title: String
        var subtitle = ""
        var count = 0
        var writes = 0
        var last: Double = 0
        var flagged = false
        /// A command's own child commands, shown small inside its box ("git status", "swift-frontend").
        var nested: [String] = []
        /// What it stands for: the command's subtree, or every piece of a folder or destination from each command.
        var parts: [AgentNode] = []
        /// The commands that touched a folder or destination (their graph ids).
        var touchedBy: Set<String> = []
        /// A command's processes (see `AgentNode.pids`).
        var pids: Set<Int> = []
        /// Why it is worth a look, in words, from every call it stands for.
        var reasons: Set<String> { parts.reduce(into: Set<String>()) { $0.formUnion($1.allReasons) } }
    }

    struct Edge: Hashable {
        var from: String
        var to: String
        var weight: Int
        var flagged: Bool
    }

    /// One of your prompts (Claude Code), before the commands its tool calls ran, with the reasoning that opened it.
    struct Prompt: Identifiable {
        var id: String
        /// The trace's turn, to open it there.
        var turn: String
        var text: String
        var thinking: String
        var ts: Double
        /// The commands on screen it ran (graph ids), with how many times.
        var commands: [String: Int]
        var flagged: Bool
    }

    static let agentID = "agent"
    /// The box for what no prompt asked for: the agent's hooks, its status line, its own checks of the project.
    static let ownID = "own"
    static let promptLimit = 8
    static let limit = 12

    var commands: [Node] = []
    var folders: [Node] = []
    var destinations: [Node] = []
    /// Everything, before the newest 12 were kept: the full lists.
    var allCommands: [Node] = []
    var allFolders: [Node] = []
    var allDestinations: [Node] = []
    var edges: [Edge] = []
    /// Your prompts, newest first: those that ran a command on screen, and the latest.
    var prompts: [Prompt] = []
    /// Once prompts lead: what no prompt asked for, its boxes on screen, else nil.
    var own: Own?
    struct Own {
        var boxes: Int
        var calls: Int
        var flagged: Bool
    }

    var moreCommands: Int { allCommands.count - commands.count }
    var moreFolders: Int { allFolders.count - folders.count }
    var moreDestinations: Int { allDestinations.count - destinations.count }
    var isEmpty: Bool { allCommands.isEmpty && allFolders.isEmpty && allDestinations.isEmpty }

    func prompt(_ id: String) -> Prompt? { prompts.first { $0.id == id } }

    /// A prompt or a thought on one line: its line breaks as spaces.
    static func flat(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    func node(_ id: String) -> Node? {
        (allCommands + allFolders + allDestinations).first { $0.id == id }
    }

    /// The selection and everything joined to it: the rest of the graph dims.
    func related(to id: String) -> Set<String> {
        Set(edges.filter { $0.from == id || $0.to == id }.flatMap { [$0.from, $0.to] } + [id])
    }

    // MARK: What you picked, from one view to the next

    /// The box on screen that stands for an event: its folder or destination, else the command that did it.
    func box(of e: ActivityEvent) -> String? {
        let place: Node? = switch e.kind {
        case .exec: nil
        case .file: folders.first { $0.id == "f|" + (e.target as NSString).deletingLastPathComponent }
        case .net: destinations.first { n in n.parts.contains { p in p.title == AgentActivity.place(e) } }
        }
        // A command's box holds what it started too.
        func ran(_ n: AgentNode) -> Bool { n.pids.contains(e.pid) || n.children.contains(where: ran) }
        return place?.id ?? commands.first { $0.parts.contains(where: ran) }?.id
    }

    /// The latest event a box stands for, nil for the agent and a prompt.
    func event(of id: String) -> ActivityEvent? {
        node(id)?.parts.compactMap(\.event).max { ($0.ts, $0.seq) < ($1.ts, $1.seq) }
    }

    // MARK: Building

    static func build(_ tree: [AgentNode], limit: Int = AgentGraph.limit) -> AgentGraph {
        var g = AgentGraph()
        var targets: [String: Node] = [:]
        var links: [Edge] = []

        func touch(_ piece: AgentNode, from source: String) {
            let id = (piece.kind == .folder ? "f|" : "n|") + (piece.kind == .folder ? piece.detail : piece.title)
            var t = targets[id] ?? Node(id: id, kind: piece.kind, title: piece.title,
                                        subtitle: piece.kind == .destination ? piece.detail : "")
            t.count += piece.total
            t.writes += piece.writes
            t.last = max(t.last, piece.last)
            t.flagged = t.flagged || piece.flagged
            t.parts.append(piece)
            t.touchedBy.insert(source)
            targets[id] = t
            links.append(Edge(from: source, to: id, weight: piece.total, flagged: piece.flagged))
        }

        /// Every folder and destination under a command, however deep.
        func walk(_ n: AgentNode, source: String) {
            for c in n.children {
                switch c.kind {
                case .folder, .destination: touch(c, from: source)
                case .command, .program: walk(c, source: source)
                default: break
                }
            }
        }

        for n in tree {
            switch n.kind {
            case .command, .program:
                let id = "c|" + n.id
                var seen: Set<String> = [n.title]
                let nested = n.children.filter { $0.kind == .command || $0.kind == .program }.map(\.title)
                    .filter { seen.insert($0).inserted }
                g.allCommands.append(Node(id: id, kind: n.kind, title: n.title,
                                          subtitle: n.kind == .program ? n.detail : "", count: n.total, last: n.last,
                                          flagged: n.flagged, nested: nested,
                                          parts: [n], pids: n.pids))
                links.append(Edge(from: agentID, to: id, weight: n.total, flagged: n.flagged))
                walk(n, source: id)
            case .folder, .destination:
                touch(n, from: agentID)
            default:
                break
            }
        }

        func newest(_ list: [Node]) -> [Node] { list.sorted { $0.last != $1.last ? $0.last > $1.last : $0.id < $1.id } }
        g.allCommands = newest(g.allCommands)
        g.allFolders = newest(targets.values.filter { $0.kind == .folder })
        g.allDestinations = newest(targets.values.filter { $0.kind == .destination })
        g.commands = Array(g.allCommands.prefix(limit))
        g.folders = Array(g.allFolders.prefix(limit))
        g.destinations = Array(g.allDestinations.prefix(limit))

        // Lines only between boxes on screen, one per pair, their calls added up.
        let shown = Set([agentID] + (g.commands + g.folders + g.destinations).map(\.id))
        var merged: [String: Edge] = [:]
        for e in links where shown.contains(e.from) && shown.contains(e.to) {
            let key = e.from + "→" + e.to
            var m = merged[key] ?? Edge(from: e.from, to: e.to, weight: 0, flagged: false)
            m.weight += e.weight
            m.flagged = m.flagged || e.flagged
            merged[key] = m
        }
        g.edges = merged.values.sorted { ($0.from, $0.to) < ($1.from, $1.to) }
        return g
    }

    /// Puts your prompts before the commands they led to, one level each: the agent → its prompts → the commands
    /// their tool calls ran. What no prompt asked for hangs from one more box beside them (`ownID`), so no line
    /// skips a level. A command run for two prompts is joined to both.
    mutating func lead(from turns: [TraceTurn], limit: Int = AgentGraph.promptLimit) {
        var byPid: [Int: String] = [:]
        for c in commands { for pid in c.pids { byPid[pid] = c.id } }
        var out: [Prompt] = []
        for turn in turns.reversed() {
            guard let prompt = turn.prompt else { continue }
            var runs: [String: Int] = [:]
            for step in turn.steps where step.entry.kind == .tool {
                for e in step.seen where e.kind == .exec {
                    if let id = byPid[e.pid] { runs[id, default: 0] += 1 }
                }
            }
            guard !runs.isEmpty || out.isEmpty else { continue }
            let thought = turn.steps.first { $0.entry.kind == .thinking && !$0.entry.sidechain && !$0.entry.text.isEmpty }
            out.append(Prompt(id: "q|" + turn.id, turn: turn.id, text: prompt.text, thinking: thought?.entry.text ?? "",
                              ts: prompt.ts, commands: runs, flagged: turn.flagged))
            if out.count == limit { break }
        }
        let flagged = Dictionary(uniqueKeysWithValues: commands.map { ($0.id, $0.flagged) })
        var claimed: Set<String> = []
        for p in out {
            for (c, n) in p.commands {
                edges.append(Edge(from: p.id, to: c, weight: n, flagged: flagged[c] ?? false))
                claimed.insert(c)
            }
        }
        prompts = out
        let branches = out.map { Edge(from: Self.agentID, to: $0.id, weight: $0.commands.values.reduce(0, +), flagged: $0.flagged) }
        // No prompt claimed a command on screen: the agent's lines stay as they were, the prompt still its.
        guard !claimed.isEmpty else {
            edges = (edges + branches).sorted { ($0.from, $0.to) < ($1.from, $1.to) }
            return
        }
        let rest = edges.filter { $0.from == Self.agentID && !claimed.contains($0.to) }
        edges.removeAll { $0.from == Self.agentID }
        edges += branches
        if !rest.isEmpty {
            let calls = rest.reduce(0) { $0 + $1.weight }, flagged = rest.contains(where: \.flagged)
            own = Own(boxes: rest.count, calls: calls, flagged: flagged)
            edges.append(Edge(from: Self.agentID, to: Self.ownID, weight: calls, flagged: flagged))
            edges += rest.map { Edge(from: Self.ownID, to: $0.to, weight: $0.weight, flagged: $0.flagged) }
        }
        edges.sort { ($0.from, $0.to) < ($1.from, $1.to) }
    }
}
