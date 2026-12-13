import SwiftUI

// MARK: - Working or idle

/// A running session's state in a dot: filled and breathing while it works, a quiet ring while it waits. Checked every
/// few seconds, as an idle agent sends nothing that would redraw it.
struct ActivityDot: View {
    let session: AgentSession
    /// What its transcript says, when known: it wins over its last command.
    var said: AgentSession.Activity?
    /// Frozen by you or by a limit: neither working nor idle.
    var paused = false
    @Environment(\.tabOnScreen) private var onScreen

    var body: some View {
        if session.isLive, paused {
            Image(systemName: "pause.fill").font(DS.Face.dot).foregroundStyle(DS.attention)
                .help("Paused").accessibilityLabel("Paused")
        } else if session.isLive {
            TimelineView(.periodic(from: .now, by: 5)) { ctx in
                let a = said ?? session.activity(now: ctx.date)
                Group {
                    if a == .working {
                        Image(systemName: "circle.fill").foregroundStyle(EventKind.exec.color).symbolEffect(.breathe, options: .repeating, isActive: onScreen)
                    } else {
                        Image(systemName: "circle").foregroundStyle(.secondary)
                    }
                }
                .font(DS.Face.dot)
                .help(ActivityBadge.words(a, now: ctx.date))
                .accessibilityLabel(ActivityBadge.words(a, now: ctx.date))
            }
        }
    }
}

/// The session header's state: Working, Idle 12 min, Ended.
struct ActivityBadge: View {
    let session: AgentSession
    var said: AgentSession.Activity?
    var paused = false

    var body: some View {
        if paused {
            Label("Paused", systemImage: "pause.fill").font(.caption.weight(.semibold)).labelStyle(.titleAndIcon)
                .padding(.horizontal, 7).padding(.vertical, 1)
                .background(Capsule().fill(DS.attention.opacity(0.18)))
                .fixedSize()
        } else {
            state
        }
    }

    private var state: some View {
        TimelineView(.periodic(from: .now, by: 5)) { ctx in
            let a = said ?? session.activity(now: ctx.date)
            Group {
                if a == .working {
                    WorkingChip()
                } else {
                    Text(Self.short(a, now: ctx.date))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(DS.insetFill))
                }
            }
            .help(Self.words(a, now: ctx.date))
        }
        .fixedSize()
    }

    static func short(_ a: AgentSession.Activity, now: Date) -> String {
        switch a {
        case .working: "Working"
        case .idle(let since): "Idle " + idle(now.timeIntervalSince(since))
        case .ended: "Ended"
        }
    }

    static func words(_ a: AgentSession.Activity, now: Date) -> String {
        switch a {
        case .working: "Working: running a call, thinking, or it touched a file in the last seconds"
        case .idle(let since): "Running, idle for \(idle(now.timeIntervalSince(since))): waiting for you or thinking"
        case .ended: "Ended"
        }
    }

    static func idle(_ s: TimeInterval) -> String { AgentBrief.span(s) }
}

