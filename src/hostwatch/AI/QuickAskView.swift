import SwiftUI

/// A double-click's answer: what was asked about, the verdict and a few lines, asked at once. The full window, with
/// the evidence to read and edit and the whole report, is one click away.
struct QuickAskView: View {
    @ObservedObject var analysis: AIAnalysis
    let openFull: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            subject
            ScrollView {
                AIVerdictCard(analysis: analysis)
            }
            .scrollBounceBehavior(.basedOnSize)
            footer
        }
        .padding(.horizontal, DS.Space.l)
        .padding(.top, 36)                       // under the clear title bar
        .padding(.bottom, DS.Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            // Escape closes it, as a quick look does.
            Button("Close", action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
        }
    }

    /// What was asked about, in one line: its kind, its program, what it touched.
    private var subject: some View {
        let e = analysis.event
        return HStack(spacing: DS.Space.s) {
            SymbolTile(symbol: e.kind.symbol, color: e.kind.color, size: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(e.name).font(.headline).lineLimit(1)
                if !e.target.isEmpty {
                    Text(e.target).font(.caption.monospaced()).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        HStack(spacing: DS.Space.s) {
            Text(engineNote).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DS.Space.s)
            if analysis.state == .asking {
                Button("Stop") { analysis.cancel() }.buttonStyle(.glass)
            }
            Button("Open Full Answer…", action: openFull)
                .buttonStyle(.glass)
                .keyboardShortcut(.return, modifiers: .command)
                .help("The Ask AI window: the evidence to read and edit, and the whole answer with what to do (⌘↩)")
        }
        .controlSize(.regular)
    }

    /// Who answers and where the evidence goes: the quick answer skips the window where you read it first.
    private var engineNote: String {
        if analysis.state == .gathering { return "Collecting evidence on this Mac…" }
        return analysis.engine == .onDevice ? "On-device: nothing leaves this Mac."
            : "Claude: the evidence is sent to Anthropic, secrets masked."
    }
}
