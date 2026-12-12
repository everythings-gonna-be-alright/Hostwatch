import AppKit
import SwiftUI

/// Changes ▸ All Files: every changed file's difference in one scroll, as `git diff` and a pull request show them. A
/// file's header stays on top while you read it, a click folds it, and a file picked in the list is scrolled to.
struct AllChangesView: View {
    let files: [AgentChange]
    @ObservedObject var changes: AgentChangesState
    let folder: (AgentChange) -> String
    let showTrace: ((AgentChange) -> Void)?
    let reveal: (AgentChange) -> Void

    var body: some View {
        let shown = Array(files.prefix(AgentChangesState.allLimit))
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ForEach(shown) { c in
                        Section {
                            if !changes.folded.contains(c.id) { lines(c) }
                        } header: {
                            header(c)
                        }
                        .id(c.id)
                    }
                    if files.count > shown.count {
                        Text("\((files.count - shown.count).formatted()) more files. Pick one in the list and switch to One File.")
                            .font(.callout).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity).padding(DS.Space.l)
                    }
                }
            }
            .clearsAskBar()
            .onChange(of: changes.selected) { _, id in
                guard let id else { return }
                withAnimation(.snappy(duration: 0.3)) { proxy.scrollTo(id, anchor: .top) }
            }
        }
    }

    /// The file's line: its state, path, figures and ways onward. Opaque, as it stays over the lines that scroll under it.
    private func header(_ c: AgentChange) -> some View {
        let open = !changes.folded.contains(c.id)
        return HStack(spacing: DS.Space.s) {
            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    if open { changes.folded.insert(c.id) } else { changes.folded.remove(c.id) }
                }
            } label: {
                HStack(spacing: DS.Space.s) {
                    Image(systemName: "chevron.right").font(DS.Face.mark).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                    StateMark(state: c.state)
                    Text((c.path as NSString).lastPathComponent).font(DS.Face.data.weight(.semibold)).lineLimit(1)
                        .strikethrough(c.state == .deleted)
                    Text(folder(c)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(open ? "Fold this file" : "Show this file's changes")
            .accessibilityHint(open ? "Folds the file" : "Shows the file's changes")
            if let a = c.added, let r = c.removed { DiffStat(added: a, removed: r) }
            Spacer(minLength: DS.Space.s)
            if let showTrace {
                Button { showTrace(c) } label: { Image(systemName: "text.book.closed") }
                    .help("Show in Trace: the prompt and the tool call that wrote it").accessibilityLabel("Show in Trace")
            }
            if c.state != .deleted {
                Button { reveal(c) } label: { Image(systemName: "folder") }
                    .help("Show in Finder").accessibilityLabel("Show in Finder")
            }
        }
        .buttonStyle(.glass).controlSize(.small)
        .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder private func lines(_ c: AgentChange) -> some View {
        if let d = changes.diffs[c.id] {
            LazyVStack(alignment: .leading, spacing: 0) { ForEach(d.lines) { DiffLine(line: $0) } }
                .padding(.vertical, DS.Space.xs)
        } else {
            Text(changes.noDiffs[c.id] ?? "Reading…").font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.m)
        }
    }
}

/// Lines added and removed, as git and pull requests show them: "+12 −4", and five blocks in their proportion.
struct DiffStat: View {
    let added: Int
    let removed: Int
    /// The five blocks: off in a tight row, where the figures say enough.
    var bar = true

    /// How many of the five blocks are green, red and grey. Any change shows at least one block of its colour.
    static func blocks(added: Int, removed: Int) -> (added: Int, removed: Int, rest: Int) {
        let total = added + removed
        guard total > 0 else { return (0, 0, 5) }
        let lit = min(5, max(1, Int((Double(total) / 10).rounded(.up))))
        var green = Int((Double(added) / Double(total) * Double(lit)).rounded())
        if added > 0 { green = max(1, green) }
        if removed > 0 { green = min(green, lit - 1) }
        return (green, lit - green, 5 - lit)
    }

    var body: some View {
        HStack(spacing: 5) {
            Text("+\(added.formatted())").foregroundStyle(.green)
            Text("−\(removed.formatted())").foregroundStyle(.red)
            if bar {
                let b = Self.blocks(added: added, removed: removed)
                HStack(spacing: 1.5) {
                    ForEach(0..<5, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(i < b.added ? Color.green : i < b.added + b.removed ? Color.red : Color.secondary.opacity(0.3))
                            .frame(width: 7, height: 7)
                    }
                }
            }
        }
        .font(.caption.weight(.medium)).monospacedDigit()
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(added) lines added, \(removed) removed")
    }
}
