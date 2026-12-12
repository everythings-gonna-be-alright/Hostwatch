import Foundation

// Needs a Look as an inbox: its rows in order, and where the selection goes. Pure, so the keys are tested without a view.

/// Each finding's events, and the findings the agent's transcript has no tool call for.
struct AgentLookIndex {
    var events: [String: [ActivityEvent]] = [:]
    var loose: Set<String> = []

    init(events list: [ActivityEvent], turns: [TraceTurn], project: String) {
        for e in list { if let f = AgentFindings.of(e, project: project) { events[f.id, default: []].append(e) } }
        loose = Set(turns.flatMap(\.unexplained).compactMap { AgentFindings.of($0, project: project)?.id })
    }
}

struct AgentLookRow: Identifiable {
    enum What { case story(Story), finding(AgentFinding, unexplained: Bool) }
    let what: What

    var id: String {
        switch what {
        case .story(let s): s.id.uuidString
        case .finding(let f, _): f.id
        }
    }
}

enum AgentLook {
    /// Open stories, then the findings, the most serious first. Within a kind, what no tool call explains leads.
    static func rows(stories: [Story], findings: [AgentFinding], loose: Set<String>) -> [AgentLookRow] {
        let ordered = AgentFindings.ordered(findings)
        let sorted = AgentFinding.Kind.allCases.flatMap { kind in
            let mine = ordered.filter { $0.kind == kind }
            return mine.filter { loose.contains($0.id) } + mine.filter { !loose.contains($0.id) }
        }
        return stories.sorted { $0.lastSeen > $1.lastSeen }.map { AgentLookRow(what: .story($0)) }
            + sorted.map { AgentLookRow(what: .finding($0, unexplained: loose.contains($0.id))) }
    }

    /// The arrow keys: from nothing selected, down starts at the top and up at the bottom. It stops at both ends.
    /// The row the review card shows: the one you moved to, else the most serious.
    static func current(_ selected: String?, in ids: [String]) -> String? {
        selected.flatMap { ids.contains($0) ? $0 : nil } ?? ids.first
    }

    static func step(_ selected: String?, by n: Int, in ids: [String]) -> String? {
        guard !ids.isEmpty else { return nil }
        guard let selected, let i = ids.firstIndex(of: selected) else { return n > 0 ? ids.first : ids.last }
        return ids[min(max(i + n, 0), ids.count - 1)]
    }

    /// Where the selection goes when its row leaves the list: the row below, else the one above.
    static func after(_ gone: String, in ids: [String]) -> String? {
        guard let i = ids.firstIndex(of: gone) else { return nil }
        return i + 1 < ids.count ? ids[i + 1] : i > 0 ? ids[i - 1] : nil
    }

    /// Whether the header is one line: scrolled into the page, and only when the page is long enough that the room
    /// this frees doesn't bring the top back. Two marks, so it never flickers at one.
    static func compact(_ was: Bool, offset: Double, hidden: Double) -> Bool {
        was ? offset > 8 : offset > 48 && hidden > 400
    }
}
