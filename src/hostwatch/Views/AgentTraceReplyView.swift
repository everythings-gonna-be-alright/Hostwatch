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
    let actions: HUDActions
    @ObservedObject var state: AgentsState
    /// The turn's closing reply: where the agent ended up.
    var closing = false

    private var thinkKey: String { "think|" + reply.id }
    private var showThinking: Bool { state.showReasoning || state.traceOpen.contains(thinkKey) }
    private var showSaid: Bool { state.showReplies || closing }

    var body: some View {
        RailStep(symbol: closing ? "flag.checkered" : "sparkle", tint: .primary,
                 quiet: reply.calls.isEmpty && reply.said.isEmpty && !closing,
                 isFirst: first, isLast: last, attention: reply.flagged, time: railTime(reply.ts - start)) {
            VStack(alignment: .leading, spacing: 6) {
                header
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
                    CallTree(calls: reply.calls, session: session, oldest: oldest, actions: actions, state: state)
                }
            }
        }
        .id(reply.id)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(closing ? "Where it ended up" : session.agent.short).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(Date(timeIntervalSince1970: reply.ts).formatted(date: .omitted, time: .standard))
                .font(.caption2).monospacedDigit().foregroundStyle(.tertiary)
            if !reply.thinking.isEmpty && !state.showReasoning { reasoningButton }
            Spacer(minLength: DS.Space.s)
            if let t = reply.tokens { TokenTag(usage: t) }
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

// MARK: - Calls

/// A reply's calls as its children, each on its branch, the newest on top.
struct CallTree: View {
    let calls: [TraceCall]
    let session: AgentSession
    let oldest: Double
    let actions: HUDActions
    @ObservedObject var state: AgentsState

    var body: some View {
        // Lazy too: one reply can hold hundreds of calls, and the trace's own lazy list builds a reply whole.
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(calls.reversed().enumerated()), id: \.element.id) { i, c in
                BranchRow(isLast: i == calls.count - 1) {
                    CallRow(call: c, session: session, oldest: oldest, actions: actions, state: state)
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
            Button {
                withAnimation(.snappy(duration: 0.2)) { state.toggleTrace(key) }
                // The call you open is the one the other views open on, by what the Mac saw it start.
                if !open, let e = step.seen.first(where: { $0.kind == .exec }) ?? step.seen.first { state.pinned = e }
            } label: { line(open) }
                .buttonStyle(.plain)
                .help(open ? "Fold this call" : "Open this call: why it ran, what the Mac saw, its result")
            ForEach(step.reasons.sorted(), id: \.self) { reason in
                Label(reason.prefix(1).uppercased() + reason.dropFirst(), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(DS.attention).padding(.leading, 26)
            }
            if open { details.padding(.leading, 26) }
            // A subagent's own calls: open with it, and while it runs.
            if !children.isEmpty && (open || e.end == nil) {
                CallTree(calls: children.map { TraceCall(step: $0) },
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
                NSPasteboard.general.setString(e.full.isEmpty ? e.target : e.full, forType: .string)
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
                        .font(DS.Face.data).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: DS.Space.s)
            if !call.childCalls.isEmpty {
                Text("\(call.childCalls.count) call\(call.childCalls.count == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary).fixedSize()
            }
            figures
            status
            Image(systemName: "chevron.right").font(DS.Face.mark).foregroundStyle(.tertiary)
                .rotationEffect(.degrees(open ? 90 : 0))
                .accessibilityHidden(true)
        }
        .frame(minHeight: 22)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// What the Mac saw for it, as small figures: processes, files, connections.
    @ViewBuilder private var figures: some View {
        // One pass: every row redraws with the trace, and four filters each over thousands of events lagged.
        let (execs, files, writes, nets) = step.seen.reduce(into: (0, 0, 0, 0)) { n, ev in
            switch ev.kind {
            case .exec: n.0 += 1
            case .file: n.1 += 1; if ev.extra.contains("w") { n.2 += 1 }
            case .net: n.3 += 1
            }
        }
        let kinds = state.seenKinds
        if !step.seen.isEmpty {
            HStack(spacing: 6) {
                if execs > 0, kinds.contains(.exec) { figure(.exec, execs) }
                if files > 0, kinds.contains(.file) { figure(.file, files) }
                if nets > 0, kinds.contains(.net) { figure(.net, nets) }
            }
            .fixedSize()
            .help("The Mac saw \(execs) process\(execs == 1 ? "" : "es"), \(files) file\(files == 1 ? "" : "s")"
                  + (writes > 0 ? " (\(writes) written)" : "") + " and \(nets) connection\(nets == 1 ? "" : "s") for it")
        }
    }

    /// Quiet, without the kind's colour: the call's words lead, these only count.
    private func figure(_ kind: EventKind, _ n: Int) -> some View {
        HStack(spacing: 2) {
            Image(systemName: kind.symbol).font(DS.Face.mark).accessibilityHidden(true)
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
            if !e.full.isEmpty {
                // A script: all of it, as the title shows only its first line.
                ExpandableText(text: e.full, lines: 12, font: DS.Face.dataLarge,
                               open: state.traceOpen.contains("script|" + e.id),
                               toggle: { withAnimation(.snappy(duration: 0.2)) { state.toggleTrace("script|" + e.id) } })
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).fill(Color.primary.opacity(0.05)))
            } else if !e.target.isEmpty {
                Text(e.target)
                    .font(DS.Face.dataLarge)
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
                               marked: focused ? state.traceMarked : [], state: state)
            }
            if !e.result.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.failed ? "Error" : "Result").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(e.result).font(DS.Face.data).foregroundStyle(.secondary)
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
