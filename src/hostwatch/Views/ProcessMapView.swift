import AppKit
import SwiftUI

/// A process as a map: who started it on the left, the process in the middle, what it did on the right, joined by
/// lines; under it, why it uses CPU and memory in plain words. Narrow (the assistant's panel), the same map stacks.
struct ProcessMapView: View {
    let map: ProcessMap

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            ViewThatFits(in: .horizontal) {
                diagram(wide: true).frame(minWidth: 600)
                diagram(wide: false)
            }
            explanation
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What \(map.name) does")
    }

    // MARK: The diagram

    private func diagram(wide: Bool) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .center, spacing: DS.Space.xl * 2))
                          : AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Space.l))
        return layout {
            if !map.ancestors.isEmpty { ancestors(wide: wide) }
            center
            if !map.branches.isEmpty {
                branchCards(wide: wide)
            }
        }
        .backgroundPreferenceValue(MapAnchors.self) { anchors in
            GeometryReader { geo in connectors(anchors, geo, wide: wide) }
        }
    }

    /// Who started it. The line runs from the nearest one's chip: from the whole column it landed between the label
    /// and the chip. The label sits above the chips without taking room, so a single parent is level with the process.
    private func ancestors(wide: Bool) -> some View {
        VStack(alignment: wide ? .trailing : .leading, spacing: DS.Space.xs) {
            ForEach(Array(map.ancestors.prefix(4).enumerated()), id: \.offset) { i, name in
                Text(name)
                    .font(DS.Face.data).lineLimit(1)
                    .padding(.horizontal, DS.Space.s).padding(.vertical, DS.Space.xs)
                    .background(DS.insetFill, in: Capsule())
                    .opacity(i == 0 ? 1 : 0.7)
                    .anchorPreference(key: MapAnchors.self, value: .bounds) { i == 0 ? [MapAnchor(id: "ancestors", bounds: $0)] : [] }
            }
        }
        .overlay(alignment: wide ? .topTrailing : .topLeading) {
            Text("Started by").font(.caption).foregroundStyle(.secondary).fixedSize()
                .alignmentGuide(.top) { $0[.bottom] + DS.Space.xs }
        }
        .padding(.top, wide ? 0 : DS.Space.l)
        .fixedSize()
    }

    private var center: some View {
        VStack(spacing: DS.Space.xs) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: map.path.isEmpty ? "/bin/sh" : map.path))
                .resizable().frame(width: 40, height: 40).accessibilityHidden(true)
            Text(map.name).font(.headline).lineLimit(1)
            Text("pid \(map.pid)" + (map.running ? " · running" : "")).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            if let purpose = map.purpose {
                Text(purpose.prefix(1).uppercased() + purpose.dropFirst()).font(.caption).multilineTextAlignment(.center)
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: 168)
        .padding(DS.Space.m)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
        .anchorPreference(key: MapAnchors.self, value: .bounds) { [MapAnchor(id: "center", bounds: $0)] }
    }

    private func branchCards(wide: Bool) -> some View {
        let columns = wide ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 150), spacing: DS.Space.s)]
        return LazyVGrid(columns: columns, alignment: .leading, spacing: DS.Space.s) {
            ForEach(map.branches) { b in
                BranchCard(branch: b)
                    .anchorPreference(key: MapAnchors.self, value: .bounds) { [MapAnchor(id: b.kind.rawValue, bounds: $0, attention: b.attention)] }
            }
        }
        .frame(maxWidth: wide ? 300 : .infinity)
    }

    /// Curves from the process to each arm, and from who started it to the process. Wide: side to side. Narrow:
    /// from the process's bottom down to each card's top.
    private func connectors(_ anchors: [MapAnchor], _ geo: GeometryProxy, wide: Bool) -> some View {
        let center = anchors.first { $0.id == "center" }.map { geo[$0.bounds] }
        return Canvas { ctx, _ in
            guard let c = center else { return }
            for a in anchors where a.id != "center" {
                let r = geo[a.bounds]
                var path = Path()
                let from: CGPoint, to: CGPoint
                if wide {
                    (from, to) = a.id == "ancestors" ? (CGPoint(x: r.maxX, y: r.midY), CGPoint(x: c.minX, y: c.midY))
                                                     : (CGPoint(x: c.maxX, y: c.midY), CGPoint(x: r.minX, y: r.midY))
                    let bend = (to.x - from.x) / 2
                    path.move(to: from)
                    path.addCurve(to: to, control1: CGPoint(x: from.x + bend, y: from.y), control2: CGPoint(x: to.x - bend, y: to.y))
                } else {
                    (from, to) = a.id == "ancestors" ? (CGPoint(x: r.midX, y: r.maxY), CGPoint(x: c.midX, y: c.minY))
                                                     : (CGPoint(x: c.midX, y: c.maxY), CGPoint(x: r.midX, y: r.minY))
                    let bend = (to.y - from.y) / 2
                    path.move(to: from)
                    path.addCurve(to: to, control1: CGPoint(x: from.x, y: from.y + bend), control2: CGPoint(x: to.x, y: to.y - bend))
                }
                ctx.stroke(path, with: .color(a.attention ? DS.attention.opacity(0.7) : Color.secondary.opacity(0.4)),
                           style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: a.id == "ancestors" ? [3, 4] : []))
                ctx.fill(Path(ellipseIn: CGRect(x: to.x - 3, y: to.y - 3, width: 6, height: 6)),
                         with: .color(a.attention ? DS.attention : Color.secondary.opacity(0.6)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: In words

    private var explanation: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Text(map.summary).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            if map.averageCPU != nil || map.memory != nil {
                HStack(spacing: DS.Space.s) {
                    if let avg = map.averageCPU {
                        Meter(title: "CPU", value: ProcessMap.percent(avg), detail: map.peakCPU.map { "peak \(ProcessMap.percent($0))" },
                              fraction: min(1, (map.peakCPU ?? avg) / 100), tint: ResourcePalette.cpu, samples: map.usage.map(\.cpu))
                    }
                    if let m = map.memory {
                        Meter(title: "Memory", value: ProcessMap.bytes(m), detail: "at most", fraction: min(1, m / Double(ProcessInfo.processInfo.physicalMemory)),
                              tint: ResourcePalette.memory, samples: map.usage.map(\.memory))
                    }
                }
            }
            if let cost = map.cost, !cost.isEmpty { ProcessCostView(cost: cost) }
            ForEach([map.cpuWhy, map.memoryWhy].compactMap { $0 } + map.notes, id: \.self) { line in
                Label {
                    Text(line).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: map.notes.contains(line) ? "exclamationmark.triangle.fill" : "info.circle")
                        .foregroundStyle(map.notes.contains(line) ? DS.attention : .secondary)
                }
                .font(.callout)
            }
        }
    }
}

/// One arm: what kind, how many, the biggest few.
private struct BranchCard: View {
    let branch: ProcessMap.Branch

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            HStack(spacing: DS.Space.xs) {
                Image(systemName: Self.symbol(branch.kind)).foregroundStyle(branch.attention ? DS.attention : .secondary).accessibilityHidden(true)
                Text(branch.title).font(.callout.weight(.semibold))
                Spacer(minLength: DS.Space.xs)
                Text("\(branch.total)").font(.callout).monospacedDigit().foregroundStyle(.secondary)
            }
            ForEach(branch.items) { item in
                HStack(spacing: DS.Space.xs) {
                    Text(item.name).font(DS.Face.data).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: DS.Space.xs)
                    if item.count > 1 { Text("\(item.count)×").font(.caption).monospacedDigit().foregroundStyle(.secondary) }
                }
            }
        }
        .padding(DS.Space.s)
        .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    static func symbol(_ k: ProcessMap.Kind) -> String {
        switch k {
        case .started: "arrow.triangle.branch"
        case .files: "doc.on.doc"
        case .network: "network"
        case .programs: "app.connected.to.app.below.fill"
        case .system: "gearshape.2"
        }
    }
}

/// A figure with a small line of how it went.
private struct Meter: View {
    let title: String
    let value: String
    let detail: String?
    let fraction: Double
    let tint: Color
    let samples: [Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                Text(value).font(.title3.weight(.semibold)).monospacedDigit()
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            Spark(values: samples).stroke(tint, lineWidth: 1.5).frame(height: 18)
                .opacity(samples.count > 1 ? 1 : 0)
                .accessibilityHidden(true)
        }
        .padding(DS.Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct Spark: Shape {
    let values: [Double]
    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard values.count > 1, let top = values.max(), top > 0 else { return p }
        for (i, v) in values.enumerated() {
            let pt = CGPoint(x: rect.minX + rect.width * Double(i) / Double(values.count - 1), y: rect.maxY - rect.height * v / top)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}

private struct MapAnchor {
    let id: String
    let bounds: Anchor<CGRect>
    var attention = false
}

private struct MapAnchors: PreferenceKey {
    static let defaultValue: [MapAnchor] = []
    static func reduce(value: inout [MapAnchor], nextValue: () -> [MapAnchor]) { value += nextValue() }
}
