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
    /// The window's own colour: where you are.
    var tint: Color = .accentColor

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.element.id) { i, step in
                if i > 0 {
                    // Filled up to where you are: the way travelled.
                    Capsule().fill(steps[i - 1].state == .done ? AnyShapeStyle(Color.green.opacity(0.7)) : AnyShapeStyle(.quaternary))
                        .frame(width: 28, height: 2).padding(.horizontal, DS.Space.s).accessibilityHidden(true)
                }
                let here = [.working, .current].contains(step.state)
                HStack(spacing: 7) {
                    Dot(step: step, number: i + 1, tint: tint)
                    Text(step.title).lineLimit(1).fixedSize()
                        .fontWeight(here ? .semibold : .regular)
                        .foregroundStyle(here || step.state == .done ? .primary : .secondary)
                }
                .font(.callout)
                .padding(.leading, 4).padding(.trailing, here ? 12 : 4).padding(.vertical, 4)
                .background { if here { Capsule().fill(tint.opacity(0.16)) } }
                .help(step.help)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Step \(i + 1) of \(steps.count), \(step.title)")
                .accessibilityValue(step.word)
            }
        }
    }

    /// A numbered circle: filled in the window's colour where you are, a green tick when done, a ring while it waits.
    private struct Dot: View {
        let step: Step
        let number: Int
        let tint: Color
        var body: some View {
            ZStack {
                switch step.state {
                case .current:
                    Circle().fill(tint.gradient)
                    Text("\(number)").font(.caption.weight(.bold)).foregroundStyle(.white)
                case .working:
                    Circle().strokeBorder(tint, lineWidth: 2)
                    ProgressView().controlSize(.mini)
                case .done:
                    Circle().fill(Color.green.gradient)
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                case .failed:
                    Circle().fill(DS.attention.gradient)
                    Image(systemName: "exclamationmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                case .skipped:
                    Circle().strokeBorder(.quaternary, lineWidth: 1.5)
                    Image(systemName: "minus").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                case .waiting:
                    Circle().strokeBorder(.tertiary, lineWidth: 1.5)
                    Text("\(number)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 22, height: 22)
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
