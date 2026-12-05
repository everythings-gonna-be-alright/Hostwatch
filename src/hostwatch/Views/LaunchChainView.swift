import AppKit
import SwiftUI

/// Show Launch Chain: who started a process, read top-down like a family tree, from launchd to the process itself.
struct LaunchChainView: View {
    let report: LaunchChainReport
    let close: () -> Void
    @StateObject private var copy = CopyState()

    /// Top to bottom: launchd (or the gap before recording), the ancestors oldest first, then the process.
    private var nodes: [Node] {
        var list: [Node] = [report.broken ? .gap : .step(LaunchStep(pid: 1, ppid: 0, path: "/sbin/launchd", args: "",
                                                                    source: .live), origin: report.origin == .launchd)]
        for (i, step) in report.steps.enumerated().reversed() {
            list.append(.step(step, origin: i == report.originIndex))
        }
        list.append(.process(report.process))
        return list
    }

    var body: some View {
        ScrollView {
            // One container for the cards' glass (DESIGN.md), spacing 0 so they never melt together.
            GlassEffectContainer(spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    header
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .protectionGlass(18)
                    VStack(alignment: .leading, spacing: 12) {
                        Label("From launchd to \(report.process.name)", systemImage: "arrow.triangle.branch").font(.headline)
                        tree
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .protectionGlass(16)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 20)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        // Soft colour for the glass to pick up, as on the Network page.
        .background { SoftBackdrop(colors: [Color.blue.opacity(0.12), Color.indigo.opacity(0.10), Color.teal.opacity(0.08)]) }
        .frame(minWidth: 480, minHeight: 320)
    }

    private var tree: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(nodes.enumerated()), id: \.offset) { i, node in
                NodeRow(node: node, last: i == nodes.count - 1, session: report.session)
            }
            if !report.earlier.isEmpty { earlier }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(nsImage: ProcessIcons.icon(report.process.path))
                .resizable()
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text("Who started \(report.process.name)")
                    .font(.title3.weight(.semibold))
                Text(report.summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            OriginTag(origin: report.origin)
        }
    }

    private var earlier: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Before that, pid \(String(report.process.pid)) ran")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(Array(report.earlier.enumerated()), id: \.offset) { _, step in
                CommandText(step.args.isEmpty ? step.path : step.args, lines: 2)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
        .padding(.leading, 38)
        .padding(.top, 4)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text("Rebuilt from what Hostwatch recorded, so it works after these processes have exited.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(copy.done ? "Copied" : "Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(report.text, forType: .string)
                copy.done = true
            }
            .buttonStyle(.glass)
            Button("Done", action: close)
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
        // A floating glass bar, as in Ask AI and Show Chain: the tree scrolls under it.
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }
}

/// "Copy" turns to "Copied" once pressed (no @State macro with the command line tools).
private final class CopyState: ObservableObject {
    @Published var done = false
}

/// One entry in the tree.
enum Node {
    case gap                                      // the chain runs into a parent started before recording
    case step(LaunchStep, origin: Bool)
    case process(LaunchStep)
}

/// A step with its icon on a connecting line, its name, pid and command line.
private struct NodeRow: View {
    let node: Node
    let last: Bool
    let session: String?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                icon.frame(width: 26, height: 26)
                if !last {
                    Rectangle()
                        .fill(.quaternary)
                        .frame(width: 1.5)
                        .frame(maxHeight: .infinity)
                        .padding(.vertical, 3)
                }
            }
            .frame(width: 26)
            content
                .padding(.bottom, last ? 0 : 14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        // This event, raised in the text colour (DESIGN.md: selection), so it stands out whatever the accent colour.
        .padding(isThisEvent ? 10 : 0)
        .background {
            if isThisEvent {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.08))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.5))
            }
        }
        .padding(.horizontal, isThisEvent ? -10 : 0)
    }

    private var isThisEvent: Bool { if case .process = node { return true } else { return false } }

    @ViewBuilder private var icon: some View {
        switch node {
        case .gap:
            Image(systemName: "questionmark.circle")
                .font(.system(size: 18))
                .foregroundStyle(.tertiary)
        case .step(let step, _), .process(let step):
            if let agent = CodingAgent.of(step.path) {
                AgentBadge(agent: agent, size: 22)
            } else {
                Image(nsImage: ProcessIcons.icon(step.path)).resizable()
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch node {
        case .gap:
            VStack(alignment: .leading, spacing: 2) {
                Text("Not recorded").font(.body.weight(.semibold)).foregroundStyle(.secondary)
                Text("This parent started before Hostwatch was recording, so the chain stops here.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.top, 4)
        case .step(let step, let origin):
            stepContent(step, origin: origin, highlight: false)
        case .process(let step):
            stepContent(step, origin: false, highlight: true)
        }
    }

    private func stepContent(_ step: LaunchStep, origin: Bool, highlight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(step.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)          // the tag marks this event: the accent colour can be graphite, grey
                Text("pid \(String(step.pid))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if origin { Tag(text: "Origin", symbol: "flag.fill") }
                if highlight { Tag(text: "This event", symbol: "smallcircle.filled.circle") }
                Spacer(minLength: 6)
                if !highlight && step.pid != 1 { SourceLabel(source: step.source) }
            }
            .padding(.top, 4)
            if !step.args.isEmpty || step.pid != 1 {
                CommandText(step.args.isEmpty ? step.path : step.args, lines: highlight ? 4 : 2)
            }
        }
    }
}

/// A command line: monospaced, selectable, a few lines at most (the tooltip and Copy keep all of it).
private struct CommandText: View {
    let text: String
    let lines: Int

    init(_ text: String, lines: Int) {
        self.text = text
        self.lines = lines
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(.secondary)
            .lineLimit(lines)
            .truncationMode(.middle)
            .textSelection(.enabled)
            .help(text)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Where a step came from, from most to least sure.
private struct SourceLabel: View {
    let source: LaunchStep.Source

    var body: some View {
        let (symbol, text, help): (String, String, String) = switch source {
        case .launch: ("record.circle", "Recorded launch", "Hostwatch saw this process start.")
        case .list: ("list.bullet", "Process list", "From the list of processes Hostwatch records once a minute.")
        case .live: ("dot.radiowaves.left.and.right", "Running now",
                     "Still running. A pid can be reused, so this is the least sure source.")
        }
        Label(text, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)
            .help(help)
    }
}

/// Raised in the text colour, at full strength (DESIGN.md: never the accent colour, which can be graphite and
/// made "Origin" grey on grey).
private struct Tag: View {
    let text: String
    let symbol: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.primary.opacity(0.14)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.5))
    }
}

/// The origin as a tag in the header.
private struct OriginTag: View {
    let origin: ProcessOrigin

    var body: some View {
        let (symbol, text): (String, String) = switch origin {
        case .agent: ("sparkles", "AI agent")
        case .terminal: ("terminal", "Terminal")
        case .app: ("app", "App")
        case .launchd: ("gearshape", "macOS")
        case .scheduled: ("clock", "Scheduled")
        case .ssh: ("network", "Remote login")
        case .other: ("cpu", "Program")
        case .unknown: ("questionmark", "Unknown")
        }
        Label(text, systemImage: symbol)
            .font(.callout.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.primary.opacity(0.14)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.5))
    }
}

/// "Started by Claude Code": the launch chain in one card, for a question panel. The origin's sentence, the chain as
/// a breadcrumb from the origin down to the program (the middle folded when it's long), and what the program runs.
struct LaunchChainStrip: View {
    let report: LaunchChainReport

    private var crumbs: [LaunchStep?] { report.trail }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(report.summary).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 4) {
                ForEach(Array(crumbs.enumerated()), id: \.offset) { i, step in
                    if i > 0 { Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary) }
                    if let step { crumb(step, last: i == crumbs.count - 1) } else { Text("…").foregroundStyle(.secondary) }
                }
            }
            .lineLimit(1)
            if let cause = report.cause {
                // Why it runs at all: the command it came from, then its own.
                command("\(cause.name) ran", cause.args)
                command("\(report.process.name) runs", own)
            } else {
                FullCommand(text: own)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    private var own: String { report.process.args.isEmpty ? report.process.path : report.process.args }

    private func command(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.tertiary)
            FullCommand(text: text)
        }
    }

    private func crumb(_ step: LaunchStep, last: Bool) -> some View {
        HStack(spacing: 4) {
            if let agent = CodingAgent.of(step.path) {
                AgentBadge(agent: agent, size: 14)
            } else {
                Image(nsImage: ProcessIcons.icon(step.path)).resizable().frame(width: 14, height: 14)
            }
            // An agent's binary is named by its version ("2.1.318"): its name says more.
            Text(CodingAgent.of(step.path)?.title ?? step.name)
                .font(.caption.weight(last ? .semibold : .regular)).foregroundStyle(last ? .primary : .secondary)
        }
        .help("\(step.path) (pid \(step.pid))")
    }
}

extension LaunchChainReport {
    /// Origin first, the program last: at most the origin, the two nearest parents and the program. nil is a "…" for
    /// the steps left out between.
    var trail: [LaunchStep?] {
        let ancestors = Array(steps.reversed())                     // oldest first
        let from = originIndex.map { steps.count - 1 - $0 } ?? 0
        var shown = Array(ancestors[min(from, ancestors.count)...])
        var out: [LaunchStep?] = []
        if shown.count > 3 { out = [shown.first, nil]; shown = Array(shown.suffix(2)) }
        return out + shown.map { Optional($0) } + [process]
    }
}

/// Who started it, for a question's facts: the sentence, the trail from the origin down to the program as a column
/// (each one started the next), and the command lines.
struct LaunchChainColumn: View {
    let report: LaunchChainReport

    var body: some View {
        let trail = report.trail
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Text(report.summary).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(trail.enumerated()), id: \.offset) { i, step in
                    if i > 0 {
                        Rectangle().fill(.separator).frame(width: 1.5, height: 8).padding(.leading, 8.25)
                    }
                    row(step, last: i == trail.count - 1)
                }
            }
            if let cause = report.cause {
                command("\(cause.name) ran", cause.args)
                command("\(report.process.name) runs", own)
            } else {
                FullCommand(text: own)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var own: String { report.process.args.isEmpty ? report.process.path : report.process.args }

    private func command(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.tertiary)
            FullCommand(text: text)
        }
    }

    @ViewBuilder private func row(_ step: LaunchStep?, last: Bool) -> some View {
        HStack(spacing: DS.Space.s) {
            if let step {
                if let agent = CodingAgent.of(step.path) {
                    AgentBadge(agent: agent, size: 18)
                } else {
                    Image(nsImage: ProcessIcons.icon(step.path)).resizable().frame(width: 18, height: 18)
                }
                // An agent's binary is named by its version ("2.1.318"): its name says more.
                Text(CodingAgent.of(step.path)?.title ?? step.name)
                    .font(.callout.weight(last ? .semibold : .regular)).foregroundStyle(last ? .primary : .secondary)
            } else {
                Image(systemName: "ellipsis").frame(width: 18).foregroundStyle(.tertiary)
                Text("and more").font(.callout).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 1)
        .help(step.map { "\($0.path) (pid \($0.pid))" } ?? "")
        .accessibilityElement(children: .combine)
    }
}

/// A command line you can read whole, for question panels: up to three lines as it is, then Show Full Command opens
/// all of it in a box that scrolls, with Copy. Cutting it in the middle hid the part that mattered.
struct FullCommand: View {
    let text: String
    @StateObject private var expand = ExpandState()
    @StateObject private var copied = ExpandState()

    /// Long enough to need more than three lines at this size in a question panel.
    private var isLong: Bool { text.count > 180 || text.filter { $0 == "\n" }.count > 2 }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Group {
                if expand.open {
                    ScrollView {
                        command.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 150)
                } else {
                    command.lineLimit(isLong ? 3 : nil).truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // For a long command only: two small round glass buttons in its corner. A short one is selectable text.
            if isLong {
              HStack(spacing: 4) {
                corner(expand.open ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                       label: expand.open ? "Show Less" : "Show Full Command") {
                    withAnimation(.snappy(duration: 0.2)) { expand.open.toggle() }
                }
                corner(copied.open ? "checkmark" : "doc.on.doc", label: "Copy Command") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied.open = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied.open = false }
                }
              }
            }
        }
    }

    private var command: some View {
        Text(text)
            .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func corner(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 22, height: 22)
                .contentShape(Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .help(label)
        .accessibilityLabel(label)
    }
}
