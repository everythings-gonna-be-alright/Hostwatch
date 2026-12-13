import AppKit
import SwiftUI

/// Protection ▸ Decision Log: every decision you made, newest first, with its time. Answers to questions, patterns
/// you marked, rules and modes you changed.
struct DecisionLogPage: View {
    let log: DecisionLog          // not observed: followed only on screen (`followsWhileShown`)
    /// Opens Patterns showing this pattern.
    var showPattern: ((String) -> Void)? = nil
    /// Patterns ▸ Decided Patterns: where every pattern stands now, whoever decided it.
    var openDecided: (() -> Void)? = nil
    @StateObject private var view = DecisionLogFilter()
    @StateObject private var pulse = Pulse()

    var body: some View {
        let _ = pulse.beat
        return shownBody.followsWhileShown(pulse, [log.objectWillChange])
    }

    @ViewBuilder private var shownBody: some View {
        let (shown, matching) = view.lines(log.decisions)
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
                        ForEach(shown) { line in
                            if let day = line.day {
                                Text(day)
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                                    .padding(.top, line.id == shown.first?.id ? DS.Space.m : DS.Space.l).padding(.bottom, DS.Space.xs)
                            } else {
                                Divider()
                            }
                            let id = line.decision.id
                            DecisionRow(decision: line.decision, time: line.time, open: view.open.contains(id), showPattern: showPattern) {
                                withAnimation(.snappy(duration: 0.2)) {
                                    if view.open.contains(id) { view.open.remove(id) } else { view.open.insert(id) }
                                }
                            }
                            .equatable()
                        }
                    }
                    .padding(.bottom, DS.Space.s)
                }
                if matching > view.limit {
                    Button("Show \(min(DecisionLogFilter.page, matching - view.limit)) More") { view.limit += DecisionLogFilter.page }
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

    /// All rows were built at once (the list sits in the page's scroll view, not lazily in its own): a hundred
    /// costs a third of three hundred.
    static let page = 100
    @Published var search = "" { didSet { limit = Self.page } }
    @Published var show = Show.all { didSet { limit = Self.page } }
    @Published var limit = page
    /// The rows opened to show their details.
    @Published var open: Set<UUID> = []

    /// A shown decision, with what its row needs worked out once: the day heading above it, its time.
    struct Line: Identifiable {
        let decision: LoggedDecision
        let day: String?
        let time: String
        var id: UUID { decision.id }
    }

    /// The last answer, kept until the log, the search or the kind changes: the page redraws far more often
    /// (a row opened, the screen around it), and each time it filtered and formatted the whole log again.
    private var made: (key: Key, lines: [Line])?
    private struct Key: Equatable { let count: Int, newest: UUID?, needle: String, show: Show, limit: Int }
    /// Each decision's words in lower case, for the search: made once, not again for every key you type.
    private var words: [UUID: String] = [:]

    /// The matching decisions, and how many there are: only the first `limit` become rows.
    func lines(_ all: [LoggedDecision]) -> (rows: [Line], count: Int) {
        let needle = search.trimmingCharacters(in: .whitespaces).lowercased()
        let key = Key(count: all.count, newest: all.first?.id, needle: needle, show: show, limit: limit)
        if let made, made.key == key { return (made.lines, matched) }
        let shown = apply(all, needle: needle)
        let cal = Calendar.current
        var out: [Line] = []
        for (i, d) in shown.prefix(limit).enumerated() {
            let newDay = i == 0 || !cal.isDate(d.date, inSameDayAs: shown[i - 1].date)
            out.append(Line(decision: d, day: newDay ? DecisionLogPage.day(d.date) : nil, time: d.date.formatted(date: .omitted, time: .standard)))
        }
        (made, matched) = ((key, out), shown.count)
        return (out, shown.count)
    }
    private var matched = 0

    func apply(_ all: [LoggedDecision], needle: String? = nil) -> [LoggedDecision] {
        let needle = needle ?? search.trimmingCharacters(in: .whitespaces).lowercased()
        return all.filter { d in
            guard show.includes(d) else { return false }
            guard !needle.isEmpty else { return true }
            let text = words[d.id] ?? {
                let made = [d.subject, d.action, d.place, d.area.title, d.by?.title ?? ""].joined(separator: "\n").lowercased()
                words[d.id] = made
                return made
            }()
            return text.contains(needle)
        }
    }
}

private struct DecisionRow: View, @MainActor Equatable {
    let decision: LoggedDecision
    let time: String
    let open: Bool
    var showPattern: ((String) -> Void)?
    let toggle: () -> Void

    /// Opening one row redraws that row, not the hundred around it. The closures never change what is drawn.
    static func == (a: Self, b: Self) -> Bool { a.decision == b.decision && a.open == b.open && a.time == b.time }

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
                    Text(time)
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
