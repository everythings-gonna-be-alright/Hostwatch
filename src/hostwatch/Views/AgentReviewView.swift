import AppKit
import SwiftUI

/// Ask AI about a coding-agent session: what it did in figures, what Hostwatch found worth a look, the AI's verdict on
/// the whole session, and the evidence it reads. The same design as a process's, a story's and a domain's window.
struct AgentReviewView: View {
    @ObservedObject var review: AgentReview
    @ObservedObject var analysis: AIAnalysis
    var scrollable = true

    private var s: AgentSession { review.session }

    var body: some View {
        Group {
            if scrollable { ScrollView { content } } else { content }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { AIAskBar(analysis: analysis) }
        .background {
            SoftBackdrop(colors: [EventKind.exec.color.opacity(0.14),
                                  (analysis.verdict?.color ?? (review.findings.isEmpty ? Color.indigo : DS.attention)).opacity(0.12),
                                  Color.indigo.opacity(0.08)])
                .animation(.easeInOut(duration: 0.6), value: analysis.verdict)
        }
        .frame(minWidth: 640, minHeight: 600)
    }

    private var content: some View {
        // One container for all the cards' glass: drawn apart, each was blurred again on every frame (DESIGN.md).
        GlassEffectContainer(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                header
                AIVerdictCard(analysis: analysis, question: "Did this agent do anything risky?",
                              reads: "every command, file and connection of the session")
                didCard
                if !review.findings.isEmpty { findingsCard }
                AIEvidenceSection(analysis: analysis)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                // The maker's mark at the size of the words beside it: a large tile outweighed the topic.
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                    AgentBadge(agent: s.agent, size: 18).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                    Text(s.topic).font(.title2.weight(.semibold)).lineLimit(2)
                }
                Text(facts).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                FlowLayout(spacing: 6) {
                    Chip(text: s.isLive ? "Live" : "Ended", symbol: s.isLive ? "circle.fill" : "stop.circle", color: .secondary)
                    if !review.findings.isEmpty {
                        Chip(text: "\(review.findings.count) worth a look", symbol: "exclamationmark.triangle.fill", color: .orange)
                    }
                    if review.writesOutside > 0 {
                        Chip(text: "Wrote outside the project", symbol: "folder.badge.questionmark", color: .orange)
                    }
                    if s.newPatterns > 0 { Chip(text: "\(s.newPatterns) new patterns", symbol: "sparkle", color: .yellow) }
                }
            }
        }
    }

    private var facts: String {
        var parts = [s.agent.title]
        if !s.project.isEmpty { parts.append(s.project) }
        if !s.branch.isEmpty { parts.append(s.branch) }
        parts.append("started \(s.started.formatted(date: .abbreviated, time: .shortened))")
        return parts.joined(separator: " · ")
    }

    private var didCard: some View {
        Card(title: "What it did", symbol: "sparkles") {
            Row("Folder") { Mono(s.cwd.isEmpty ? "Unknown" : AgentActivity.shortPath(s.cwd)) }
            Row("Commands") { Text(s.launches.formatted()) }
            Row("File opens") { Text(s.files.formatted()) }
            Row("Connections") {
                Text(s.connections.formatted() + (s.destinations.isEmpty ? "" : " to " + s.destinations.sorted().prefix(5).joined(separator: ", ")
                     + (s.destinations.count > 5 ? " and \(s.destinations.count - 5) more" : "")))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Row("Processes") { Text(s.pids.count.formatted()) }
        }
    }

    private var findingsCard: some View {
        Card(title: "Worth a look", symbol: "exclamationmark.triangle") {
            // Plain tiles on the card's glass, like the domain window's connections.
            VStack(spacing: 4) {
                ForEach(Array(review.findings.prefix(12).enumerated()), id: \.offset) { _, f in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").font(DS.Face.mark).foregroundStyle(DS.attention)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.reason.prefix(1).uppercased() + f.reason.dropFirst()).font(.callout)
                            Text(f.what).font(DS.Face.data).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                        }
                        Spacer(minLength: 8)
                        if f.count > 1 { Text("×\(f.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
                    .accessibilityElement(children: .combine)
                }
            }
            if review.findings.count > 12 {
                Text("\(review.findings.count - 12) more in the evidence below").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
