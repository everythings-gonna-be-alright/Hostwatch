import SwiftUI

// MARK: - Working or idle

/// A running session's state in a dot: filled and pulsing while it works, a quiet ring while it waits. Checked every
/// few seconds, as an idle agent sends nothing that would redraw it.
struct ActivityDot: View {
    let session: AgentSession
    /// What its transcript says, when known: it wins over its last command.
    var said: AgentSession.Activity?
    /// Frozen by you or by a limit: neither working nor idle.
    var paused = false

    var body: some View {
        if session.isLive, paused {
            Image(systemName: "pause.fill").font(.system(size: 7, weight: .bold)).foregroundStyle(DS.attention)
                .help("Paused").accessibilityLabel("Paused")
        } else if session.isLive {
            TimelineView(.periodic(from: .now, by: 5)) { ctx in
                let a = said ?? session.activity(now: ctx.date)
                Group {
                    if a == .working {
                        Image(systemName: "circle.fill").foregroundStyle(.primary).symbolEffect(.pulse, options: .repeating)
                    } else {
                        Image(systemName: "circle").foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 6, weight: .bold))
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
            HStack(spacing: 4) {
                if a == .working { PulseDot(color: .exec) }
                Text(Self.short(a, now: ctx.date))
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(a == .working ? .primary : .secondary)
            .padding(.horizontal, 7).padding(.vertical, 1)
            .background(Capsule().fill(a == .working ? DS.selectionFill : DS.insetFill))
            .liveGlow(a == .working, in: Capsule())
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

    static func idle(_ s: TimeInterval) -> String {
        let m = Int(s / 60)
        return m < 1 ? "\(Int(s)) s" : m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min"
    }
}

