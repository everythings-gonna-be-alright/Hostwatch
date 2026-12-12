import AppKit
import SwiftUI

// Events ▸ Agents: what the Trace, Timeline and Graph views keep between redraws (no @State macro with the command
// line tools).

/// The selected session and what each view has open.
@MainActor
final class AgentsState: ObservableObject {
    @Published var selected: Int?
    /// The trace tells what the agent meant and what followed, the timeline when, the graph what joins what.
    @Published var view: AgentPage = .trace { didSet { if view != oldValue { compact = false } } }
    /// Every session on one page instead of one.
    @Published var overview = false
    /// Needs a Look: the whole list, the row the keys act on, the one previewed, the one under the pointer, and a wish
    /// to move the keys there, kept until the panel is on screen to take them.
    @Published var lookAll = false
    @Published var lookSelected: String?
    @Published var lookPreview: String?
    @Published var lookWanted = false
    let lookHover = GraphHover()
    /// The header's facts, in a popover.
    @Published var details = false
    /// Scrolled into the trace: the header is one line.
    @Published var compact = false
    let changes = AgentChangesState()
    let eventsMemo = ViewMemo<[ActivityEvent]>()
    let lookMemo = ViewMemo<AgentLookIndex>()
    let turnMemo = ViewMemo<AgentBrief.Turn?>()
    /// The trace: what is open (texts and a call's activity), what it shows, and the call to bring into view.
    @Published var traceOpen: Set<String> = []
    @Published var showReasoning = true
    @Published var showReplies = true
    /// What the Mac saw that the trace lists under a call: processes, files, connections. Never none.
    @Published var seenKinds: Set<EventKind> = Set(EventKind.allCases)

    func showKind(_ kind: EventKind) -> Binding<Bool> {
        Binding(get: { self.seenKinds.contains(kind) }, set: { on in
            if on { self.seenKinds.insert(kind) } else if self.seenKinds.count > 1 { self.seenKinds.remove(kind) }
        })
    }
    @Published var onlyWorthALook = false
    @Published var traceFocus: String?
    /// The scroll on its way there.
    var bringing: Task<Void, Never>?
    /// What a click on the timeline asked the trace to find, bumped per jump, and the events it was, marked there.
    @Published var traceTarget: [ActivityEvent] = []
    @Published var traceJump = 0
    @Published var traceMarked: Set<UUID> = []
    /// A prompt to open in the trace (from the graph).
    @Published var traceTurn: String?

    /// The trace was opened at a place of its own: what you picked before doesn't move it.
    private var placed = false
    func takePlaced() -> Bool { defer { placed = false }; return placed }

    func show(inTrace events: [ActivityEvent]) {
        placed = view != .trace
        if let e = events.max(by: { $0.ts < $1.ts }) { pinned = e }
        traceTarget = events
        traceJump += 1
        view = .trace
    }

    /// A reply or a call of the conversation, by its id.
    func show(entry id: String) {
        placed = view != .trace
        traceFocus = id
        traceOpen.insert("call|" + id)          // opened where it lands
        view = .trace
    }

    func show(turn: String) {
        placed = view != .trace
        traceTurn = turn
        traceJump += 1
        view = .trace
    }
    /// Prompt cards opened or folded by hand. Untouched, Summary folds them all to how they ended, Detail opens the
    /// newest and those worth a look.
    @Published var turnsOpen: Set<String> = []
    @Published var turnsClosed: Set<String> = []
    /// The trace's level: a card per prompt with its outcome (the default), or every step. Kept between launches.
    @Published var summary = UserDefaults.standard.object(forKey: AgentsState.summaryKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(summary, forKey: Self.summaryKey) }
    }
    nonisolated static let summaryKey = "agentTraceSummary"

    func isOpen(_ turn: TraceTurn, newest: Bool) -> Bool {
        if turnsClosed.contains(turn.id) { return false }
        if turnsOpen.contains(turn.id) { return true }
        return !summary && (newest || turn.flagged)
    }

    /// Switches the level: what you opened or folded by hand in these prompts goes back to the level's own.
    func setSummary(_ on: Bool, turns: [TraceTurn]) {
        let ids = Set(turns.map(\.id))
        turnsOpen.subtract(ids)
        turnsClosed.subtract(ids)
        summary = on
    }

    func toggleTurn(_ turn: TraceTurn, newest: Bool) {
        if isOpen(turn, newest: newest) {
            turnsOpen.remove(turn.id); turnsClosed.insert(turn.id)
        } else {
            turnsClosed.remove(turn.id); turnsOpen.insert(turn.id)
        }
    }
    let transcript = TranscriptReader()
    let traceMemo = ViewMemo<[TraceTurn]>()
    let saidMemo = ViewMemo<[String: String]>()
    /// Bumped once events stop pouring in, for the redraw that shows the latest.
    @Published var settle = 0

    func toggleTrace(_ id: String) {
        if traceOpen.contains(id) { traceOpen.remove(id) } else { traceOpen.insert(id) }
    }
    /// The timeline's names column, as you dragged it: kept for the next launch (a viewer's convenience, so plain
    /// defaults, a missing value is the standard width).
    @Published var timelineLabelWidth: CGFloat = {
        let w = UserDefaults.standard.double(forKey: AgentsState.labelWidthKey)
        return w > 0 ? CGFloat(w) : AgentTimelineView.labelWidth
    }() {
        didSet { UserDefaults.standard.set(Double(timelineLabelWidth), forKey: Self.labelWidthKey) }
    }
    static let labelWidthKey = "agentTimelineLabelWidth"
    /// The timeline's span, its open lanes, and the call clicked (kept in the strip below the lanes).
    @Published var range: AgentTimeline.Range = .fifteen
    /// The timeline narrowed to one prompt's stretch (a click on it), else nil for the span picked.
    @Published var promptSpan: AgentTimeline.PromptSpan?
    @Published var lanesOpen: Set<String> = []
    /// What you picked, in whichever view: the timeline's clicked mark, the trace's clicked row, the graph's box and
    /// the changed file all lead here, and each view opens on it (`SessionDetail.carry`).
    @Published var pinned: ActivityEvent?
    @Published var pinnedLane = ""
    /// Where you moved the timeline's right edge to, nil while it follows now.
    @Published var windowEdge: Double?
    let timelineMemo = ViewMemo<[AgentLane]>()
    /// The graph's selected box, and the column listed in full ("commands", "folders", "destinations").
    @Published var graphSelection: String?
    /// The panel beside the graph: hide it for room.
    @Published var graphPanel = true
    /// The box under the pointer: its lines light up until you click one. Its own object: a hover redraws the graph,
    /// not the whole Agents view.
    let graphHover = GraphHover()
    /// Each command in plain words, shared by the graph and the timeline.
    let words = CommandExplainer()
    @Published var allOf: String?
    let graphMemo = ViewMemo<AgentGraph>()
}

/// What is under the pointer, by id: a hover redraws the view that follows it and nothing else.
@MainActor
final class GraphHover: ObservableObject {
    @Published var id: String?
}
