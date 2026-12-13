import SwiftUI

/// What the assistant asks you to forget in Found: how many entries, by program, and the button that asks for Touch ID.
struct AssistantForgetCard: View {
    let forget: Assistant.Forget
    let touchID: Bool
    let go: () -> Void
    let dismiss: () -> Void

    var body: some View {
        let groups = forget.groups
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                SymbolTile(symbol: "eraser", color: .secondary, size: 28)
                Text(forget.title).font(.headline).lineLimit(2)
                Spacer(minLength: 0)
                if forget.phase == .confirming { ProgressView().controlSize(.small).accessibilityLabel("Waiting for you to confirm") }
            }
            ForEach(groups.prefix(5)) { g in
                HStack(spacing: DS.Space.s) {
                    Text(g.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: DS.Space.s)
                    Text(g.count.formatted()).font(DS.Face.data).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            if groups.count > 5 {
                Text("And \(groups.count - 5) more programs").font(.caption).foregroundStyle(.secondary)
            }
            Text(line).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: DS.Space.s) {
                if forget.phase == .done {
                    Button("Done", action: dismiss)
                } else {
                    Button(action: go) {
                        Label("Forget with \(touchID ? "Touch ID" : "Password")…", systemImage: touchID ? "touchid" : "lock")
                    }
                    .help("Clears these entries from Found")
                    Button("Cancel", action: dismiss)
                }
            }
            .buttonStyle(.glass).disabled(forget.phase == .confirming)
        }
        .padding(DS.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(forget.title)
    }

    private var line: String {
        if let note = forget.note { return note }
        if forget.phase == .done { return "Gone from Found. What happens again comes back." }
        return "Decisions, rules and patterns stay. What happens again comes back. Nothing leaves before you confirm."
    }
}
