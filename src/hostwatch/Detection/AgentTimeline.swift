import Foundation

// Events ▸ Agents ▸ Timeline: a session as lanes over time, as a Gantt chart. A lane is a command (repeats share
// one), and its bars are when each run was busy, its marks the files, connections and commands inside it. A lane
// folds what is below it into its own row, so a folded lane still shows everything that happened in it. Pure.

struct AgentLane: Identifiable {
    enum Kind { case command, program, files, network, folder, destination }

    /// One run of a command: from its launch to the last thing its process tree did.
    struct Span {
        var start: Double
        var end: Double
        var flagged: Bool
        var event: ActivityEvent
    }

    /// One call: a file opened, a connection, a command started below this lane's own.
    struct Mark {
        var ts: Double
        var kind: EventKind
        var write: Bool
        var reason: String?
        var event: ActivityEvent
    }

    var id: String
    var kind: Kind
    var title: String
    var detail = ""
    var spans: [Span] = []
    /// Its own calls. `allMarks` adds every lane below it: what a folded lane draws.
    var marks: [Mark] = []
    var children: [AgentLane] = []

    /// Why its own runs were worth a look (a span carries only the flag).
    var spanReasons: Set<String> = []

    // Worked out once by `refresh()` when the lane is made, not at every redraw: a lane read them for each row,
    // each second, walking everything below it every time, and a busy session's timeline lagged.
    /// Its calls and runs with those of every lane below it: what a folded lane draws.
    private(set) var allMarks: [Mark] = []
    private(set) var allSpans: [Span] = []
    private(set) var first: Double = .infinity
    private(set) var last: Double = 0
    /// Why it, or anything below it, is worth a look.
    private(set) var reasons: Set<String> = []

    /// Runs of it (a command run ten times is one lane with ten bars).
    var runs: Int { spans.count }
    var calls: Int { allMarks.count + allSpans.count }
    var flagged: Bool { !reasons.isEmpty }

    /// Works out the totals from its own calls and its children's totals (children refreshed first).
    mutating func refresh() {
        allMarks = marks + children.flatMap(\.allMarks)
        allSpans = spans + children.flatMap(\.allSpans)
        first = min(spans.map(\.start).min() ?? .infinity, marks.map(\.ts).min() ?? .infinity, children.map(\.first).min() ?? .infinity)
        last = max(spans.map(\.end).max() ?? 0, marks.map(\.ts).max() ?? 0, children.map(\.last).max() ?? 0)
        reasons = children.reduce(spanReasons.union(marks.compactMap(\.reason))) { $0.union($1.reasons) }
    }

    func refreshed() -> AgentLane { var l = self; l.refresh(); return l }
}

enum AgentTimeline {
    /// A program's runs fold under it from this many different command lines.
    static let programFold = 4

    static func build(_ events: [ActivityEvent], agentPid: Int, project: String = "") -> [AgentLane] {
        let sorted = events.sorted { ($0.ts, $0.seq) < ($1.ts, $1.seq) }
        var launch: [Int: ActivityEvent] = [:]
        var activity: [Int: [ActivityEvent]] = [:]
        var childrenOf: [Int: [Int]] = [:]
        for e in sorted {
            if e.kind == .exec, e.pid != agentPid {
                if launch[e.pid] == nil { childrenOf[e.ppid, default: []].append(e.pid) }
                launch[e.pid] = e
            } else if e.kind != .exec {
                activity[e.pid, default: []].append(e)
            }
        }
        let known = Set(launch.keys).union([agentPid])
        for pid in activity.keys where pid != agentPid && launch[pid] == nil { childrenOf[agentPid, default: []].append(pid) }
        for (pid, e) in launch where !known.contains(e.ppid) && e.ppid != agentPid && !activity.keys.contains(e.ppid) {
            childrenOf[agentPid, default: []].append(pid)
        }

        func mark(_ e: ActivityEvent) -> AgentLane.Mark {
            AgentLane.Mark(ts: e.ts, kind: e.kind, write: e.kind == .file && e.extra.contains("w"),
                           reason: AgentActivity.flagReason(e, project: project), event: e)
        }

        var visited: Set<Int> = []
        func lane(_ pid: Int) -> AgentLane? {
            guard visited.insert(pid).inserted else { return nil }
            let own = activity[pid] ?? []
            guard let e = launch[pid] ?? own.first else { return nil }
            let kids = (childrenOf[pid] ?? []).compactMap(lane)
            let reason = launch[pid].flatMap { AgentActivity.flagReason($0, project: project) }
            var l = AgentLane(id: "p\(pid)", kind: .command, title: launch[pid].map(AgentActivity.commandTitle) ?? e.name,
                              detail: launch[pid]?.args ?? e.proc)
            l.children = merge(kids) + places(own, id: l.id, mark: mark)
            l.refresh()
            l.spans = [AgentLane.Span(start: e.ts, end: max(e.ts, l.last), flagged: reason != nil, event: e)]
            if let reason { l.spanReasons = [reason] }
            l.refresh()
            return l
        }

        let top = merge((childrenOf[agentPid] ?? []).compactMap(lane))
        var lanes = fold(top)
        let own = activity[agentPid] ?? []
        let files = own.filter { $0.kind == .file }, nets = own.filter { $0.kind == .net }
        if !files.isEmpty {
            lanes.append(AgentLane(id: "agent|files", kind: .files, title: "Files the agent opened",
                                   children: places(files, id: "agent", mark: mark)).refreshed())
        }
        if !nets.isEmpty {
            lanes.append(AgentLane(id: "agent|net", kind: .network, title: "The agent's connections",
                                   children: places(nets, id: "agent", mark: mark)).refreshed())
        }
        return newestStartFirst(lanes)
    }

    /// A process's own files by folder and connections by destination, a lane each.
    private static func places(_ events: [ActivityEvent], id: String, mark: (ActivityEvent) -> AgentLane.Mark) -> [AgentLane] {
        var out: [String: AgentLane] = [:]
        for e in events {
            let key: String, lane: AgentLane
            if e.kind == .file {
                let folder = (e.target as NSString).deletingLastPathComponent
                key = "\(id)|f|\(folder)"
                lane = AgentLane(id: key, kind: .folder, title: AgentActivity.shortPath(folder), detail: folder)
            } else {
                let place = e.host.isEmpty ? (e.remoteHost ?? e.target) : (DomainRegistry.registrable(e.host) ?? e.host)
                key = "\(id)|n|\(place)"
                lane = AgentLane(id: key, kind: .destination, title: place)
            }
            out[key, default: lane].marks.append(mark(e))
        }
        return newestStartFirst(out.values.map { $0.refreshed() })
    }

    /// Sibling lanes of the same command become one, their runs side by side.
    private static func merge(_ lanes: [AgentLane]) -> [AgentLane] {
        var out: [AgentLane] = []
        var at: [String: Int] = [:]
        for l in lanes {
            guard l.kind == .command else { out.append(l); continue }
            if let i = at[l.title] {
                out[i].spans += l.spans
                out[i].marks += l.marks
                out[i].spanReasons.formUnion(l.spanReasons)
                out[i].children = mergeChildren(out[i].children + l.children)
                out[i].refresh()
            } else {
                at[l.title] = out.count
                out.append(l)
            }
        }
        return out
    }

    /// Children of merged runs: commands by title, places by what they name.
    private static func mergeChildren(_ lanes: [AgentLane]) -> [AgentLane] {
        var commands = merge(lanes.filter { $0.kind == .command })
        var places: [String: AgentLane] = [:]
        for l in lanes where l.kind != .command {
            let key = "\(l.kind)|\(l.detail.isEmpty ? l.title : l.detail)"
            if var p = places[key] { p.marks += l.marks; places[key] = p.refreshed() } else { places[key] = l }
        }
        commands += places.values
        return commands
    }

    /// Many different commands of one program ("git status", "git diff", …) fold under one lane for the program.
    private static func fold(_ lanes: [AgentLane]) -> [AgentLane] {
        func program(_ l: AgentLane) -> String { String(l.title.split(separator: " ", maxSplits: 1).first ?? Substring(l.title)) }
        let groups = Dictionary(grouping: lanes.filter { $0.kind == .command }, by: program)
        let folded = Set(groups.filter { $0.value.count >= programFold }.keys)
        var out: [AgentLane] = []
        var placed: Set<String> = []
        for l in lanes {
            let name = program(l)
            guard l.kind == .command, folded.contains(name) else { out.append(l); continue }
            guard placed.insert(name).inserted, let group = groups[name] else { continue }
            out.append(AgentLane(id: "prog|\(name)", kind: .program, title: name,
                                 detail: "\(group.count) different commands", children: newestStartFirst(group)).refreshed())
        }
        return out
    }

    /// The newest lane on top: a lane keeps its place as it grows, and what starts now appears at the top.
    static func newestStartFirst(_ lanes: [AgentLane]) -> [AgentLane] {
        lanes.sorted { $0.first != $1.first ? $0.first > $1.first : $0.id < $1.id }
    }

    /// The lanes whose words match, with the lanes that lead to them. A lane whose own calls match keeps only those.
    static func filter(_ lanes: [AgentLane], _ query: String) -> [AgentLane] {
        let q = query.lowercased()
        return lanes.compactMap { l in
            if l.title.lowercased().contains(q) || l.detail.lowercased().contains(q) { return l }
            var kept = l
            kept.children = filter(l.children, query)
            kept.marks = l.marks.filter { $0.event.target.lowercased().contains(q) || $0.event.host.lowercased().contains(q) }
            return kept.children.isEmpty && kept.marks.isEmpty ? nil : kept.refreshed()
        }
    }

    /// One visible row: a lane at its depth, open or folded.
    struct Row: Identifiable {
        let lane: AgentLane
        let depth: Int
        let open: Bool
        var id: String { lane.id }
    }

    /// The open lanes as rows, those that did nothing inside `window` left out. While searching, all is open.
    static func rows(_ lanes: [AgentLane], open: Set<String>, allOpen: Bool, in window: ClosedRange<Double>) -> [Row] {
        var out: [Row] = []
        func walk(_ list: [AgentLane], depth: Int) {
            for l in list where l.last >= window.lowerBound && l.first <= window.upperBound {
                let isOpen = !l.children.isEmpty && (allOpen || open.contains(l.id))
                out.append(Row(lane: l, depth: depth, open: isOpen))
                if isOpen { walk(l.children, depth: depth + 1) }
            }
        }
        walk(lanes, depth: 0)
        return out
    }

    /// Every lane that can open, for Expand All.
    static func openable(_ lanes: [AgentLane]) -> Set<String> {
        lanes.reduce(into: Set<String>()) { ids, l in
            if !l.children.isEmpty { ids.insert(l.id); ids.formUnion(openable(l.children)) }
        }
    }

    /// The calls of a stretch of time in `count` equal slices, for the overview above the lanes.
    struct Slice: Equatable {
        var exec = 0, file = 0, net = 0
        var flagged = false
        var total: Int { exec + file + net }
    }

    static func density(_ lanes: [AgentLane], over range: ClosedRange<Double>, count: Int) -> [Slice] {
        var out = Array(repeating: Slice(), count: max(1, count))
        let width = max(1, range.upperBound - range.lowerBound)
        func at(_ t: Double) -> Int? {
            guard range.contains(t) else { return nil }
            return min(out.count - 1, Int((t - range.lowerBound) / width * Double(out.count)))
        }
        for l in lanes {
            for s in l.allSpans { if let i = at(s.start) { out[i].exec += 1; if s.flagged { out[i].flagged = true } } }
            for m in l.allMarks {
                guard let i = at(m.ts) else { continue }
                if m.kind == .net { out[i].net += 1 } else { out[i].file += 1 }
                if m.reason != nil { out[i].flagged = true }
            }
        }
        return out
    }

    /// A track for each bar (start, end), so that bars on one track don't overlap: each goes on the first track free
    /// `gap` before its start. From `max` tracks on, the rest share the last.
    static func tracks(_ bars: [(start: Double, end: Double)], gap: Double, max: Int) -> [Int] {
        var ends: [Double] = []
        var out = Array(repeating: 0, count: bars.count)
        for i in bars.indices.sorted(by: { bars[$0].start < bars[$1].start }) {
            let (start, end) = bars[i]
            if let t = ends.firstIndex(where: { $0 + gap <= start }) {
                out[i] = t; ends[t] = end
            } else if ends.count < max {
                out[i] = ends.count; ends.append(end)
            } else {
                out[i] = max - 1; ends[max - 1] = Swift.max(ends[max - 1], end)
            }
        }
        return out
    }

    // MARK: Time

    enum Range: String, CaseIterable {
        case five, fifteen, hour, session

        var title: String {
            switch self {
            case .five: "5 min"
            case .fifteen: "15 min"
            case .hour: "1 hour"
            case .session: "Session"
            }
        }

        /// A pinch steps one span in or out.
        var closer: Range { self == .session ? .hour : self == .hour ? .fifteen : .five }
        var wider: Range { self == .five ? .fifteen : self == .fifteen ? .hour : .session }

        var seconds: Double? {
            switch self {
            case .five: 300
            case .fifteen: 900
            case .hour: 3600
            case .session: nil
            }
        }
    }

    /// The window drawn: `range` up to `end` (or up to `edge`, where you moved it), or the whole session with a little
    /// room on each side.
    static func window(_ range: Range, sessionStart: Double, end: Double, edge: Double? = nil) -> ClosedRange<Double> {
        if let s = range.seconds {
            let right = min(end, max(edge ?? end, sessionStart + s))
            return (right - s)...right
        }
        let span = max(60, end - sessionStart)
        return (sessionStart - span * 0.02)...(end + span * 0.01)
    }

    /// The window's right edge that brings a moment into view: the one it has when it already does.
    static func edge(for ts: Double, range: Range, sessionStart: Double, end: Double, edge: Double?) -> Double? {
        range == .session || window(range, sessionStart: sessionStart, end: end, edge: edge).contains(ts) ? edge : ts + 60
    }

    /// The top lane an event is drawn in: its title, as a click on the mark names it.
    static func lane(of e: ActivityEvent, in lanes: [AgentLane]) -> String {
        lanes.first { l in l.allMarks.contains { $0.event.id == e.id } || l.allSpans.contains { $0.event.id == e.id } }?.title ?? e.name
    }

    /// One prompt's stretch of the session: from it to the next prompt, the latest to now (`end` nil).
    struct PromptSpan: Equatable {
        var id: String
        var text: String
        var start: Double
        var end: Double?
    }

    /// Every prompt in the transcript, oldest first, each up to the next.
    static func promptSpans(_ entries: [TranscriptEntry]) -> [PromptSpan] {
        let prompts = entries.filter { $0.kind == .prompt }.sorted { $0.ts < $1.ts }
        return prompts.indices.map { i in
            PromptSpan(id: prompts[i].id, text: prompts[i].text, start: prompts[i].ts,
                       end: i + 1 < prompts.count ? prompts[i + 1].ts : nil)
        }
    }

    /// The lanes' window for one prompt: its stretch with a little room either side, never under 20 s.
    static func window(_ prompt: PromptSpan, now: Double) -> ClosedRange<Double> {
        let end = max(prompt.end ?? now, prompt.start + 20)
        let pad = (end - prompt.start) * 0.03
        return (prompt.start - pad)...(end + pad)
    }

    /// Ticks for the ruler: a round step that gives about six of them.
    static func ticks(_ window: ClosedRange<Double>) -> [Double] {
        let span = window.upperBound - window.lowerBound
        let steps: [Double] = [10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200, 10800, 21600]
        let step = steps.first { span / $0 <= 7 } ?? 43200
        var t = (window.lowerBound / step).rounded(.up) * step
        var out: [Double] = []
        while t <= window.upperBound { out.append(t); t += step }
        return out
    }
}
