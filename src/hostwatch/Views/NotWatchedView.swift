import AppKit
import SwiftUI

/// The lines of one kind that aren't watched (ADR 0028): Files' and Network's Global rules, and the Overview's
/// Programs not watched. Yours as cards like the places above them, Hostwatch's own folded into one card. What an
/// app's card leaves unwatched is a switch on that card.
struct NotWatchedLines: View {
    @ObservedObject var list: NotWatchedList
    let scope: NotWatchedScope
    @StateObject private var draft = EditorDraft()
    @StateObject private var typing = SheetToggle()
    @StateObject private var builtIn = ExpandState()

    private var title: String {
        switch scope {
        case .programs: "Programs not watched"
        case .files, .network: "Not watched"
        }
    }

    private var explanation: String {
        switch scope {
        case .programs: "Nothing these programs do is recorded or judged: launches, files and connections."
        case .files: "Files here aren't recorded or judged, whichever program opens them. "
            + "To leave out one app instead, turn off Watch its file activity on its card below."
        case .network: "Connections to these hosts aren't recorded or judged. "
            + "To leave out one app instead, turn off Watch its connections on its card below."
        }
    }

    private var fieldHint: String {
        switch scope {
        case .programs: "A program's path, a folder of programs, or a name"
        case .files: "A path, * for any text, for example /Volumes/Backup/*"
        case .network: "A host or address, * for any text, :443 for a port"
        }
    }

    private var builtInTitle: (String, String, String) {
        switch scope {
        case .programs: ("Spotlight indexing", "macOS's search helpers reading every file", "magnifyingglass")
        case .files: ("Routine system files", "macOS's own folders, caches and libraries", "gearshape.2")
        case .network: ("This Mac talking to itself", "Connections that never leave this Mac", "laptopcomputer")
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
        let defaults = NotWatchedList.defaults(scope)
        let mine = lines.filter { !defaults.contains($0) }
        let kept = defaults.filter(lines.contains)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                addButtons
            }
            Text(explanation).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if typing.open { field }
            ForEach(mine, id: \.self) { line in card(line) }
            builtInCard(kept: kept, missing: defaults.count - kept.count)
        }
    }

    // MARK: Adding

    @ViewBuilder private var addButtons: some View {
        HStack(spacing: 8) {
            switch scope {
            case .files:
                Button { choose(folders: true) } label: { Label("Add Folder or File…", systemImage: "plus") }
            case .programs:
                Button { choose(folders: false) } label: { Label("Add Program…", systemImage: "plus") }
            case .network:
                EmptyView()
            }
            Button { typing.open = true } label: {
                Label(scope == .network ? "Add Host…" : "Add Pattern…", systemImage: scope == .network ? "plus" : "character.cursor.ibeam")
            }
            .disabled(typing.open)
        }
        .buttonStyle(.glass).controlSize(.small)
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField(fieldHint, text: $draft.text)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addTyped)
                    .onExitCommand(perform: closeField)
                Button("Cancel", action: closeField).buttonStyle(.glass)
                Button("Add", action: addTyped).buttonStyle(.glassProminent)
                    .disabled(draft.text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .controlSize(.small)
            if !draft.text.trimmingCharacters(in: .whitespaces).isEmpty {
                let s = NotWatched.shown(line(for: draft.text))
                Text("\(s.title), \(s.detail.prefix(1).lowercased() + s.detail.dropFirst())")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .protectionGlass(14)
    }

    private func line(for typed: String) -> String {
        let t = typed.trimmingCharacters(in: .whitespaces)
        return prefix.isEmpty || t.lowercased().hasPrefix(prefix) ? t : prefix + t
    }

    private func addTyped() {
        guard !draft.text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        list.add(line(for: draft.text))
        closeField()
    }

    private func closeField() {
        draft.text = ""
        typing.open = false
    }

    /// Files: a folder is everything inside it, a file only itself. Programs: the path its events carry.
    private func choose(folders: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.treatsFilePackagesAsDirectories = folders
        panel.prompt = "Don't Watch"
        panel.message = folders ? "Choose folders or files to leave out, whichever program opens them"
            : "Choose programs to leave out, or a folder of programs"
        if !folders { panel.directoryURL = URL(fileURLWithPath: "/Applications") }
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if folders {
                let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                list.add("file:" + url.path + (isFolder ? "/*" : ""))
            } else {
                list.add(NotWatched.program(url.path))
            }
        }
    }

    // MARK: Cards

    private func card(_ line: String) -> some View {
        row(line, removeHelp: "Watch it again")
            .padding(.horizontal, 12).padding(.vertical, 8)
            .protectionGlass(14)
    }

    private func row(_ line: String, removeHelp: String) -> some View {
        let s = NotWatched.shown(line)
        return HStack(spacing: 10) {
            icon(line, symbol: s.symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(s.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .help(line)
            Spacer(minLength: 8)
            Button { list.remove(line) } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless).help(removeHelp)
        }
    }

    /// The Finder's icon when the line names something on this Mac, as the protected places show theirs.
    @ViewBuilder private func icon(_ line: String, symbol: String) -> some View {
        let path = scope == .network || line.contains("*") ? nil : (line.lowercased().hasPrefix("file:") ? String(line.dropFirst(5)) : line)
        if let path, path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 22, height: 22)
        } else {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 22)
        }
    }

    @ViewBuilder private func builtInCard(kept: [String], missing: Int) -> some View {
        if !kept.isEmpty || missing > 0 {
            let (name, detail, symbol) = builtInTitle
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).fontWeight(.medium)
                        Text(kept.isEmpty ? "Watched again, all of them" : detail)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if missing > 0 {
                        Button("Restore Defaults") { list.restoreDefaults(scope) }
                            .buttonStyle(.glass).controlSize(.small)
                            .help("Bring back the \(missing) built-in line\(missing == 1 ? "" : "s") you removed, keeping yours")
                    }
                    if !kept.isEmpty { BuiltInToggle(count: kept.count, expand: builtIn) }
                }
                if builtIn.open, !kept.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(kept, id: \.self) { line in row(line, removeHelp: "Watch it again, macOS does this all the time") }
                    }
                    .padding(.leading, 32).padding(.top, 4)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .protectionGlass(14)
        }
    }
}

/// "9 built in ›": shows or hides Hostwatch's own lines in place.
private struct BuiltInToggle: View {
    let count: Int
    @ObservedObject var expand: ExpandState

    var body: some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { expand.open.toggle() }
        } label: {
            HStack(spacing: 3) {
                Text("\(count) built in").monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .rotationEffect(.degrees(expand.open ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .font(.system(size: 11)).foregroundStyle(.secondary)
        .help(expand.open ? "Hide the built-in lines" : "Show the built-in lines")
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
                .frame(width: 560)
                .hostwatchStyle()
            }
    }
}

/// Whether a sheet is open (SwiftUI's @State needs a macro plugin the Command Line Tools lack).
final class SheetToggle: ObservableObject {
    @Published var open = false
}
