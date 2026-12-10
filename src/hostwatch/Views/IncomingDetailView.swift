import AppKit
import SwiftUI

/// Ask AI about who tried to reach this Mac: the address and the device behind it, the ports it tried, what listens
/// there, the AI's verdict, and the evidence it reads. The same design as a process's and a domain's window.
struct IncomingDetailView: View {
    @ObservedObject var details: IncomingDetails
    @ObservedObject var analysis: AIAnalysis
    var openStory: (() -> Void)?
    var scrollable = true

    private var s: IncomingSnapshot { details.snapshot }
    private var tint: Color { s.threatList.isEmpty && !s.isScan ? .orange : .red }

    var body: some View {
        Group {
            if scrollable { ScrollView { content } } else { content }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { AIAskBar(analysis: analysis) }
        .background {
            SoftBackdrop(colors: [EventKind.net.color.opacity(0.14), (analysis.verdict?.color ?? tint).opacity(0.12),
                                  Color.indigo.opacity(0.08)])
                .animation(.easeInOut(duration: 0.6), value: analysis.verdict)
        }
        .frame(minWidth: 640, minHeight: 600)
    }

    private var content: some View {
        // One container for all the cards' glass: drawn apart, each was blurred again on every frame (DESIGN.md).
        GlassEffectContainer(spacing: 0) { cards }
    }

    private var cards: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            AIVerdictCard(analysis: analysis, question: "Who is this, and why did it try to reach this Mac?",
                          reads: "its tries, the device and the evidence below")
            fromCard
            portsCard
            if !s.listeners.isEmpty { listenersCard }
            AIEvidenceSection(analysis: analysis)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: s.onYourNetwork ? (s.device?.symbol ?? "desktopcomputer") : "globe")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(EventKind.net.color)
                .frame(width: 52, height: 52)
                .glassEffect(.regular.tint(EventKind.net.color.opacity(0.25)), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(s.title).font(.title2.weight(.semibold)).lineLimit(1).textSelection(.enabled)
                    if s.device != nil {
                        Text(s.remote).font(.callout.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Spacer(minLength: 8)
                    if let openStory {
                        Button("Open Story", action: openStory).buttonStyle(.glass).controlSize(.small)
                    }
                }
                Text(summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                FlowLayout(spacing: 6) {
                    if !s.threatList.isEmpty {
                        Chip(text: "Known bad", symbol: "xmark.octagon.fill", color: .red).help(s.threatList.joined(separator: "\n"))
                    }
                    if s.isScan { Chip(text: "Port scan", symbol: "dot.radiowaves.left.and.right", color: .red) }
                    Chip(text: s.onYourNetwork ? "Your network" : "Internet", symbol: s.onYourNetwork ? "house" : "globe",
                         color: .secondary)
                    if s.onYourNetwork, s.isNewDevice { Chip(text: "New device", symbol: "sparkle", color: .purple) }
                    if s.networkTrusted == false { Chip(text: "Untrusted network", symbol: "cup.and.saucer", color: .orange) }
                    if s.ports.contains(where: \.reached) {
                        Chip(text: "Reached a program", symbol: "antenna.radiowaves.left.and.right", color: .orange)
                    }
                    if s.blocked { Chip(text: "Blocked", symbol: "hand.raised.fill", color: .red) }
                }
            }
        }
    }

    /// "Tried 3 ports on this Mac 14 times, from your network. First 2 hours ago."
    private var summary: String {
        let ports = s.ports.count == 1 ? "1 port" : "\(s.ports.count) ports"
        let times = s.total == 1 ? "once" : "\(s.total) times"
        let first = s.firstSeen.map { " First \($0.formatted(.relative(presentation: .named)))." } ?? ""
        return "Tried \(ports) on this Mac \(times), from \(s.onYourNetwork ? "your network" : "the internet").\(first)"
    }

    // MARK: Cards

    private var fromCard: some View {
        Card(title: s.onYourNetwork ? "Device" : "Address", symbol: s.onYourNetwork ? "desktopcomputer" : "globe") {
            Row("Address") { Mono(s.remote) }
            if let d = s.device {
                Row("Model") { Text(d.model ?? "Doesn't announce one") }
                Row("Maker") { Text(d.maker ?? (NetMapParse.isRandom(d.mac) ? "Hidden by a private address" : "Not in the registry")) }
                Row("Hardware address") { Mono(d.mac) }
                Row("First seen") { Text(d.baseline ? "Before Hostwatch looked" : d.firstSeen.formatted(date: .abbreviated, time: .standard)) }
                Row("Yours") { Text(d.mine ? "Yes" : "Not marked") }
            }
            if !s.networkName.isEmpty {
                Row("Network") { Text(s.networkName + (s.networkTrusted == false ? ", not trusted" : "")) }
            }
            Row("Status") { Text(s.blocked ? "Blocked by you, both ways" : "Not blocked") }
        }
    }

    private var portsCard: some View {
        Card(title: "Ports tried", symbol: "door.left.hand.open") {
            // Plain tiles on the card's glass, like the domain window's connections.
            VStack(spacing: 4) {
                ForEach(s.ports.prefix(12), id: \.port) { p in
                    HStack(spacing: 8) {
                        Text(NetworkMapBuilder.portsList([p.port])).font(.system(size: 12, design: .monospaced))
                            .frame(width: 120, alignment: .leading)
                        Text(p.reached ? "Reached \(p.listener.isEmpty ? "a program" : p.listener)" : "Refused")
                            .foregroundStyle(p.reached ? .primary : .secondary).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(p.count == 1 ? "1 try" : "\(p.count) tries").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Text(p.lastSeen.formatted(date: .omitted, time: .shortened)).font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
                }
            }
            if s.ports.count > 12 {
                Text("\(s.ports.count - 12) more in the evidence below").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var listenersCard: some View {
        Card(title: "Listening on those ports", symbol: "antenna.radiowaves.left.and.right") {
            ForEach(s.listeners, id: \.port) { l in
                Row(":\(l.port) \(l.name)") {
                    VStack(alignment: .leading, spacing: 4) {
                        if !l.path.isEmpty { PathValue(path: l.path) }
                        if !l.signing.isEmpty {
                            Chip(text: l.signing, symbol: l.signing.hasSuffix("trusted") ? "checkmark.seal" : "exclamationmark.shield",
                                 color: l.signing.hasSuffix("trusted") ? .green : .secondary)
                        }
                    }
                }
            }
        }
    }
}
