import SwiftUI

/// What the assistant asks you to quit: each process as macOS describes it, and the button that asks for Touch ID.
struct AssistantQuitCard: View {
    let quit: Assistant.Quit
    let touchID: Bool
    static let hasTouchID = AppDelegate.hasTouchID       // asks a system service: once
    let go: (_ force: Bool) -> Void
    let dismiss: () -> Void

    var body: some View {
        let busy = quit.phase == .confirming || quit.phase == .closing
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                SymbolTile(symbol: "xmark.app", color: .secondary, size: 28)
                Text(quit.title).font(.headline).lineLimit(2)
                Spacer(minLength: 0)
                if busy { ProgressView().controlSize(.small).accessibilityLabel(quit.phase == .confirming ? "Waiting for you to confirm" : "Closing") }
            }
            ForEach(quit.items) { item in
                HStack(spacing: DS.Space.s) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.name).lineLimit(1).truncationMode(.middle)
                        Text("\(String(item.id)) · \(item.process.path)").font(DS.Face.data).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: DS.Space.s)
                    state(item.state)
                }
                .help(item.process.path)
                .accessibilityElement(children: .combine)
            }
            ForEach(quit.refused) { r in
                Label("\(r.name) (\(String(r.id))) stays: \(r.why).", systemImage: "lock").font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let line { Text(line).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: DS.Space.s) {
                let by = "with \(touchID ? "Touch ID" : "Password")…"
                if quit.phase != .finished, !quit.items.isEmpty {
                    Button { go(false) } label: { Label("Quit \(by)", systemImage: touchID ? "touchid" : "lock") }
                        .help("Asks them to end, so an app can offer to save")
                    Button("Cancel", action: dismiss)
                } else if !quit.staying.isEmpty {
                    Button(role: .destructive) { go(true) } label: { Label("Force Quit \(by)", systemImage: touchID ? "touchid" : "lock") }
                        .help("Ends them at once. What isn't saved is lost.")
                    Button("Leave Open", action: dismiss)
                }
            }
            .buttonStyle(.glass).disabled(busy)
        }
        .padding(DS.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(quit.title)
    }

    private var line: String? {
        if let note = quit.note { return note }
        if !quit.staying.isEmpty { return "Still open. It may be asking you to save. Force Quit loses what isn't saved." }
        return quit.phase == .waiting && !quit.items.isEmpty ? "What they started closes with them, as a rule. Nothing ends before you confirm." : nil
    }

    @ViewBuilder private func state(_ s: Assistant.Quit.Item.State) -> some View {
        switch s {
        case .open: EmptyView()
        case .closing: Text("Closing…").font(.caption).foregroundStyle(.secondary)
        case .gone: Label("Closed", systemImage: "checkmark").font(.caption).foregroundStyle(.secondary)
        case .stays: Label("Still Open", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary)
        case .failed: Label("Not Allowed by macOS", systemImage: "xmark").font(.caption).foregroundStyle(.secondary)
        }
    }
}
