import AppKit
import SwiftUI

/// Files a session changed, read from the disk and git in the background.
@MainActor
final class AgentChangesState: ObservableObject {
    @Published private(set) var changes: [AgentChange] = []
    /// The first look at this session isn't done yet.
    @Published private(set) var looking = true
    @Published var selected: String?
    /// You picked the file here: the other views open on it. The first one is only picked for you.
    private(set) var yours = false
    /// A file to select once the list is read.
    private var wish: String?
    /// Build output and files back as they were: folded.
    @Published var quietOpen = false
    @Published private(set) var diff: LineDiff?
    /// Why there is no difference to show, in words.
    @Published private(set) var noDiff: String?
    private var session: Int?

    func pick(_ id: String?) { selected = id; yours = id != nil }
    func show(_ path: String) { wish = path }

    /// What the next look reads, and the looks in progress.
    private var next: (writes: [AgentWrite], session: AgentSession)?
    private var looks: Task<Void, Never>?

    /// Looks at these files, again whenever it is told of new ones while one look runs. A look is never cut short by
    /// the next: a busy agent writes several times a second, and the list stayed empty for as long as it worked.
    func follow(_ writes: [AgentWrite], session s: AgentSession, pause: TimeInterval = 2) {
        if session != s.id {
            looks?.cancel(); looks = nil
            session = s.id; changes = []; looking = true; selected = nil; yours = false; diff = nil; noDiff = nil
        }
        grant()
        next = (writes, s)
        guard looks == nil else { return }
        looks = Task { [weak self] in
            while let self, let n = self.next {
                self.next = nil
                let began = Date()
                await self.load(n.writes, session: n.session)
                // Git runs for each look: the more it takes, the longer the rest, up to ten seconds. A look slowed by a
                // busy Mac must not leave the list old for minutes.
                try? await Task.sleep(for: .seconds(min(max(pause, Date().timeIntervalSince(began) * 5), pause * 5)))
                if Task.isCancelled { return }
            }
            self?.looks = nil
        }
    }

    private func load(_ writes: [AgentWrite], session s: AgentSession) async {
        let project = s.cwd, since = s.started
        let found = await Task.detached(priority: .userInitiated) { AgentChanges.resolve(writes, project: project, since: since) }.value
        guard !Task.isCancelled, session == s.id else { return }
        if found != changes { changes = found }
        looking = false
        grant()
        if selected.map({ id in !found.contains { $0.id == id } }) ?? true {
            selected = found.first { $0.state != .same && $0.state != .ignored }?.id
        }
    }

    private func grant() {
        guard let path = wish, changes.contains(where: { $0.path == path }) else { return }
        if let c = changes.first(where: { $0.path == path }), c.state == .same || c.state == .ignored { quietOpen = true }
        selected = path
        wish = nil
    }

    func loadDiff(_ c: AgentChange?) async {
        guard let c else { diff = nil; noDiff = nil; return }
        let (made, why) = await Task.detached(priority: .userInitiated) { Self.diff(c) }.value
        guard !Task.isCancelled else { return }
        if made != diff { diff = made }
        noDiff = why
    }

    nonisolated static func diff(_ c: AgentChange, git: GitReader? = GitReader()) -> (LineDiff?, String?) {
        var old = Data()
        if let repo = c.repo, let base = c.base, c.state == .edited || c.state == .deleted {
            guard let data = git?.contents(String(c.path.dropFirst(repo.count + 1)), at: base, in: repo) else { return (nil, "Git has no earlier version to compare with.") }
            old = data
        } else if c.state == .edited {
            return (nil, "This file isn't in a git repository, so there is no earlier version to compare with.")
        }
        var new = Data()
        if c.state != .deleted {
            guard let data = AgentChanges.contents(c.path) else { return (nil, "The file is too large to show, or can't be read.") }
            new = data
        } else if c.repo == nil {
            return (nil, "The file is gone, and it wasn't in a git repository.")
        }
        guard old.count <= AgentChanges.sizeLimit, let d = LineDiff.make(old: old, new: new, name: c.path) else { return (nil, "Not a text file, or too long to compare.") }
        return d.lines.isEmpty ? (nil, "The same text as before.") : (d, nil)
    }
}

/// What a session changed: its files, those outside the project first, and the difference beside them.
struct AgentChangesView: View {
    let session: AgentSession
    let writes: [AgentWrite]
    let revision: Int
    let filter: String
    @ObservedObject var state: AgentsState
    @ObservedObject var changes: AgentChangesState
    let showTrace: ((AgentChange) -> Void)?

    private func matches(_ c: AgentChange) -> Bool { filter.isEmpty || c.path.localizedCaseInsensitiveContains(filter) }

    var body: some View {
        let all = changes.changes.filter(matches)
        let main = all.filter { $0.state != .same && $0.state != .ignored }
        let quiet = all.filter { $0.state == .same || $0.state == .ignored }
        Group {
            if all.isEmpty {
                empty.frame(maxWidth: .infinity, maxHeight: .infinity).listCard()
            } else {
                HStack(alignment: .top, spacing: DS.Space.s) {
                    files(main, quiet).frame(width: 340).frame(maxHeight: .infinity).listCard()
                    detail(all.first { $0.id == changes.selected }).frame(maxWidth: .infinity, maxHeight: .infinity).listCard()
                }
            }
        }
        .onChange(of: "\(session.id)|\(writes.count)|\(revision)", initial: true) { changes.follow(writes, session: session) }
        .task(id: diffKey(all)) { await changes.loadDiff(all.first { $0.id == changes.selected }) }
    }

    private func diffKey(_ all: [AgentChange]) -> String {
        all.first { $0.id == changes.selected }.map { "\($0.id)|\($0.state.rawValue)|\($0.write.last)" } ?? ""
    }

    @ViewBuilder private var empty: some View {
        VStack(spacing: DS.Space.s) {
            if changes.looking, !writes.isEmpty {
                ProgressView().controlSize(.small)
                Text("Looking at its files…").font(.callout).foregroundStyle(.secondary)
            } else {
                Text(filter.isEmpty ? "No files changed" : "No changed file matches").font(.headline)
                Text(filter.isEmpty ? "Files it creates, edits or deletes show here. Caches, temporary files and git's own files are left out."
                     : "Clear the search to see every file.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
            }
        }
        .padding(DS.Space.xl)
    }

    // MARK: Files

    private func files(_ main: [AgentChange], _ quiet: [AgentChange]) -> some View {
        let outside = main.filter(\.outside), inside = main.filter { !$0.outside }
        return List(selection: Binding(get: { changes.selected }, set: { changes.pick($0) })) {
            if !outside.isEmpty {
                Section { ForEach(outside) { row($0) } } header: { heading("Outside the Project", outside.count, attention: true) }
            }
            if !inside.isEmpty {
                Section { ForEach(inside) { row($0) } } header: { heading("In the Project", inside.count) }
            }
            if !quiet.isEmpty {
                Section {
                    if changes.quietOpen { ForEach(quiet) { row($0) } }
                } header: {
                    Button { changes.quietOpen.toggle() } label: {
                        HStack(spacing: DS.Space.xs) {
                            Image(systemName: "chevron.right").font(DS.Face.mark).rotationEffect(.degrees(changes.quietOpen ? 90 : 0))
                            heading("Ignored by Git or Unchanged", quiet.count)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Build output and dependencies, and files that are back as they were")
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .clearsAskBar()
    }

    private func heading(_ title: String, _ n: Int, attention: Bool = false) -> some View {
        HStack(spacing: DS.Space.xs) {
            if attention { Image(systemName: "folder.fill").foregroundStyle(DS.attention) }
            Text(title)
            Text(n.formatted()).monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.caption.weight(.semibold))
    }

    private func row(_ c: AgentChange) -> some View {
        HStack(spacing: DS.Space.s) {
            StateMark(state: c.state)
            VStack(alignment: .leading, spacing: 0) {
                Text((c.path as NSString).lastPathComponent).font(.callout).lineLimit(1).truncationMode(.middle)
                    .strikethrough(c.state == .deleted)
                Text(folder(c)).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
            Spacer(minLength: 0)
        }
        .tag(c.id)
        .help("\(StateMark.words(c.state)): \(AgentActivity.shortPath(c.path))")
        .contextMenu {
            Button("Show in Finder") { reveal(c) }.disabled(c.state == .deleted)
            Button("Copy Path") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(c.path, forType: .string) }
        }
    }

    private func folder(_ c: AgentChange) -> String {
        let dir = (c.path as NSString).deletingLastPathComponent
        if !c.outside, dir == session.cwd { return session.project }
        if !c.outside, dir.hasPrefix(session.cwd + "/") { return String(dir.dropFirst(session.cwd.count + 1)) }
        return AgentActivity.shortPath(dir)
    }

    private func reveal(_ c: AgentChange) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: c.path)]) }

    // MARK: The difference

    @ViewBuilder private func detail(_ c: AgentChange?) -> some View {
        if let c {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: DS.Space.s) {
                    StateMark(state: c.state)
                    Text(AgentActivity.shortPath(c.path)).font(DS.Face.dataLarge).lineLimit(1).truncationMode(.middle)
                        .textSelection(.enabled)
                    if let d = changes.diff {
                        Text("+\(d.added)").foregroundStyle(.green).font(.caption).monospacedDigit()
                        Text("−\(d.removed)").foregroundStyle(.red).font(.caption).monospacedDigit()
                    }
                    Spacer(minLength: DS.Space.s)
                    Text("\(c.write.program) · \(Date(timeIntervalSince1970: c.write.last).formatted(date: .omitted, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary).fixedSize()
                    if let showTrace { Button("Show in Trace") { showTrace(c) }.help("The prompt and the tool call that wrote it") }
                    if c.state != .deleted { Button("Show in Finder") { reveal(c) } }
                }
                .buttonStyle(.glass).controlSize(.small)
                .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s)
                Divider()
                if let d = changes.diff {
                    ScrollView { LazyVStack(alignment: .leading, spacing: 0) { ForEach(d.lines) { DiffLine(line: $0) } }.padding(.vertical, DS.Space.xs) }
                        .clearsAskBar()
                } else {
                    Text(changes.noDiff ?? "Reading…").font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        } else {
            Text("Select a file to see what changed in it.").font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// A letter in a tile, as code editors mark files: A, M, D.
private struct StateMark: View {
    let state: AgentChange.State

    var body: some View {
        let (symbol, color): (String, Color) = switch state {
        case .created: ("plus", .green)
        case .edited: ("pencil", .blue)
        case .deleted: ("minus", .red)
        case .same: ("equal", .secondary)
        case .ignored: ("eye.slash", .secondary)
        }
        SymbolTile(symbol: symbol, color: color, size: 18)
            .help(Self.words(state)).accessibilityLabel(Self.words(state))
    }

    static func words(_ s: AgentChange.State) -> String {
        switch s {
        case .created: "Created"
        case .edited: "Edited"
        case .deleted: "Deleted"
        case .same: "Back as it was"
        case .ignored: "Ignored by git"
        }
    }
}

private struct DiffLine: View {
    let line: LineDiff.Line

    /// Its code in colour, the changed words on a stronger ground than the line's.
    static func inked(_ line: LineDiff.Line) -> AttributedString {
        var text = AttributedString(line.text)
        let bytes = line.text.utf8
        func stretch(_ r: Range<Int>) -> Range<AttributedString.Index>? {
            guard r.upperBound <= bytes.count else { return nil }
            let a = bytes.index(bytes.startIndex, offsetBy: r.lowerBound), b = bytes.index(a, offsetBy: r.count)
            guard let from = AttributedString.Index(a, within: text), let to = AttributedString.Index(b, within: text) else { return nil }
            return from..<to
        }
        for s in line.ink { if let r = stretch(s.range) { text[r].foregroundColor = DS.Code.color(s.kind) } }
        let ground = line.kind == .added ? Color.green.opacity(0.34) : Color.red.opacity(0.34)
        for m in line.marks { if let r = stretch(m) { text[r].backgroundColor = ground } }
        return text
    }

    var body: some View {
        if line.kind == .gap {
            Text(line.text).font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).padding(.vertical, 3).background(DS.insetFill)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                Text("\(line.number)").foregroundStyle(.tertiary).frame(width: 44, alignment: .trailing)
                Text(line.kind == .added ? "+" : line.kind == .removed ? "−" : " ").foregroundStyle(.secondary)
                Text(Self.inked(line)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .font(DS.Face.data)
            .padding(.trailing, DS.Space.s).padding(.vertical, 1)
            .background(line.kind == .added ? Color.green.opacity(0.14) : line.kind == .removed ? Color.red.opacity(0.14) : .clear)
            .accessibilityLabel((line.kind == .added ? "Added: " : line.kind == .removed ? "Removed: " : "") + line.text)
        }
    }
}
