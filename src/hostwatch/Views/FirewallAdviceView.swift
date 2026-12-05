import SwiftUI

/// Claude's advice in a connection question's judgement pane, which it washes in the verdict's colour: the answer it
/// suggests as the headline, why under it, the program and the destination as rows, the risks as chips, and what the
/// on-device AI thought as the last line. Two AI boxes one under the other said the same thing twice and grew the card
/// past the screen. Until Claude answers in its shape the on-device view stays as it was, above the progress.
struct FirewallAdviceView: View {
    @ObservedObject var analysis: AIAnalysis
    var local: LocalVerdict? = nil
    var limit: String? = nil
    var why: LiveAICheck.AIWhy? = nil

    var body: some View {
        let text = Self.body(of: analysis.answer)
        let advice = ClaudeAdvice.parse(text)
        VStack(alignment: .leading, spacing: 12) {
            switch analysis.state {
            // Only once the answer has its shape: before that, "Asking Claude…" and the words as they come.
            case .asking where advice.hasShape, .done where advice.hasShape:
                card(advice)
            default:
                if let local { AIConclusion(verdict: local, limit: limit, why: why) }
                waiting(text)
            }
        }
    }

    // MARK: Before the answer

    @ViewBuilder private func waiting(_ text: String) -> some View {
        Group {
            switch analysis.state {
            case .gathering, .ready:
                ProgressView("Collecting evidence…").controlSize(.small).frame(maxWidth: .infinity, alignment: .leading)
            case .failed(let why):
                Text(why).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            case .asking, .done:
                if text.isEmpty {
                    ProgressView("Asking Claude…").controlSize(.small).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    // Not in the shape Claude was asked for: its words as they came.
                    Text(Self.rendered(text)).font(.callout).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    // MARK: The answer

    private func card(_ advice: ClaudeAdvice) -> some View {
        let tint = analysis.verdict?.color ?? .secondary
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("✱").font(.title3.weight(.bold)).foregroundStyle(Color.claude).accessibilityHidden(true)
                Text(advice.suggests.map { "Claude suggests \($0.rawValue)" } ?? "Claude")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(analysis.verdict == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(tint))
            }
            if let verdict = analysis.verdict {
                // The status labels' style: coloured words and icon on a light tint, not white on a bright fill.
                Label(verdict.rawValue.capitalized + (analysis.aiRisk.map { " · risk \($0)" } ?? ""),
                      systemImage: Self.symbol(verdict))
                    .font(.caption.weight(.semibold)).foregroundStyle(tint)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(tint.opacity(0.18)))
            }
            if !advice.why.isEmpty {
                Text(Self.rendered(advice.why)).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if !advice.program.isEmpty || !advice.destination.isEmpty || !advice.risks.isEmpty {
                Divider()
            }
            if !advice.program.isEmpty { row("terminal", "Program", advice.program) }
            if !advice.destination.isEmpty { row("globe", "Destination", advice.destination) }
            if !advice.risks.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "exclamationmark.shield").frame(width: 18).foregroundStyle(.secondary)
                        .accessibilityLabel("Risks")
                    FlowLayout(spacing: 6) {
                        ForEach(advice.risks, id: \.self) { risk in
                            Text(risk).font(.caption.weight(.medium)).foregroundStyle(tint)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(tint.opacity(0.14)))
                        }
                    }
                }
            }
            if let line = Self.onDevice(local, claude: analysis.verdict) {
                Label(line, systemImage: "sparkles").font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let limit {
                Label("Yours to decide: \(limit).", systemImage: "hand.raised").font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .preference(key: QuestionTint.self, value: analysis.verdict?.color)    // the pane it sits on is its card
    }

    private func row(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(.secondary).accessibilityHidden(true)
            Text("\(Text(title).font(.callout.weight(.semibold)))  \(Text(Self.rendered(text)).font(.callout))")
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Words

    /// "On-device AI also thought it suspicious (medium confidence)": the fast check, now one line under Claude.
    nonisolated static func onDevice(_ local: LocalVerdict?, claude: Verdict?) -> String? {
        guard let local else { return nil }
        let confidence = "(\(local.confidence.rawValue) confidence)"
        if local.verdict == .unknown { return "On-device AI wasn't sure \(confidence)" }
        let also = local.verdict == claude ? "also " : ""
        return "On-device AI \(also)thought it \(local.verdict.rawValue.lowercased()) \(confidence)"
    }

    /// The answer without its VERDICT / RISK / CONFIDENCE lines (shown as the badge).
    nonisolated static func body(of answer: String) -> String {
        answer.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { let u = $0.uppercased().replacingOccurrences(of: "*", with: ""); return !u.hasPrefix("VERDICT:") && !u.hasPrefix("RISK:") && !u.hasPrefix("CONFIDENCE:") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func rendered(_ markdown: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown)
    }

    static func symbol(_ v: Verdict) -> String {
        switch v {
        case .safe: "checkmark.shield"
        case .suspicious: "exclamationmark.triangle"
        case .dangerous: "xmark.octagon"
        case .unknown: "questionmark.circle"
        }
    }
}
