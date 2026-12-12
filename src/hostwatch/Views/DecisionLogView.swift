import AppKit
import SwiftUI

/// Protection ▸ Decision Log: every decision you made, newest first, with its time. Answers to questions, patterns
/// you marked, rules and modes you changed.
struct DecisionLogPage: View {
    @ObservedObject var log: DecisionLog
    /// Opens Patterns showing this pattern.
    var showPattern: ((String) -> Void)? = nil
    /// Patterns ▸ Decided Patterns: where every pattern stands now, whoever decided it.
    var openDecided: (() -> Void)? = nil
    @StateObject private var view = DecisionLogFilter()

    var body: some View {
        let shown = view.apply(log.decisions)
        GlassSection(symbol: "clock.arrow.circlepath", tint: .blue, title: "Decision Log",
                     subtitle: "\(log.decisions.count.formatted()) decision\(log.decisions.count == 1 ? "" : "s") · newest first") {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
                Text("Every answer you gave, every pattern you marked, every rule and mode you changed, with its time. An "
                     + "answer's own effects (the pattern it marks, the rule it adds) are part of it, not listed again. What "
                     + "was decided without you, let through by the AI or left unanswered, is here too and says so. Where "
                     + "each pattern stands now, whoever decided it, is in Decided Patterns.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let openDecided {
                    Button { openDecided() } label: { Label("Decided Patterns", systemImage: "person.crop.circle.badge.checkmark") }
                        .buttonStyle(.glass).controlSize(.small)
                        .help("Open Patterns ▸ Decided Patterns: where every pattern stands now")
                }
            }
            HStack(spacing: DS.Space.m) {
                TextField("Search", text: $view.search, prompt: Text("Program, destination, file or rule"))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 320)
                Picker("Show", selection: $view.show) {
                    ForEach(DecisionLogFilter.Show.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .fixedSize()
                Spacer(minLength: 0)
            }
            if shown.isEmpty {
                Text(log.decisions.isEmpty ? "No decisions yet. Your answers, marks and rule changes show here from now on."
                     : "Nothing matches.")
                    .font(.callout).foregroundStyle(.tertiary)
            } else {
                InsetPanel {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(shown.prefix(view.limit).enumerated()), id: \.element.id) { i, d in
                            if i == 0 || !Calendar.current.isDate(d.date, inSameDayAs: shown[i - 1].date) {
                                Text(Self.day(d.date))
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                                    .padding(.top, i == 0 ? DS.Space.m : DS.Space.l).padding(.bottom, DS.Space.xs)
                            } else {
                                Divider()
                            }
                            DecisionRow(decision: d, open: view.open.contains(d.id), showPattern: showPattern) {
                                withAnimation(.snappy(duration: 0.2)) {
                                    if view.open.contains(d.id) { view.open.remove(d.id) } else { view.open.insert(d.id) }
                                }
                            }
                        }
                    }
                    .padding(.bottom, DS.Space.s)
                }
                if shown.count > view.limit {
                    Button("Show \(min(DecisionLogFilter.page, shown.count - view.limit)) More") { view.limit += DecisionLogFilter.page }
                        .buttonStyle(.glass).controlSize(.small)
                }
            }
        }
    }

    static func day(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(date: .complete, time: .omitted)
    }
}

/// What the page shows: a search and the kind of decision. Kept between visits to the page while the app runs.
@MainActor final class DecisionLogFilter: ObservableObject {
    enum Show: String, CaseIterable {
        case all = "All", answers = "Answers", patterns = "Patterns", rules = "Rules and Modes", withoutYou = "Without You"

        func includes(_ d: LoggedDecision) -> Bool {
            switch self {
            case .all: true
            case .answers: d.by == nil && [.connection, .launch, .file, .claudeCode].contains(d.area)
            case .patterns: d.area == .pattern
            case .rules: d.area == .rule || d.area == .mode
            case .withoutYou: d.by != nil
            }
        }
    }

    static let page = 300
    @Published var search = "" { didSet { limit = Self.page } }
    @Published var show = Show.all { didSet { limit = Self.page } }
    @Published var limit = page
    /// The rows opened to show their details.
    @Published var open: Set<UUID> = []

    func apply(_ all: [LoggedDecision]) -> [LoggedDecision] {
        let needle = search.trimmingCharacters(in: .whitespaces).lowercased()
        return all.filter { d in
            show.includes(d) && (needle.isEmpty || [d.subject, d.action, d.place, d.area.title, d.by?.title ?? ""]
                .contains { $0.lowercased().contains(needle) })
        }
    }
}

private struct DecisionRow: View {
    let decision: LoggedDecision
    let open: Bool
    var showPattern: ((String) -> Void)?
    let toggle: () -> Void

    private var symbol: String {
        if let by = decision.by {
            return switch by {
            case .ai: "sparkles"
            case .automatic: "gearshape.fill"
            case .noAnswer, .away: "clock.badge.exclamationmark"
            }
        }
        return switch decision.allow {
        case true?: "checkmark.circle.fill"
        case false?: "nosign"
        case nil: decision.area == .mode ? "slider.horizontal.3" : "pencil.circle"
        }
    }

    private var tint: Color {
        switch decision.allow {
        case true?: .green
        case false?: .red
        case nil: .secondary
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .accessibilityHidden(true)
                    Text(decision.date.formatted(date: .omitted, time: .standard))
                        .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 84, alignment: .leading)
                    Label {
                        Text(decision.action).font(.callout.weight(.semibold))
                    } icon: {
                        Image(systemName: symbol).foregroundStyle(tint)
                    }
                    .frame(width: 170, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(decision.subject)
                            .font(.system(size: 12, design: .monospaced))
                            .lineLimit(1).truncationMode(.middle)
                        Text(([decision.area.title, decision.by?.title, decision.place] as [String?]).compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(open ? "Hide the details" : "Show the details")
            .accessibilityElement(children: .combine)
            .accessibilityHint(open ? "Hides the details" : "Shows the details")
            if open { details.transition(.opacity) }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            let facts = decision.facts ?? []
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: DS.Space.m, verticalSpacing: DS.Space.xs) {
                GridRow {
                    Text("When").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    Text(decision.date.formatted(date: .complete, time: .standard))
                }
                GridRow {
                    Text("What").foregroundStyle(.secondary)
                    Text(decision.subject).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                    GridRow {
                        Text(fact.label).foregroundStyle(.secondary)
                        Text(fact.value)
                            .font(fact.data ? .system(size: 12, design: .monospaced) : .callout)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .font(.callout)
            if facts.isEmpty {
                Text("Decided before details were kept: only what the line says.")
                    .font(.caption).foregroundStyle(.tertiary)
            }
            if let key = decision.patternKey, let showPattern {
                Button("Show Pattern") { showPattern(key) }
                    .buttonStyle(.glass).controlSize(.small)
                    .help("Open this pattern in Patterns")
            }
        }
        .padding(.leading, 26)
        .padding(.bottom, DS.Space.m)
    }
}
