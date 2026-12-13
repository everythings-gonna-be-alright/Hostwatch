import SwiftUI

/// What a lookup found, to work with: filter it, open a row where it lives, ask about one. Hostwatch draws it from
/// its own records (AssistantResult), the model only says which one matters.
struct AssistantResultView: View {
    let result: AssistantResult
    /// The assistant is answering: a question about a row waits.
    let busy: Bool
    let open: (AssistantTarget) -> Void
    let ask: (AssistantResult.Row) -> Void
    /// Puts a card to quit this process under the answer.
    var quit: ((Int) -> Void)?
    /// Draws the same chart for another stretch of time ("6h"). `loading`: that is being read.
    var range: ((String) -> Void)?
    var loading = false
    @StateObject private var state = AssistantResultState()

    static let first = 5

    var body: some View {
        let groups = result.groups
        let found = result.rows(group: state.group, text: state.text)
        VStack(alignment: .leading, spacing: DS.Space.s) {
            header
            if let map = result.map { ProcessMapView(map: map) } else if !result.figures.isEmpty { figures }
            if let chart = result.chart { UsageCard(usage: chart, loading: loading, range: range) }
            if result.usage.count > 1 { AssistantUsageChart(points: result.usage) }
            if !groups.isEmpty { groupChips(groups) }
            if result.rows.count > 8 {
                TextField("Filter", text: $state.text, prompt: Text("Filter")).textFieldStyle(.roundedBorder).controlSize(.small)
            }
            if !result.rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(state.all ? found : Array(found.prefix(Self.first))) { row in
                        AssistantResultRow(row: row, busy: busy, open: open, ask: ask, quit: quit, shown: state.shown.contains(row.id)) {
                            withAnimation(.snappy(duration: 0.2)) { if state.shown.contains(row.id) { state.shown.remove(row.id) } else { state.shown.insert(row.id) } }
                        }
                    }
                }
                if found.isEmpty { Text("Nothing matches.").font(.caption).foregroundStyle(.secondary) }
            }
            if found.count > Self.first {
                Button(state.all ? "Show Fewer" : "Show All \(found.count)") { withAnimation(.snappy(duration: 0.2)) { state.all.toggle() } }
                    .buttonStyle(.glass).controlSize(.small)
            }
            if let total = result.total {
                Text("The first \(result.rows.count) of \(total).").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(DS.Space.m)
        .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(result.title)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
            Text(result.title).font(.headline).lineLimit(2)
            if result.rows.count > 1 { Text("\(result.rows.count)").font(.callout).monospacedDigit().foregroundStyle(.secondary) }
            Spacer(minLength: 0)
            if let page = result.page {
                if case .highlight = page {
                    // Said in words: lighting these up on their page is something the chat can do, not a mystery icon.
                    Button { open(page) } label: { Label("Highlight", systemImage: HighlightLine.symbol) }
                        .buttonStyle(CapsuleActionStyle()).controlSize(.small).fixedSize()
                        .help("Open the page and light these up on it")
                } else {
                    Button { open(page) } label: { Image(systemName: "arrow.up.forward.app") }
                        .buttonStyle(.borderless).help("Show this on its page").accessibilityLabel("Show this on its page")
                }
            }
        }
    }

    private var figures: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: DS.Space.s)], alignment: .leading, spacing: DS.Space.s) {
            ForEach(result.figures) { f in
                let card = VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        if let symbol = f.tone.symbol { Image(systemName: symbol).font(DS.Face.mark).foregroundStyle(f.tone.color) }
                        Text(f.value).font(.system(.title3, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    }
                    Text(f.label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(DS.Space.s)
                .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous))
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
                if let target = f.target {
                    Button { open(target) } label: { card }.buttonStyle(.plain).help("Open \(f.label.lowercased())")
                } else {
                    card
                }
            }
        }
    }

    private func groupChips(_ groups: [(name: String, count: Int)]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: DS.Space.xs) {
                ForEach(groups, id: \.name) { g in
                    let on = state.group == g.name
                    Button { state.group = on ? "" : g.name } label: {
                        Text("\(g.name) \(g.count)").font(.caption).monospacedDigit()
                            .padding(.horizontal, DS.Space.s).padding(.vertical, 3)
                            .background(on ? DS.selectionFill : DS.insetFill, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .help(on ? "Show all" : "Show only these")
                }
            }
        }
        .scrollIndicators(.never)
    }
}

/// What is filtered and unfolded (no @State macro with the command line tools).
@MainActor final class AssistantResultState: ObservableObject {
    @Published var group = ""
    @Published var text = ""
    @Published var all = false
    @Published var memory = false
    /// Rows opened to show their details.
    @Published var shown: Set<Int> = []
}

private extension AssistantResult.Tone {
    var color: Color {
        switch self {
        case .danger: .red
        case .attention: .orange
        case .good: .green
        case .quiet: .secondary
        }
    }
    /// Never colour alone (DESIGN.md §2).
    var symbol: String? {
        switch self {
        case .danger: "xmark.octagon.fill"
        case .attention: "exclamationmark.triangle.fill"
        case .good: "checkmark.circle.fill"
        case .quiet: nil
        }
    }
}

private struct AssistantResultRow: View {
    let row: AssistantResult.Row
    let busy: Bool
    let open: (AssistantTarget) -> Void
    let ask: (AssistantResult.Row) -> Void
    let quit: ((Int) -> Void)?
    let shown: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            line
            if shown { details.transition(.opacity) }
        }
    }

    private var details: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: DS.Space.m, verticalSpacing: DS.Space.xs) {
            ForEach(Array(row.facts.enumerated()), id: \.offset) { _, fact in
                GridRow {
                    Text(fact.label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    Text(fact.value).font(fact.data ? DS.Face.data : .callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(.callout)
        .padding(.leading, 24).padding(.bottom, DS.Space.s)
    }

    private var line: some View {
        HStack(spacing: DS.Space.s) {
            Button { if let t = row.target { open(t) } } label: {
                HStack(spacing: DS.Space.s) {
                    Image(systemName: row.symbol).font(.caption).foregroundStyle(.secondary).frame(width: 16)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: DS.Space.xs) {
                            Text(row.title).lineLimit(1).truncationMode(.middle)
                            if let b = row.badge {
                                HStack(spacing: 3) {
                                    if let symbol = b.tone.symbol { Image(systemName: symbol).font(DS.Face.mark).foregroundStyle(b.tone.color) }
                                    Text(b.text)
                                }
                                .font(.caption2).foregroundStyle(.secondary).fixedSize()
                            }
                        }
                        Text(row.detail).font(DS.Face.data).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                    Text(row.date.map(Self.when) ?? row.figure).font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                }
                .padding(.vertical, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(row.target == nil)
            .help(row.detail)
            .accessibilityLabel("\(row.title), \(row.badge.map { $0.text + ", " } ?? "")\(row.detail)")
            if !row.facts.isEmpty {
                Button(action: toggle) { Image(systemName: shown ? "info.circle.fill" : "info.circle").font(.caption) }
                    .buttonStyle(.borderless)
                    .help(shown ? "Hide the details" : "Show the details").accessibilityLabel(shown ? "Hide details of \(row.title)" : "Show details of \(row.title)")
            }
            Button { ask(row) } label: { Image(systemName: "sparkles").font(.caption) }
                .buttonStyle(.borderless).disabled(busy)
                .help("Ask about this").accessibilityLabel("Ask about \(row.title)")
            if let pid = row.live, let quit {
                Button { quit(pid) } label: { Image(systemName: "xmark.circle").font(.caption) }
                    .buttonStyle(.borderless).disabled(busy)
                    .help("Quit… You confirm first.").accessibilityLabel("Quit \(row.title)")
            }
        }
        .contextMenu {
            if let t = row.target { Button("Open") { open(t) } }
            if !row.facts.isEmpty { Button(shown ? "Hide Details" : "Show Details", action: toggle) }
            Button("Ask About This") { ask(row) }.disabled(busy)
            if let pid = row.live, let quit { Button("Quit…") { quit(pid) }.disabled(busy) }
            Divider()
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(([row.title, row.detail] + row.facts.map { "\($0.label): \($0.value)" }).joined(separator: "\n"), forType: .string)
            }
        }
    }

    /// Today by the time, other days by the date.
    private static func when(_ d: Date) -> String {
        Calendar.current.isDateInToday(d) ? d.formatted(date: .omitted, time: .shortened) : d.formatted(.dateTime.month(.abbreviated).day())
    }
}

/// A process's CPU or memory over its life: the same chart and readout as a group's, with one line.
private struct AssistantUsageChart: View {
    let points: [AssistantResult.Point]
    @StateObject private var state = AssistantResultState()
    @StateObject private var hover = ChartHover()
    @StateObject private var cache = ResourceChartsCache()

    private static let cores = ProcessInfo.processInfo.activeProcessorCount

    private func model(memory: Bool, version: Int) -> ResourceCardModel {
        let first = points.first?.date ?? Date(), last = points.last?.date ?? first
        let steps = zip(points, points.dropFirst()).map { $1.date.timeIntervalSince($0.date) }.sorted()
        let line = ResourceLine(name: memory ? "Memory" : "CPU", color: memory ? ResourcePalette.memory : ResourcePalette.cpu,
                                points: points.map { ResourcePoint(date: $0.date, series: "", value: memory ? $0.memory : $0.cpu) })
        return ResourceCardModel(title: line.name, symbol: "chart.xyaxis.line", tint: line.color, lines: [line],
                                 scale: { peak, _ in memory ? AssistantResult.Usage.niceBytes(peak) : AssistantResult.Usage.nicePercent(peak) },
                                 format: { memory ? ResourceCharts.bytes($0) : "\(Int($0.rounded()))%" }, detail: "", interval: 0,
                                 cadence: max(steps.isEmpty ? 60 : steps[steps.count / 2], 60), empty: "", full: memory ? [] : AssistantResult.Usage.full(Self.cores),
                                 percent: !memory, window: last.timeIntervalSince(first), version: version)
    }

    var body: some View {
        let models = cache.models(key: "\(points.count)|\(points.last?.date.timeIntervalSince1970 ?? 0)") { v in
            [model(memory: false, version: v * 2), model(memory: true, version: v * 2 + 1)]
        }
        let m = models[state.memory ? 1 : 0], top = max(m.scale(m.stackPeak, false), 0.001)
        let start = points.first?.date ?? Date(), end = points.last?.date ?? start, span = max(end.timeIntervalSince(start), 1)
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            Picker("Show", selection: $state.memory) { Text("CPU").tag(false); Text("Memory").tag(true) }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
            ResourcePlot(model: m, lines: m.lines, stacked: false, top: top, start: start, end: end, window: span, focused: m.title, hover: hover)
                .equatable()
                .modifier(ChartReadout(model: m, lines: m.lines, top: top, from: start, span: span,
                                       reading: m.reading(hover.selected, level: hover.level, lines: m.lines, top: top), hover: hover))
                .frame(height: 120)
                .accessibilityElement()
                .accessibilityLabel("\(m.title) over time")
                .accessibilityValue("Peak \(m.format(m.stackPeak))")
        }
    }
}
