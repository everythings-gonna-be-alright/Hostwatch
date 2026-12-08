import AppKit
import SwiftUI

// Events ▸ Agents ▸ Trace: one model reply on the rail, what it said and thought, and the tool calls it made as its
// children. A call is one line (what, on what, what the Mac saw, how long) that opens to the whole: why it ran,
// what the Mac saw it cause, its result, and a subagent's own calls under it.

struct ReplyRow: View {
    let reply: TraceReply
    let session: AgentSession
    let oldest: Double
    /// When the prompt began: the rail's time column counts from it.
    let start: Double
    let first: Bool
    let last: Bool
    /// Every call. Off (Key Steps): the calls that matter, the routine ones behind one line.
    let full: Bool
    let actions: HUDActions
    @ObservedObject var state: AgentsState
    /// The turn's closing reply: where the agent ended up.
    var closing = false

    private var thinkKey: String { "think|" + reply.id }
    private var showThinking: Bool {
        (state.traceEverything && state.showReasoning) || state.traceOpen.contains(thinkKey)
    }
    private var showSaid: Bool { !state.traceEverything || state.showReplies || closing }

    var body: some View {
        RailStep(symbol: closing ? "flag.checkered" : "sparkle", tint: .primary,
                 quiet: reply.calls.isEmpty && reply.said.isEmpty && !closing,
                 isFirst: first, isLast: last, attention: reply.flagged, time: railTime(reply.ts - start)) {
            VStack(alignment: .leading, spacing: 6) {
                // Key Steps leave out who and when: the rail says it is the agent, the prompt's line says when.
                if full || closing { header } else if !reply.thinking.isEmpty { reasoningButton }
                if showThinking {
                    ForEach(reply.thinking) { t in
                        ExpandableText(text: t.entry.text, lines: 3, font: .callout, italic: true,
                                       open: state.traceOpen.contains(t.id)) { state.toggleTrace(t.id) }
                            .foregroundStyle(.secondary)
                    }
                }
                if showSaid {
                    ForEach(reply.said) { s in
                        ExpandableText(text: s.entry.text, lines: closing ? 6 : 3, font: .callout,
                                       open: state.traceOpen.contains(s.id)) { state.toggleTrace(s.id) }
                    }
                }
                if !reply.calls.isEmpty {
                    CallTree(calls: reply.calls, routine: full ? [] : Set(reply.calls.filter { !matters($0) }.map(\.id)),
                             key: "calls|" + reply.id, session: session, oldest: oldest, actions: actions, state: state)
                }
            }
        }
        .id(reply.id)
    }

    private func matters(_ c: TraceCall) -> Bool {
        c.holds(state.traceFocus) || c.flagged || AgentTrace.weight(c.step) != .routine
            || c.step.entry.end == nil && session.isLive          // running: the live step below points at it
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(closing ? "Where it ended up" : session.agent.short).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(Date(timeIntervalSince1970: reply.ts).formatted(date: .omitted, time: .standard))
                .font(.caption2).monospacedDigit().foregroundStyle(.tertiary)
            if !reply.thinking.isEmpty && !(state.traceEverything && state.showReasoning) { reasoningButton }
            Spacer(minLength: DS.Space.s)
            if full, let t = reply.tokens { TokenTag(usage: t) }
        }
    }

    private var reasoningButton: some View {
        Button { withAnimation(.snappy(duration: 0.2)) { state.toggleTrace(thinkKey) } } label: {
            Label(state.traceOpen.contains(thinkKey) ? "Hide Reasoning" : "Reasoning", systemImage: "brain")
                .font(.caption)
        }
        .buttonStyle(.plain).foregroundStyle(.secondary)
        .help("What the model thought before this reply")
    }
}

/// Routine replies between two that matter (reading, searching, thinking), as one quiet line that opens in place.
struct FoldedReplies: View {
    let replies: [TraceReply]
    let session: AgentSession
    let oldest: Double
    let start: Double
    let first: Bool
    let last: Bool
    let actions: HUDActions
    @ObservedObject var state: AgentsState

    private var key: String { "run|" + (replies.first?.id ?? "") }

    var body: some View {
        let open = state.traceOpen.contains(key)
        let words = AgentTrace.describe(replies)
        VStack(alignment: .leading, spacing: 0) {
            RailStep(symbol: "ellipsis", quiet: true, isFirst: first, isLast: last && !open,
                     time: railTime((replies.first?.ts ?? start) - start)) {
                Button { withAnimation(.snappy(duration: 0.2)) { state.toggleTrace(key) } } label: {
                    HStack(spacing: 6) {
                        Text(words).font(.callout).foregroundStyle(.secondary)
                        Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tertiary)
                        Spacer(minLength: DS.Space.s)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(open ? "Fold these replies" : "Show these replies: routine reading, searching and thinking")
                .accessibilityLabel(words)
                .accessibilityHint(open ? "Folds them" : "Shows them")
            }
            if open {
                ForEach(Array(replies.enumerated()), id: \.element.id) { i, r in
                    ReplyRow(reply: r, session: session, oldest: oldest, start: start, first: false, last: last && i == replies.count - 1,
                             full: true, actions: actions, state: state)
                }
            }
        }
    }
}

// MARK: - Calls

/// A reply's calls as its children. Routine ones (Key Steps) wait behind one line: "3 routine calls: 2 reads, 1 search".
struct CallTree: View {
    let calls: [TraceCall]
    let routine: Set<String>
    /// Holds whether the routine calls are open.
    let key: String
    let session: AgentSession
    let oldest: Double
    let actions: HUDActions
    @ObservedObject var state: AgentsState

    var body: some View {
        let open = state.traceOpen.contains(key)
        let list = open ? calls : calls.filter { !routine.contains($0.id) }
        let hidden = calls.filter { routine.contains($0.id) }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                BranchRow(isLast: i == list.count - 1 && hidden.isEmpty) {
                    CallRow(call: c, session: session, oldest: oldest, actions: actions, state: state)
                }
            }
            if !hidden.isEmpty {
                BranchRow(isLast: true) {
                    Button { withAnimation(.snappy(duration: 0.2)) { state.toggleTrace(key) } } label: {
                        HStack(spacing: 6) {
                            Text(open ? "Fold the routine calls"
                                      : "\(hidden.count) routine call\(hidden.count == 1 ? "" : "s"): "
                                        + AgentTrace.describe(hidden.map(\.step)))
                                .font(.caption).foregroundStyle(.secondary)
                            Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(minHeight: 22)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(open ? "Fold the reading and searching" : "Show the reading and searching this reply did")
                }
            }
        }
    }
}

/// The call you came to from the timeline: a ring that blinks twice as it arrives, then stays.
private struct FocusRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let ring = RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).strokeBorder(Color.primary.opacity(0.45), lineWidth: 1.5)
        if reduceMotion {
            ring
        } else {
            ring.keyframeAnimator(initialValue: 1.0, repeating: false) { v, k in v.opacity(k) } keyframes: { _ in
                LinearKeyframe(0.15, duration: 0.25)
                LinearKeyframe(1.0, duration: 0.25)
                LinearKeyframe(0.15, duration: 0.25)
                LinearKeyframe(1.0, duration: 0.25)
            }
        }
    }
}

/// One tool call in one line, opening to the whole.
struct CallRow: View {
    let call: TraceCall
    let session: AgentSession
    let oldest: Double
    let actions: HUDActions
    @ObservedObject var state: AgentsState

    private var step: TraceStep { call.step }
    private var e: TranscriptEntry { step.entry }
    private var key: String { "call|" + e.id }
    /// The call you clicked on the timeline.
    private var focused: Bool { state.traceFocus == e.id }
    /// Running now: no result yet, in a session still running (an interrupted call has none either).
    private var running: Bool { e.end == nil && session.isLive }

    var body: some View {
        let open = state.traceOpen.contains(key)
        let children = call.childCalls
        VStack(alignment: .leading, spacing: 4) {
            Button { withAnimation(.snappy(duration: 0.2)) { state.toggleTrace(key) } } label: { line(open) }
                .buttonStyle(.plain)
                .help(open ? "Fold this call" : "Open this call: why it ran, what the Mac saw, its result")
            ForEach(step.reasons.sorted(), id: \.self) { reason in
                Label(reason.prefix(1).uppercased() + reason.dropFirst(), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(DS.attention).padding(.leading, 26)
            }
            if open { details.padding(.leading, 26) }
            // A subagent's own calls: open with it, and while it runs.
            if !children.isEmpty && (open || e.end == nil) {
                CallTree(calls: children.map { TraceCall(step: $0) }, routine: [], key: "sub|" + e.id,
                         session: session, oldest: oldest, actions: actions, state: state)
                    .padding(.leading, 8)
            }
        }
        .padding(.vertical, running || focused ? 3 : 1).padding(.horizontal, running || focused ? 6 : 0)
        .background {
            if focused { RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).fill(DS.selectionFill) }
        }
        .overlay { if focused { FocusRing() } }
        .liveGlow(running)
        .id(e.id)
        .contextMenu {
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(e.target, forType: .string)
            }
            if let first = step.seen.first {
                Button("Ask AI…", systemImage: "sparkles") { actions.askAI(first) }
                if first.kind == .exec { Button("Launch Chain…") { actions.showLaunchChain(first) } }
            }
        }
    }

    private func line(_ open: Bool) -> some View {
        HStack(alignment: .top, spacing: DS.Space.s) {
            SymbolTile(symbol: step.flagged ? "exclamationmark.triangle.fill" : AgentTraceTitles.symbol(e.tool),
                       color: step.flagged ? DS.attention : AgentTraceTitles.tint(e.tool), size: 18)
            let heading = AgentTraceTitles.heading(e)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: DS.Space.s) {
                    Text(heading.title).font(.callout.weight(.medium)).foregroundStyle(.primary)
                        .lineLimit(1).truncationMode(.tail)
                    if e.sidechain { Chip(text: "Subagent", symbol: "person.2", color: .secondary).fixedSize() }
                }
                if !heading.detail.isEmpty {
                    Text(heading.detail)
                        .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: DS.Space.s)
            if !call.childCalls.isEmpty {
                Text("\(call.childCalls.count) call\(call.childCalls.count == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary).fixedSize()
            }
            figures
            status
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary)
                .rotationEffect(.degrees(open ? 90 : 0))
                .accessibilityHidden(true)
        }
        .frame(minHeight: 22)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// What the Mac saw for it, as small figures: processes, files, connections.
    @ViewBuilder private var figures: some View {
        let execs = step.seen.filter { $0.kind == .exec }.count
        let files = step.seen.filter { $0.kind == .file }
        let writes = files.filter { $0.extra.contains("w") }.count
        let nets = step.seen.filter { $0.kind == .net }.count
        if !step.seen.isEmpty {
            HStack(spacing: 6) {
                if execs > 0 { figure(.exec, execs) }
                if !files.isEmpty { figure(.file, files.count) }
                if nets > 0 { figure(.net, nets) }
            }
            .fixedSize()
            .help("The Mac saw \(execs) process\(execs == 1 ? "" : "es"), \(files.count) file\(files.count == 1 ? "" : "s")"
                  + (writes > 0 ? " (\(writes) written)" : "") + " and \(nets) connection\(nets == 1 ? "" : "s") for it")
        }
    }

    /// Quiet, without the kind's colour: the call's words lead, these only count.
    private func figure(_ kind: EventKind, _ n: Int) -> some View {
        HStack(spacing: 2) {
            Image(systemName: kind.symbol).font(.system(size: 9, weight: .medium)).accessibilityHidden(true)
            Text("\(n)").font(.caption2).monospacedDigit()
        }
        .foregroundStyle(.tertiary)
    }

    @ViewBuilder private var status: some View {
        if e.end == nil {
            ProgressView().controlSize(.mini).help("Running")
        } else if e.failed {
            Label("Failed", systemImage: "xmark.circle").font(.caption).foregroundStyle(.secondary).fixedSize()
                .help("The tool reported an error")
        } else if let end = e.end, end - e.ts >= 0.5 {
            Text(AgentTraceTitles.duration(end - e.ts)).font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
        }
    }

    // MARK: Opened

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !e.text.isEmpty, !e.target.isEmpty, AgentTraceTitles.heading(e).title != e.text {
                Text(e.text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !e.target.isEmpty {
                Text(e.target)
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(8).truncationMode(.middle)
                    .textSelection(.enabled)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).fill(Color.primary.opacity(0.05)))
            }
            if step.seen.isEmpty {
                Text(seenNothing).font(.caption).foregroundStyle(.tertiary)
            } else {
                TraceEventList(events: step.seen, start: e.ts, limit: 40, project: session.cwd, actions: actions,
                               marked: focused ? state.traceMarked : [])
            }
            if !e.result.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.failed ? "Error" : "Result").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(e.result).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                        .lineLimit(8).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).fill(Color.primary.opacity(0.04)))
            }
            Text(Date(timeIntervalSince1970: e.ts).formatted(date: .omitted, time: .standard)
                 + (e.end.map { " · took " + AgentTraceTitles.duration(max(0, $0 - e.ts)) } ?? " · still running"))
                .font(.caption2).monospacedDigit().foregroundStyle(.tertiary)
        }
    }

    private var seenNothing: String {
        if AgentTranscript.kind(e.tool) == .shell, e.ts < oldest { return "Older than the events list: Time Travel has what it did" }
        switch AgentTranscript.kind(e.tool) {
        case .shell: return e.end == nil ? "Nothing seen yet" : "The Mac saw nothing for it"
        case .read, .write: return "Done inside the agent"
        default: return "Done inside the agent or on its server"
        }
    }
}
