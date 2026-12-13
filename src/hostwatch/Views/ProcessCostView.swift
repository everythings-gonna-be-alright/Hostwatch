import SwiftUI

/// Watch Closely ▸ where its CPU and memory go: one bar each, split by kind of work or by what holds the memory,
/// with a legend that says each part in words. Colours are the Running Now chart series: data, never a status.
struct ProcessCostView: View {
    let cost: ProcessCost

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: DS.Space.s) { panels }
                VStack(alignment: .leading, spacing: DS.Space.s) { panels }
            }
            if !cost.refused.isEmpty {
                Text("macOS didn't let Hostwatch look inside \(cost.refused.joined(separator: ", ")).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var panels: some View {
        if !cost.cpu.isEmpty {
            Panel(title: "Where its CPU goes",
                  detail: "busy \(Int((cost.busy * 100).rounded()))% of the time", shares: cost.cpu) { "\(Int(($0 * 100).rounded()))%" }
                .frame(minWidth: 280)
        }
        if !cost.memory.isEmpty {
            Panel(title: "Where its memory goes", detail: ProcessMap.bytes(cost.memoryTotal), shares: cost.memory) { ProcessMap.bytes($0) }
                .frame(minWidth: 280)
        }
    }

    private struct Panel: View {
        let title: String
        let detail: String
        let shares: [ProcessCost.Share]
        let label: (Double) -> String

        var body: some View {
            let total = max(shares.map(\.value).reduce(0, +), .ulpOfOne)
            VStack(alignment: .leading, spacing: DS.Space.s) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.callout.weight(.semibold))
                    Spacer(minLength: DS.Space.xs)
                    Text(detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(Array(shares.enumerated()), id: \.element.id) { i, share in
                            Rectangle().fill(Self.color(i, share))
                                .frame(width: max(2, (geo.size.width - CGFloat(shares.count - 1) * 2) * share.value / total))
                        }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 10)
                .accessibilityHidden(true)
                ForEach(Array(shares.enumerated()), id: \.element.id) { i, share in
                    HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                        Circle().fill(Self.color(i, share)).frame(width: 8, height: 8).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(share.title).font(.callout)
                            Text(share.why).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: DS.Space.xs)
                        Text(label(share.value)).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(DS.Space.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
        }

        static func color(_ i: Int, _ share: ProcessCost.Share) -> Color {
            share.title.hasPrefix("Other") ? ResourcePalette.other : ResourcePalette.programs[i % ResourcePalette.programs.count]
        }
    }
}
