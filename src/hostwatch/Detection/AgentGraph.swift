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
        /// Why it is worth a look, in words, from every call it stands for.
        var reasons: Set<String> { parts.reduce(into: Set<String>()) { $0.formUnion($1.allReasons) } }
    }

    struct Edge: Hashable {
        var from: String
        var to: String
        var weight: Int
        var flagged: Bool
    }

    static let agentID = "agent"
    static let limit = 12

    var commands: [Node] = []
    var folders: [Node] = []
    var destinations: [Node] = []
    /// Everything, before the newest 12 were kept: the full lists.
    var allCommands: [Node] = []
    var allFolders: [Node] = []
    var allDestinations: [Node] = []
    var edges: [Edge] = []

    var moreCommands: Int { allCommands.count - commands.count }
    var moreFolders: Int { allFolders.count - folders.count }
    var moreDestinations: Int { allDestinations.count - destinations.count }
    var isEmpty: Bool { allCommands.isEmpty && allFolders.isEmpty && allDestinations.isEmpty }

    func node(_ id: String) -> Node? {
        (allCommands + allFolders + allDestinations).first { $0.id == id }
    }

    /// The selection and everything joined to it: the rest of the graph dims.
    func related(to id: String) -> Set<String> {
        Set(edges.filter { $0.from == id || $0.to == id }.flatMap { [$0.from, $0.to] } + [id])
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
                                          parts: [n]))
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
}
