import SwiftUI

/// What the assistant offers to quiet: each program that keeps asking, the folder it would be allowed in and how often it
/// asked, each to untick, and the button that asks for Touch ID. Built from protection's findings and your latest answers,
/// not the model's words.
struct AssistantNoiseCard: View {
    let noise: Assistant.Noise
    let touchID: Bool
    let toggle: (NoisePlan.Item) -> Void
    let allow: () -> Void
    let undo: () -> Void
    let dismiss: () -> Void

    private var title: String {
        switch noise.phase {
        case .done: "Allowed in Their Folders"
        case .undone: "Put Back as It Was"
        default: noise.plan.items.isEmpty ? "Nothing to Quiet Here" : "Quiet These Questions?"
        }
    }

    var body: some View {
        let waiting = noise.phase == .waiting
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                SymbolTile(symbol: "bell.slash", color: .secondary, size: 28)
                Text(title).font(.headline).lineLimit(2)
                Spacer(minLength: 0)
                if noise.phase == .confirming { ProgressView().controlSize(.small).accessibilityLabel("Waiting for you to confirm") }
            }
            ForEach(noise.plan.items) { item in
                Toggle(isOn: Binding(get: { !noise.off.contains(item.id) }, set: { _ in toggle(item) })) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Allow \(item.name) in \((item.folder as NSString).lastPathComponent)").lineLimit(1).truncationMode(.middle)
                        Text("\(AccessRules.display(item.folder)) · asked \(item.questions.formatted()) \(item.questions == 1 ? "time" : "times")")
                            .font(DS.Face.data).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        if let last = item.last {
                            Text("Last: \(last.action) for \((last.file as NSString).lastPathComponent), \(last.date.formatted(date: .omitted, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                    }
                }
                .toggleStyle(.checkbox)
                .disabled(!waiting)
                .help("\(item.program)\n\(item.folder)" + (item.last.map { "\nLast asked: \($0.file)" } ?? ""))
            }
            ForEach(noise.plan.left) { l in
                Label("\(l.name) in \(l.what) stays asked about: \(l.why).", systemImage: "lock").font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let line { Text(line).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: DS.Space.s) {
                let by = "with \(touchID ? "Touch ID" : "Password")…"
                switch noise.phase {
                case .waiting, .confirming:
                    if !noise.plan.items.isEmpty {
                        Button(action: allow) { Label("Allow \(by)", systemImage: touchID ? "touchid" : "lock") }
                            .disabled(noise.chosen.isEmpty || !waiting)
                            .help("Each program may open every file in its folder, and stays watched")
                    }
                    Button("Cancel", action: dismiss).disabled(!waiting)
                case .done:
                    Button("Undo", action: undo).help("Takes these folders off the programs' cards again")
                    Button("Done", action: dismiss)
                case .undone:
                    Button("Done", action: dismiss)
                }
            }
            .buttonStyle(.glass)
        }
        .padding(DS.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private var line: String? {
        if let note = noise.note { return note }
        switch noise.phase {
        case .waiting where !noise.plan.items.isEmpty:
            return "They stay watched and recorded. Only the questions stop. Protected Files and Folders shows each one on its program's card."
        case .done: return "Each is a place on its program's card in Protected Files and Folders."
        default: return nil
        }
    }
}
