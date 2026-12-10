import SwiftUI

/// The story window's *Attack steps* card: the techniques seen so far, in order, and what most often came next in
/// published attacks. Information only, so it carries no status colour (ADR 0034).
struct StoryAttackCard: View {
    let story: Story
    let openProtection: () -> Void

    var body: some View {
        let seen = story.techniques
        if !seen.isEmpty {
            Card(title: "Attack steps", symbol: "list.number") {
                FlowLayout(spacing: 6) {
                    ForEach(Array(seen.enumerated()), id: \.element) { i, t in
                        Chip(text: "\(i + 1). \(t.label)", symbol: t.symbol, color: .secondary)
                            .help("MITRE ATT&CK technique \(t.id)")
                    }
                }
                Text("How security tools name these steps (MITRE ATT&CK), in the order they first happened.")
                    .font(.caption).foregroundStyle(.secondary)
                // A dismissed story is closed: nothing to look ahead to.
                let next = story.dismissed ? [] : NextSteps.likely(after: seen)
                if !next.isEmpty { coming(next) }
            }
        }
    }

    private func coming(_ next: [NextStep]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack {
                Text("What could come next").font(.headline)
                Spacer()
                Button("Open Protection", action: openProtection)
                    .buttonStyle(.glass).controlSize(.small)
                    .help("See what Hostwatch holds before it happens")
            }
            ForEach(next, id: \.technique) { step in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: step.technique.symbol).foregroundStyle(.secondary).frame(width: 18)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.technique.plain).fontWeight(.semibold)
                        Text(step.technique.hold + ".").foregroundStyle(.secondary)
                        Text("\(step.technique.label) came next in \(step.attacks) of \(step.of) published attacks")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .font(.callout)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
                .accessibilityElement(children: .combine)
            }
            Text("Only if this is an attack. It doesn't change the score, and nothing is blocked because of it.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// A timeline step's techniques, under why it counts. Nothing for a step that doesn't count.
struct StepTechniques: View {
    let step: StoryStep

    var body: some View {
        let found = StoryEvidence.counts(step) ? AttackTechnique.of(step) : []
        if !found.isEmpty {
            Label(found.map(\.label).joined(separator: ", "), systemImage: "scope")
                .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                .help("MITRE ATT&CK technique")
        }
    }
}
