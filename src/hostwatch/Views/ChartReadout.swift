import SwiftUI

/// A line of a chart's scale. The ones that mean something ("one core", "all of it") are drawn stronger and say so.
struct ChartMark: Equatable {
    var value: Double
    var words = ""
}

/// What the pointer is on: a program at a moment, or all of them above the stack.
struct ChartReading: Equatable {
    var moment: Date
    var name: String?
    var value: Double
    var sent: Double
    var peak: Double
    var peakAt: Date?
    /// The pointer is below the zero line of a chart that has one.
    var below = false
}

extension ResourceCardModel {
    /// The scale's lines up to `top`: what means something, and round values where there is room between them.
    func marks(_ top: Double) -> [ChartMark] {
        if mirrored { return [ChartMark(value: -top), ChartMark(value: top)] }                 // half the height each way: no room for more
        let known = full.filter { $0.value <= top * 1.001 }
        let hundreds = percent && top > 100 && top <= 500
        let plain = hundreds ? stride(from: 100, through: top, by: 100).map { $0 } : [top / 2, top]
        return (known + plain.filter { v in !known.contains { abs($0.value - v) < top * 0.12 } }.map { ChartMark(value: $0) }).sorted { $0.value < $1.value }
    }

    /// The program whose band is at this height. The first line is drawn at the bottom of the stack.
    func line(at level: Double, _ moment: Date, in lines: [ResourceLine]) -> ResourceLine? {
        var sum = 0.0
        for l in lines {
            sum += level < 0 ? l.sentValue(at: moment) : l.value(at: moment)
            if abs(level) <= sum { return l }
        }
        return nil
    }

    /// `level`: the pointer's height in the chart, from -1 to 1 of its top.
    func reading(_ selected: Date?, level: Double?, lines: [ResourceLine], top: Double) -> ChartReading? {
        guard let moment = selected.flatMap(nearestDate) else { return nil }
        let below = mirrored && (level ?? 0) < 0
        if let l = lines.count == 1 ? lines[0] : level.flatMap({ line(at: $0 * top, moment, in: lines) }) {
            return ChartReading(moment: moment, name: l.name, value: l.value(at: moment), sent: l.sentValue(at: moment),
                                peak: below ? l.sentPeak : l.peak, peakAt: below ? l.sentPeakAt : l.peakAt, below: below)
        }
        return ChartReading(moment: moment, name: nil, value: lines.reduce(0) { $0 + $1.value(at: moment) }, sent: lines.reduce(0) { $0 + $1.sentValue(at: moment) },
                            peak: below ? stackSentPeak : stackPeak, peakAt: below ? stackSentPeakAt : stackPeakAt, below: below)
    }
}

/// Over a resource chart: its scale in words, where 100% is, the highest point, and under the pointer the program with
/// its value then and its peak. Drawn here, not in the chart: moving the pointer never lays out its marks again.
struct ChartReadout: ViewModifier {
    let model: ResourceCardModel
    let lines: [ResourceLine]
    let top: Double
    /// The visible stretch of time.
    let from: Date
    let span: TimeInterval
    let reading: ChartReading?
    let hover: ChartHover
    /// The peak in words above the chart. Off where the card already says it.
    var peakWords = true

    static let width: CGFloat = 200
    /// The scale's column at the right: its labels never cover the data.
    static let gutter: CGFloat = 60

    func body(content: Content) -> some View {
        // The peak's words sit above the chart, never on its lines. Always there, so the chart never moves.
        VStack(alignment: .leading, spacing: 3) {
            if peakWords { peakLine }
            HStack(spacing: 6) {
                plotted(content)
                labels
            }
        }
    }

    private var peakValue: (value: Double, at: Date?) {
        let alone = lines.count == 1 ? lines[0] : nil
        return (alone?.peak ?? model.stackPeak, alone?.peakAt ?? model.stackPeakAt)
    }

    private var peakLine: some View {
        let (value, at) = peakValue
        return HStack(spacing: 4) {
            Circle().strokeBorder(Color.primary, lineWidth: 1.5).frame(width: 7, height: 7)
            Text("Peak \(model.format(value))" + (at.map { " at \(model.time($0))" } ?? ""))
        }
        .font(.caption2.weight(.medium)).monospacedDigit().lineLimit(1)
        .frame(maxWidth: .infinity, minHeight: 14, alignment: .trailing)
        .opacity(value > 0 ? 1 : 0)
        .accessibilityHidden(value <= 0)
    }

    private func plotted(_ content: Content) -> some View {
        content
            .overlay {
                GeometryReader { geo in
                    let height = geo.size.height - ResourcePlot.axisHeight
                    let zero = model.mirrored ? height / 2 : height
                    let x = { (d: Date) in CGFloat(d.timeIntervalSince(from) / max(span, 1)) * geo.size.width }
                    let y = { (v: Double) in zero - CGFloat(v / top) * zero }
                    ZStack(alignment: .topLeading) {
                        scale(geo.size.width, zero, y)
                        if let reading { pointer(reading, x(reading.moment), y, geo.size, height) } else { peak(x, y, geo.size.width) }
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { hover.height = $0 }
            .onContinuousHover { phase in
                guard case .active(let p) = phase else { return hover.set(nil) }
                let height = hover.height - ResourcePlot.axisHeight, zero = model.mirrored ? height / 2 : height
                hover.set(zero > 0 && p.y <= height ? Double((zero - p.y) / zero) : nil)
            }
    }

    /// The scale's lines across the chart: thin and dashed, what means something ("all 11 cores") a little stronger.
    private func scale(_ width: CGFloat, _ zero: CGFloat, _ y: @escaping (Double) -> CGFloat) -> some View {
        ForEach(model.marks(top), id: \.value) { m in
            Path { $0.move(to: .zero); $0.addLine(to: CGPoint(x: width, y: 0)) }
                .stroke(Color.primary.opacity(m.words.isEmpty ? 0.16 : 0.38), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .frame(width: width, height: 1)
                .offset(y: y(m.value))
        }
    }

    /// The scale in words, beside the chart, each at its line's height. Received is above a mirrored chart's middle.
    private var labels: some View {
        GeometryReader { geo in
            let height = geo.size.height - ResourcePlot.axisHeight
            let zero = model.mirrored ? height / 2 : height
            ForEach(model.marks(top), id: \.value) { m in
                let at = zero - CGFloat(m.value / top) * zero
                let arrow = model.mirrored ? (m.value < 0 ? "↑ " : "↓ ") : ""
                VStack(alignment: .leading, spacing: 0) {
                    Text(arrow + model.format(abs(m.value))).font(.caption2.weight(m.words.isEmpty ? .regular : .semibold))
                        .foregroundStyle(m.words.isEmpty ? .secondary : .primary)
                    if !m.words.isEmpty { Text(m.words).font(.caption2).foregroundStyle(.secondary) }
                }
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                .frame(width: Self.gutter, height: m.words.isEmpty ? 14 : 28, alignment: .leading)
                // Centred on its line, kept inside the chart's height.
                .position(x: Self.gutter / 2, y: min(max(at, m.words.isEmpty ? 7 : 14), height - (m.words.isEmpty ? 7 : 14)))
            }
        }
        .frame(width: Self.gutter)
        .accessibilityHidden(true)
    }

    /// The highest point, a ring while the pointer is elsewhere. Its words are in the line above the chart.
    @ViewBuilder private func peak(_ x: (Date) -> CGFloat, _ y: (Double) -> CGFloat, _ width: CGFloat) -> some View {
        let (value, when) = peakValue
        let at = when.map(x) ?? -1
        if value > 0, at >= 0, at <= width {
            Circle().strokeBorder(Color.primary, lineWidth: 1.5).background(Circle().fill(.background)).frame(width: 7, height: 7)
                .offset(x: at - 3.5, y: y(value) - 3.5)
        }
    }

    @ViewBuilder private func pointer(_ r: ChartReading, _ x: CGFloat, _ y: (Double) -> CGFloat, _ size: CGSize, _ height: CGFloat) -> some View {
        let line = lines.first { $0.name == r.name }
        Rectangle().fill(Color.primary.opacity(0.35)).frame(width: 1, height: height).offset(x: x)
        if let line, lines.count == 1 {
            Circle().fill(line.color).frame(width: 7, height: 7).offset(x: x - 3.5, y: y(r.value) - 3.5)
            if model.mirrored { Circle().fill(line.color).frame(width: 7, height: 7).offset(x: x - 3.5, y: y(-r.sent) - 3.5) }
        }
        VStack(alignment: .leading, spacing: 2) {
            Text(model.time(r.moment)).foregroundStyle(.secondary)
            HStack(spacing: 5) {
                if let line { RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(line.color).frame(width: 9, height: 9) }
                Text(r.name ?? "All together").lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                Text(model.format(r.below ? r.sent : r.value) + (model.mirrored ? r.below ? " ↑" : " ↓" : "")).monospacedDigit().lineLimit(1).fixedSize()
            }
            .font(.caption.weight(.semibold))
            if let at = r.peakAt {
                Text("Peak \(model.format(r.peak)) at \(model.time(at))")
            }
        }
        .font(.caption2).monospacedDigit().lineLimit(1)
        .padding(.horizontal, DS.Space.s).padding(.vertical, 5)
        .frame(width: Self.width)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        .offset(x: min(max(x > size.width / 2 ? x - Self.width - 10 : x + 10, 0), max(size.width - Self.width, 0)))
    }
}
