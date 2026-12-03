import SwiftUI

/// The lines of one kind that aren't watched (ADR 0028): Files' and Network's Global rules, and the Overview's
/// Programs not watched. What an app's card leaves unwatched is a switch on that card.
struct NotWatchedLines: View {
    @ObservedObject var list: NotWatchedList
    let scope: NotWatchedScope
    @StateObject private var draft = EditorDraft()

    private var title: String {
        switch scope {
        case .programs: "Programs not watched"
        case .files: "Not watched"
        case .network: "Not watched"
        }
    }

    private var explanation: String {
        switch scope {
        case .programs: "Nothing these programs do is recorded or judged: launches, files and connections. Name a program "
            + "by its path or a folder of programs. A bare name matches any program that calls itself that. "
            + "proc: names programs whose launches alone aren't watched."
        case .files: "Files in these places aren't recorded or judged, whichever program opens them. Use * for any text. "
            + "To leave out one app's file activity instead, turn off Watch its file activity on its card below."
        case .network: "Connections to these hosts or addresses aren't recorded or judged. Use * for any text, host:port "
            + "for a port. To leave out one app's connections instead, turn off Watch its connections on its card below."
        }
    }

    private var placeholder: String {
        switch scope {
        case .programs: "/opt/homebrew/Cellar/ncdu"
        case .files: "/Volumes/Backup/*"
        case .network: "*.example.com:443"
        }
    }

    private var prefix: String {
        switch scope {
        case .programs: ""
        case .files: "file:"
        case .network: "net:"
        }
    }

    var body: some View {
        let lines = list.lines(scope)
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Text(explanation).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !lines.isEmpty {
                InsetPanel(padding: EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 8)) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(lines, id: \.self) { line in row(line) }
                    }
                }
            }
            HStack(spacing: 8) {
                TextField(placeholder, text: $draft.text)
                    .textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced))
                    .onSubmit(add)
                Button("Add", action: add).disabled(draft.text.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Restore Defaults") { list.restoreDefaults(scope) }
                    .help("Bring back the built-in lines of this list, keeping yours")
            }
            .buttonStyle(.glass).controlSize(.small)
        }
    }

    private func row(_ line: String) -> some View {
        HStack(spacing: 8) {
            Text(shown(line)).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                .help(line)
            Spacer(minLength: 8)
            Button { list.remove(line) } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless).help("Watch it again")
        }
    }

    /// The line as you'd type it here: Files and Network don't need their prefix.
    private func shown(_ line: String) -> String {
        prefix.isEmpty || !line.lowercased().hasPrefix(prefix) ? line : String(line.dropFirst(prefix.count))
    }

    private func add() {
        let typed = draft.text.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return }
        list.add(prefix.isEmpty || typed.lowercased().hasPrefix(prefix) ? typed : prefix + typed)
        draft.text = ""
    }
}

/// The Launches card's way to Programs not watched, with how many there are.
struct NotWatchedFooter: View {
    @ObservedObject var list: NotWatchedList
    @StateObject private var sheet = SheetToggle()

    var body: some View {
        CardFooter(title: "Programs not watched", count: list.lines(.programs).count) { sheet.open = true }
            .sheet(isPresented: $sheet.open) {
                VStack(alignment: .leading, spacing: 14) {
                    NotWatchedLines(list: list, scope: .programs)
                    HStack {
                        Spacer()
                        Button("Done") { sheet.open = false }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                    }
                }
                .padding(20)
                .frame(width: 520)
                .hostwatchStyle()
            }
    }
}

/// Whether a sheet is open (SwiftUI's @State needs a macro plugin the Command Line Tools lack).
final class SheetToggle: ObservableObject {
    @Published var open = false
}
