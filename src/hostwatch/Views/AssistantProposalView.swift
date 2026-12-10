import SwiftUI

/// The patterns of a kind of work, to mark Safe together: yours to trim, then Touch ID, then a strict second check.
/// What happened stays in its place. source: docs/adr/0037-workload-approval.md
struct AssistantProposalView: View {
    let proposal: Assistant.Proposal
    let message: Assistant.Message.ID
    let assistant: Assistant
    @StateObject private var state = AssistantProposalState()

    static let first = 5

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            switch proposal.stage {
            case .ready, .confirming, .checking: choosing
            case .stopped(let why):
                title("Nothing Marked")
                Label(why, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                showInPatterns(proposal.chosen.map(\.id))
            case .done(let marked, let kept): done(marked, kept)
            case .takenBack:
                title("Taken Back")
                Text("The patterns are New again.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(DS.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Patterns for \(proposal.list.purpose)")
    }

    private func title(_ text: String) -> some View { Text(text).font(.headline).fixedSize(horizontal: false, vertical: true) }

    @ViewBuilder private var choosing: some View {
        let items = proposal.list.items, count = proposal.chosen.count, ready = proposal.stage == .ready
        title("Safe for \(proposal.list.purpose)?")
        if items.isEmpty {
            Text("Nothing here can be approved together.").font(.callout).foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                ForEach(state.all ? items : Array(items.prefix(Self.first))) { item in row(item) }
            }
            .disabled(!ready)
            if items.count > Self.first { showAll(items.count) }
            if proposal.list.more > 0 {
                Text("\(proposal.list.more) more match. Ask again after this.").font(.caption).foregroundStyle(.secondary)
            }
        }
        left(proposal.list.left, "Left for You")
        switch proposal.stage {
        case .confirming: waiting("Waiting for you to confirm…")
        case .checking:
            HStack {
                waiting("Looking for a trick or a pattern that is too wide…")
                Spacer(minLength: 0)
                Button("Stop") { assistant.stopApproving() }.buttonStyle(.glass).controlSize(.small)
            }
        default:
            if !items.isEmpty {
                Button { assistant.approve(message) } label: {
                    if state.touchID { Label("Approve \(count) with Touch ID…", systemImage: "touchid") } else { Label("Approve \(count) with Password…", systemImage: "lock") }
                }
                .buttonStyle(.glassProminent)
                .disabled(count == 0)
                .help("Confirm it's you. A second check then looks at each one before it is marked Safe.")
            }
            showInPatterns((items.map(\.id)) + proposal.list.left.map(\.id))
            if let note = proposal.note {
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private func done(_ marked: [String], _ kept: [WorkloadProposal.Left]) -> some View {
        if marked.isEmpty {
            title("Nothing Marked")
        } else {
            Label(marked.count == 1 ? "1 Pattern Marked Safe" : "\(marked.count) Patterns Marked Safe", systemImage: "checkmark.circle.fill").font(.headline)
            Text("For \(proposal.list.purpose). They're in the decision log as yours.").font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        left(kept, "Not Marked by the Second Check")
        HStack(spacing: DS.Space.s) {
            showInPatterns(marked.isEmpty ? kept.map(\.id) : marked)
            if !marked.isEmpty {
                Button("Undo") { assistant.takeBack(message) }.buttonStyle(.glass).controlSize(.small).help("Make them New again")
            }
        }
    }

    private func row(_ item: WorkloadProposal.Item) -> some View {
        Toggle(isOn: Binding { !proposal.off.contains(item.id) } set: { _ in assistant.tick(item.id, in: message) }) {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.program).lineLimit(1).truncationMode(.middle)
                Text(item.pattern).font(.caption.monospaced()).lineLimit(2).truncationMode(.middle)
                Text([item.does, item.signer, "seen \(item.count)×"].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .toggleStyle(.checkbox)
        .help(item.pattern)
    }

    @ViewBuilder private func left(_ items: [WorkloadProposal.Left], _ name: String) -> some View {
        if !items.isEmpty {
            DisclosureGroup("\(name) (\(items.count))", isExpanded: $state.left) {
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    ForEach(state.left ? items : []) { i in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(i.program).lineLimit(1).truncationMode(.middle)
                            Text(i.pattern).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
                            Text(i.why.prefix(1).uppercased() + i.why.dropFirst()).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .help(i.pattern)
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, DS.Space.xs)
            }
            .font(.callout)
        }
    }

    private func showAll(_ count: Int) -> some View {
        Button(state.all ? "Show Fewer" : "Show All \(count)") { withAnimation(.snappy(duration: 0.2)) { state.all.toggle() } }
            .buttonStyle(.glass).controlSize(.small)
    }

    @ViewBuilder private func showInPatterns(_ keys: [String]) -> some View {
        if !keys.isEmpty {
            Button("Show in Patterns") { _ = assistant.open(.highlight(.patternKeys(keys))) }
                .buttonStyle(.glass).controlSize(.small).help("See them in full, and decide there")
        }
    }

    private func waiting(_ text: String) -> some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.mini)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What is unfolded (no @State macro with the command line tools).
@MainActor final class AssistantProposalState: ObservableObject {
    @Published var all = false
    @Published var left = false
    let touchID = AppDelegate.hasTouchID       // asks a system service, so not on every redraw
}
