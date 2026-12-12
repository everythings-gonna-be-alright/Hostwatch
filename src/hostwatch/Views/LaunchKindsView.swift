import AppKit
import SwiftUI

/// Protection ▸ Launches: the Launches area's mode, then what Ask does with each kind of new launch (ADR 0043).
struct LaunchKindsView: View {
    @ObservedObject var protection: ProtectionMonitor

    private var mode: ProtectionMode { protection.launchMode }
    private var state: AreaState { AreaState(paused: protection.paused, off: mode == .off, enforces: mode.enforces) }

    var body: some View {
        let _ = protection.revision
        VStack(alignment: .leading, spacing: 18) {
            AreaHero(symbol: "play.fill", title: "Launches", accent: AreaAccent.launches, state: state, sentence: sentence,
                     facts: facts) {
                AreaModePicker(title: "Launches", mode: ProtectionConfirm.mode("Launches", get: { mode }, isOff: { $0 == .off },
                                                                              set: { protection.setMode($0, for: .launches) }),
                               modes: ProtectionMode.allCases.map { ($0, $0.short) })
                HeaderButton(title: "Ask Less", symbol: "speaker.wave.1",
                             help: "Allow apps from identified developers, Apple's tools, package-manager tools, scripts in your folders, scripts your coding agent wrote and what your builds make") {
                    protection.launchKinds.askLess()
                }
                HeaderButton(title: "Ask About All", symbol: "questionmark.bubble") { protection.launchKinds.askAll() }
            } notice: {
                if mode == .strict {
                    Label("Strict ignores kinds: only what's allowed runs.", systemImage: "info.circle")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            GlassSection(symbol: "checkmark.seal.fill", tint: .green, title: "Usually Yours",
                         subtitle: "Code you or your tools chose. Allow keeps them from asking.") {
                rows(LaunchKind.allCases.filter { $0.mayAllow && $0 != .other })
            }
            GlassSection(symbol: "questionmark.diamond.fill", tint: DS.attention, title: "Worth a Question",
                         subtitle: "Ask or Block only. Allowing them would trust a shell or interpreter for anything.") {
                rows(LaunchKind.allCases.filter { !$0.mayAllow })
            }
            GlassSection(symbol: "folder.fill", tint: AreaAccent.launches, title: "Your Folders",
                         subtitle: "Where a script counts as yours: a repository you committed in, or a folder here for a week.") {
                folders
            }
            GlassSection(symbol: "ellipsis.circle.fill", tint: .gray, title: "Everything Else",
                         subtitle: "A new launch that is none of the above.") {
                rows([.other])
            }
            Label("Threat lists, patterns you blocked and unsigned code from temp or Downloads are always stopped. "
                  + "Your decision on a pattern comes before its kind.", systemImage: "lock.fill")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var sentence: String {
        let c = protection.launchKinds
        switch state {
        case .off: return "Launches aren't checked. Turn on Watch to see what Ask would do, kind by kind."
        case .paused: return "Nothing is checked or stopped until protection resumes."
        case .watching, .protecting:
            if mode == .strict { return "Only what's allowed runs. Kinds apply in Ask." }
            let doing = mode == .watch ? "would ask" : "asks"
            return c.allowing == 0 && c.asking == LaunchKind.allCases.count
                ? "Every new launch \(doing) about. Ask Less allows the kinds that are usually yours."
                : "A new launch nothing decided \(doing) only if its kind is set to Ask."
        }
    }

    private var facts: [StatusFact] {
        let c = protection.launchKinds, blocked = LaunchKind.allCases.count - c.asking - c.allowing
        let waiting = protection.prompts.filter { $0.area == .launches }.count
        return [
            StatusFact(symbol: "checkmark.circle", title: "Allowed kinds", value: "\(c.allowing)", detail: "run without asking"),
            StatusFact(symbol: "questionmark.circle", title: "Asking kinds", value: "\(c.asking)", detail: "ask you first"),
            StatusFact(symbol: "nosign", title: "Blocked kinds", value: "\(blocked)", detail: "stopped unasked"),
            StatusFact(symbol: "bubble.left", title: mode == .watch ? "Would ask today" : "Asked today",
                       value: protection.count(.launches, .ask).formatted(), detail: "new launches"),
            StatusFact(symbol: "hourglass", title: "Waiting for you", value: waiting == 0 ? "Nothing" : waiting.formatted(),
                       detail: "launch questions"),
        ]
    }

    private func rows(_ kinds: [LaunchKind]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(kinds.enumerated()), id: \.element) { i, kind in
                if i > 0 { Divider() }
                HStack(spacing: DS.Space.m) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(kind.title)
                        Text(kind.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: DS.Space.s)
                    Picker(kind.title, selection: Binding(get: { protection.launchKinds[kind] },
                                                          set: { protection.launchKinds[kind] = $0 })) {
                        ForEach(kind.choices, id: \.self) { Text(Self.word($0)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: kind.mayAllow ? 190 : 130)
                }
                .padding(.vertical, DS.Space.s)
            }
        }
    }

    // MARK: Your folders

    private struct FolderRow: Identifiable {
        var path: String
        var why: String
        var yours: Bool
        var byYou: Bool
        var id: String { path }
    }

    /// Yours or not by hand first, then the folders scripts ran from lately, as Hostwatch judged them.
    private var folderRows: [FolderRow] {
        let f = protection.launchFolders
        var rows = f.added.map { FolderRow(path: $0, why: "added by you", yours: true, byYou: true) }
            + f.removed.map { FolderRow(path: $0, why: "not yours, by you", yours: false, byYou: true) }
        let set = Set(rows.map(\.path))
        rows += ScriptFolders.shared.recent().filter { !set.contains($0.root) && f.decided($0.root) == nil }
            .map { FolderRow(path: $0.root, why: $0.why, yours: $0.yours, byYou: false) }
        return rows
    }

    private var folders: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            let rows = folderRows
            if rows.isEmpty {
                Text("None yet. Folders show here once a script runs from them.").font(.callout).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                        if i > 0 { Divider() }
                        folderRow(row)
                    }
                }
            }
            Button("Add Folder…", systemImage: "plus") { addFolder() }.controlSize(.small)
        }
    }

    private func folderRow(_ row: FolderRow) -> some View {
        HStack(spacing: DS.Space.m) {
            Image(systemName: row.yours ? "checkmark.circle.fill" : "questionmark.circle")
                .foregroundStyle(row.yours ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                .accessibilityLabel(row.yours ? "Yours" : "Not yours yet")
            VStack(alignment: .leading, spacing: 1) {
                Text((row.path as NSString).abbreviatingWithTildeInPath).font(DS.Face.data).lineLimit(1).truncationMode(.middle)
                Text(row.why).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: DS.Space.s)
            Group {
                if row.byYou {
                    Button(row.yours ? "Remove" : "Judge Again") { forget(row.path) }
                } else if row.yours {
                    Button("Not Mine") { protection.launchFolders.removed.append(row.path) }
                } else {
                    Button("Mine") { protection.launchFolders.added.append(row.path) }
                }
            }
            .controlSize(.small)
        }
        .padding(.vertical, DS.Space.s)
    }

    private func forget(_ path: String) {
        protection.launchFolders.added.removeAll { $0 == path }
        protection.launchFolders.removed.removeAll { $0 == path }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Add"
        panel.message = "Scripts in this folder count as yours, whatever its age."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        forget(url.path)
        protection.launchFolders.added.append(url.path)
    }

    static func word(_ v: ProtectionVerdict) -> String {
        switch v {
        case .allow: "Allow"
        case .ask: "Ask"
        case .block: "Block"
        }
    }
}
