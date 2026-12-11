import SwiftUI

/// The use of an app or a group of programs over time, under an answer: CPU, memory or disk, stacked by program, with the
/// value under the pointer. The same chart, colours and legend as Running Now's, so it reads the same.
struct UsageCard: View {
    let usage: AssistantResult.Usage
    var loading = false
    var range: ((String) -> Void)?
    @StateObject private var state = UsageCardState()
    @StateObject private var hover = ChartHover()
    @StateObject private var cache = ResourceChartsCache()

    static let ranges: [(since: String, title: String, seconds: TimeInterval)] =
        [("1h", "Last Hour", 3_600), ("6h", "Last 6 Hours", 21_600), ("24h", "Last 24 Hours", 86_400), ("7d", "Last 7 Days", 604_800)]

    private var by: String { state.by ?? usage.by }

    var body: some View {
        let models = cache.models(key: key) { v in ["cpu", "memory", "disk"].enumerated().map { i, by in usage.model(by, version: v * 3 + i) } }
        let model = models[by == "memory" ? 1 : by == "disk" ? 2 : 0]
        let focused = model.lines.count > 1 ? state.only.flatMap { n in model.lines.first { $0.name == n } } : nil
        let lines = focused.map { [$0] } ?? model.lines
        let top = max(model.scale(focused?.peak ?? model.stackPeak, focused == nil), 0.001)
        let reading = model.reading(hover.selected, level: hover.level, lines: lines, top: top), moment = reading?.moment
        let totals = usage.times.map { t in lines.reduce(0) { $0 + $1.value(at: t) } }
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                Picker("Show", selection: Binding(get: { by }, set: { state.by = $0 })) {
                    Text("CPU").tag("cpu"); Text("Memory").tag("memory"); Text("Disk").tag("disk")
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer(minLength: 0)
                if loading { ProgressView().controlSize(.small).accessibilityLabel("Reading another range") }
                if range != nil { rangePicker }
            }
            .controlSize(.small)
            facts(model, totals, moment)
            plot(model, lines, focused, top, reading)
                .frame(height: 170)
                .opacity(loading ? 0.5 : 1)
                .accessibilityElement()
                .accessibilityLabel("\(model.title) over time, \(focused?.name ?? "all together")")
                .accessibilityValue("Average \(model.format(Self.average(totals))), highest \(model.format(totals.max() ?? 0))")
                .accessibilityChartDescriptor(UsageDescriptor(model: model, lines: lines, times: usage.times))
            if model.lines.count > 1 { legend(model, moment ?? usage.times.last, pointed: reading?.name) }
            Text(note(model)).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var key: String {
        "\(usage.since.timeIntervalSince1970)|\(usage.until.timeIntervalSince1970)|\(usage.times.count)|" + usage.lines.map(\.name).joined(separator: "|")
    }

    private static func average(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }

    private var rangePicker: some View {
        let span = usage.until.timeIntervalSince(usage.since)
        let now = Self.ranges.first { abs($0.seconds - span) < 60 && Date().timeIntervalSince(usage.until) < 6 * 3_600 }?.since ?? ""
        return Picker("Range", selection: Binding(get: { now }, set: { if !$0.isEmpty { range?($0) } })) {
            if now.isEmpty { Text("This Range").tag("") }
            ForEach(Self.ranges, id: \.since) { Text($0.title).tag($0.since) }
        }
        .pickerStyle(.menu).labelsHidden().fixedSize().disabled(loading)
        .help("Draw another stretch of time. No AI is asked.")
    }

    /// The moment under the pointer or the newest, then what describes the whole chart.
    private func facts(_ model: ResourceCardModel, _ totals: [Double], _ moment: Date?) -> some View {
        let i = moment.flatMap { usage.times.firstIndex(of: $0) } ?? totals.count - 1
        let top = totals.indices.max { totals[$0] < totals[$1] } ?? 0
        return HStack(alignment: .top, spacing: DS.Space.l) {
            fact(model.format(totals[i]), moment == nil && Date().timeIntervalSince(usage.times[i]) < 300 ? "Now" : when(usage.times[i]), large: true)
            fact(model.format(Self.average(totals)), "Average")
            fact(model.format(totals[top]), "Highest, \(when(usage.times[top]))")
            Spacer(minLength: 0)
        }
    }

    private func fact(_ value: String, _ label: String, large: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(.title3, design: .rounded).weight(large ? .semibold : .regular)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private func when(_ d: Date) -> String {
        Calendar.current.isDate(d, inSameDayAs: usage.until) ? d.formatted(date: .omitted, time: .shortened)
            : d.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }

    private func plot(_ model: ResourceCardModel, _ lines: [ResourceLine], _ focused: ResourceLine?, _ top: Double, _ reading: ChartReading?) -> some View {
        let span = max(usage.until.timeIntervalSince(usage.since), 1)
        return ResourcePlot(model: model, lines: lines, stacked: focused == nil, top: top, start: usage.since, end: usage.until, window: span,
                            focused: focused?.name, hover: hover)
            .equatable()
            .modifier(ChartReadout(model: model, lines: lines, top: top, from: usage.since, span: span, reading: reading, hover: hover))
    }

    /// Each program's colour, name and value at the moment shown. A click draws it alone.
    private func legend(_ model: ResourceCardModel, _ at: Date?, pointed: String?) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: DS.Space.s)], alignment: .leading, spacing: 2) {
            ForEach(model.lines, id: \.name) { line in
                let on = state.only == line.name
                Button { state.only = on ? nil : line.name } label: {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(line.color).frame(width: 9, height: 9)
                        Text(line.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text(model.format(at.map(line.value(at:)) ?? 0)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                    }
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(on || pointed == line.name ? DS.selectionFill : .clear, in: Capsule())
                    .contentShape(Capsule())
                    .opacity(state.only == nil || on ? 1 : 0.5)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .help((on ? "Show all together" : "Show only \(line.name)") + (line.peakAt.map { ". Peak \(model.format(line.peak)) at \(model.time($0))" } ?? ""))
            }
        }
        .font(.caption)
    }

    private func note(_ model: ResourceCardModel) -> String {
        let minutes = Int(usage.step / 60)
        return [by == "cpu" ? "100% is one core, \(usage.cores * 100)% is all \(usage.cores) of this Mac." : by == "memory" ? "Programs share memory, so the sum can be more than is used." : "Bytes written to disk.",
                minutes > 1 ? "Each point is the average of \(minutes) minutes." : nil,
                model.gaps.isEmpty ? nil : "Striped: nothing was recorded."].compactMap { $0 }.joined(separator: " ")
    }
}

/// What is chosen in the card (no @State macro with the command line tools).
@MainActor final class UsageCardState: ObservableObject {
    @Published var by: String?
    @Published var only: String?
}

extension AssistantResult.Usage {
    /// One measure, ready for the chart. A program keeps its colour in all three.
    @MainActor func model(_ by: String, version: Int) -> ResourceCardModel {
        let drawn = lines.enumerated().map { i, line in
            let values = by == "memory" ? line.memory : by == "disk" ? line.disk : line.cpu
            let color = line.name == ResourceSeries.other ? ResourcePalette.other : ResourcePalette.programs[i % ResourcePalette.programs.count]
            return ResourceLine(name: line.name, color: color, points: zip(times, values).map { ResourcePoint(date: $0, series: line.name, value: $1) })
        }
        let window = (times.last ?? until).timeIntervalSince(since)
        return ResourceCardModel(title: by == "memory" ? "Memory" : by == "disk" ? "Disk" : "CPU", symbol: "chart.xyaxis.line", tint: ResourcePalette.cpu, lines: drawn,
                                 scale: { peak, _ in by == "cpu" ? Self.nicePercent(peak) : Self.niceBytes(peak) },
                                 format: { by == "cpu" ? "\(Int($0.rounded()))%" : ResourceCharts.bytes($0) + (by == "disk" ? "/s" : "") },
                                 detail: "", interval: 0, cadence: step, empty: "", full: by == "cpu" ? Self.full(cores) : [], percent: by == "cpu", window: window, version: version)
    }

    /// Where one core and the whole Mac are.
    static func full(_ cores: Int) -> [ChartMark] {
        [ChartMark(value: 100, words: "one core")] + (cores > 1 ? [ChartMark(value: Double(cores) * 100, words: "all \(cores) cores")] : [])
    }

    /// The scale's top in percent of one core. From a quarter of a core on, 100% is always on the chart.
    static func nicePercent(_ peak: Double) -> Double {
        ResourceCardModel.nice(peak, steps: [1, 2, 5, 10, 25, 100, 200, 300, 400, 500, 600, 800, 1_000, 1_200, 1_600, 2_000, 2_400, 3_200, 6_400])
    }

    /// A round top in the units shown: 2 GB, not 1.86 GB.
    static func niceBytes(_ peak: Double) -> Double {
        guard peak > 1_024 else { return 1_024 }
        let unit = pow(1_024, floor(log(peak) / log(1_024)))
        return ResourceCardModel.nice(peak / unit, steps: [1, 2, 5, 10, 20, 50, 100, 200, 500, 1_024]) * unit
    }
}

/// The chart for VoiceOver's Audio Graphs.
private struct UsageDescriptor: AXChartDescriptorRepresentable {
    let model: ResourceCardModel
    let lines: [ResourceLine]
    let times: [Date]

    func makeChartDescriptor() -> AXChartDescriptor {
        let names = times.map { $0.formatted(date: .abbreviated, time: .shortened) }
        let format = model.format
        return AXChartDescriptor(
            title: "\(model.title) over time", summary: nil, xAxis: AXCategoricalDataAxisDescriptor(title: "Time", categoryOrder: names),
            yAxis: AXNumericDataAxisDescriptor(title: model.title, range: 0...max(model.stackPeak, 1), gridlinePositions: []) { format($0) },
            additionalAxes: [], series: lines.map { line in
                AXDataSeriesDescriptor(name: line.name, isContinuous: true, dataPoints: zip(names, line.points).map { AXDataPoint(x: $0, y: $1.value) })
            })
    }
}
