import SwiftUI

/// The steps of something that runs one after another, side by side: what is done, what works now, what waits. For a few
/// steps with short names, where a person should know before they start what will happen (DESIGN.md §11).
struct StepStrip: View {
    struct Step: Identifiable, Equatable {
        enum State: Equatable { case waiting, current, working, done, failed, skipped }
        let title: String
        let symbol: String
        var state = State.waiting
        var help = ""
        var id: String { title }

        var word: String {
            switch state {
            case .waiting: "Waiting"
            case .current: "You are here"
            case .working: "Working"
            case .done: "Done"
            case .failed: "Stopped here"
            case .skipped: "Skipped"
            }
        }
    }
    let steps: [Step]

    var body: some View {
        HStack(spacing: DS.Space.s) {
            ForEach(Array(steps.enumerated()), id: \.element.id) { i, step in
                if i > 0 { Rectangle().fill(.quaternary).frame(width: 18, height: 1).accessibilityHidden(true) }
                HStack(spacing: 5) {
                    Mark(step: step).frame(width: 16, height: 16)
                    Text(step.title).lineLimit(1).fixedSize()
                }
                .font(.callout)
                .foregroundStyle([.working, .current].contains(step.state) ? .primary : .secondary)
                .help(step.help)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Step \(i + 1) of \(steps.count), \(step.title)")
                .accessibilityValue(step.word)
            }
        }
    }

    /// How a step looks by itself, for a list of them too.
    struct Mark: View {
        let step: Step
        var body: some View {
        switch step.state {
        case .working: ProgressView().controlSize(.mini)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DS.attention)
        case .skipped: Image(systemName: "minus.circle")
        case .waiting: Image(systemName: step.symbol)
        case .current: Image(systemName: step.symbol).foregroundStyle(.tint)
        }
        }
    }
}
