import SwiftUI

// Events ▸ Agents ▸ Trace, while the agent runs: where it is now, at the end of the newest prompt's rail and in its
// header. Read from the transcript's last step (AgentTrace.live).

/// The end of a running session's rail: where it is now. Working on a call, thinking, or done and waiting for your
/// next prompt. The time since ticks once a second, in this row only.
struct LiveStep: View {
    let live: AgentTrace.Live
    let first: Bool

    var body: some View {
        RailStep(symbol: LiveChip.symbol(live), tint: .primary, quiet: LiveChip.waiting(live), isFirst: first, isLast: true,
                 pulsing: !LiveChip.waiting(live)) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                    Text(LiveChip.title(live)).font(.callout.weight(.semibold))
                        .foregroundStyle(LiveChip.waiting(live) ? .secondary : .primary)
                    if case .running(let e) = live, !e.target.isEmpty {
                        Text(e.target).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: DS.Space.s)
                    Text(LiveChip.elapsed(live, now: ctx.date.timeIntervalSince1970))
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .liveGlow(!LiveChip.waiting(live))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Now: " + LiveChip.title(live))
    }
}

/// The newest prompt's state in its header, seen even when the card is folded.
struct LiveChip: View {
    let live: AgentTrace.Live

    var body: some View {
        HStack(spacing: 4) {
            if !Self.waiting(live) { PulseDot(color: .exec) }
            Text(Self.waiting(live) ? "Waiting for you" : "Working")
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 7).padding(.vertical, 2)
        .background(Capsule().fill(DS.selectionFill))
        .liveGlow(!Self.waiting(live), in: Capsule())
        .help(Self.title(live))
    }

    static func waiting(_ live: AgentTrace.Live) -> Bool { if case .waiting = live { true } else { false } }

    static func title(_ live: AgentTrace.Live) -> String {
        switch live {
        case .thinking: "Thinking"
        case .running(let e): "Running: " + AgentTraceTitles.title(e.tool)
        case .waiting: "Done, waiting for your next prompt"
        }
    }

    /// Whole seconds: a tenth ticking once a second reads as broken.
    static func ticking(_ s: Double) -> String {
        let t = Int(max(0, s))
        return t < 60 ? "\(t) s" : t < 3600 ? "\(t / 60) min \(t % 60) s" : "\(t / 3600) h \(t % 3600 / 60) min"
    }

    static func symbol(_ live: AgentTrace.Live) -> String {
        switch live {
        case .thinking: "ellipsis"
        case .running(let e): AgentTraceTitles.symbol(e.tool)
        case .waiting: "checkmark"
        }
    }

    static func elapsed(_ live: AgentTrace.Live, now: Double) -> String {
        switch live {
        case .thinking(let since): "for " + ticking(now - since)
        case .running(let e): "for " + ticking(now - e.ts)
        case .waiting(let since): "since " + Date(timeIntervalSince1970: since).formatted(date: .omitted, time: .shortened)
        }
    }
}

