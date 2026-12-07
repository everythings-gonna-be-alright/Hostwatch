import SwiftUI

// A story told as steps on a line: a node per step, the line joining them, the step's content beside its node.
// Events ▸ Agents ▸ Trace uses it for a turn's reasoning, replies and tool calls. Any list of things that happened
// one after another can (DESIGN.md §11).

/// One step on the rail. The line runs through the whole height, except above the first node and below the last.
struct RailStep<Content: View>: View {
    let symbol: String
    var tint: Color = .secondary
    /// Drawn as a ring, not a filled tile: a quieter step (reasoning).
    var quiet = false
    var isFirst = false
    var isLast = false
    /// A step that needs a look: the node turns to the attention colour, with its own icon.
    var attention = false
    /// Happening now: the node pulses (a running agent's last step).
    var pulsing = false
    @ViewBuilder var content: Content

    static var node: CGFloat { 22 }

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            nodeView
                .frame(width: Self.node)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(alignment: .top) {
                    VStack(spacing: 0) {
                        Rectangle().fill(isFirst ? Color.clear : Color.primary.opacity(0.14)).frame(width: 1.5, height: Self.node / 2)
                        Color.clear.frame(height: 0)
                        Rectangle().fill(isLast ? Color.clear : Color.primary.opacity(0.14)).frame(width: 1.5)
                    }
                }
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, isLast ? 0 : DS.Space.m)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var nodeView: some View {
        let color = attention ? DS.attention : tint
        return Image(systemName: attention ? "exclamationmark.triangle.fill" : symbol)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(quiet && !attention ? Color.secondary : color)
            .symbolEffect(.pulse, options: .repeating, isActive: pulsing)
            .frame(width: Self.node, height: Self.node)
            .background {
                if quiet && !attention {
                    Circle().strokeBorder(Color.primary.opacity(0.2), lineWidth: 1).background(Circle().fill(.background))
                } else {
                    Circle().fill(.background).overlay(Circle().fill(color.opacity(0.18)))
                }
            }
            .accessibilityHidden(true)
    }
}

/// Text that shows its first lines and opens to the whole on a click: long prompts, reasoning, replies.
/// `open` is held by the caller, so a lazy list that rebuilds the row keeps it.
struct ExpandableText: View {
    let text: String
    var lines = 3
    var font: Font = .body
    var italic = false
    var monospaced = false
    let open: Bool
    let toggle: () -> Void

    /// Long enough that the first lines may not hold it: then the row offers More.
    private var long: Bool { text.count > lines * 90 || text.filter { $0 == "\n" }.count >= lines }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text)
                .font(monospaced ? .system(size: 11, design: .monospaced) : font)
                .italic(italic)
                .lineLimit(open ? nil : lines)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if long {
                Button(action: toggle) {
                    Label(open ? "Less" : "More", systemImage: open ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.medium))
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(.secondary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(open ? "Show the first lines only" : "Show all of it")
            }
        }
    }
}

/// A model reply's tokens as a quiet figure. A step shows what it read (the conversation so far) and wrote, a total
/// what it all came to. The help spells it out, cache included.
struct TokenTag: View {
    let usage: TokenUsage
    var total = false

    var body: some View {
        Text(total ? "\(TokenUsage.short(usage.total)) tokens"
                   : "in \(TokenUsage.short(usage.context)) · out \(TokenUsage.short(usage.output))")
            .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Capsule().fill(Color.primary.opacity(0.05)))
            .fixedSize()
            .help(Self.words(usage, total: total))
            .accessibilityLabel(Self.words(usage, total: total))
    }

    static func words(_ u: TokenUsage, total: Bool) -> String {
        let f = { (n: Int) in n.formatted() }
        return (total ? "\(f(u.total)) tokens in all. " : "")
            + "Read \(f(u.context)) tokens: \(f(u.cacheRead)) from the cache, \(f(u.cacheWrite)) written to it, "
            + "\(f(u.input)) new. Wrote \(f(u.output))."
    }
}

/// A child under its parent, as in a tree: an elbow from a line down the left, the line going on to the next child.
/// The last child ends the line at its elbow. Tool calls under the reply that made them.
struct BranchRow<Content: View>: View {
    var isLast = false
    @ViewBuilder var content: Content

    /// Where the elbow meets the row: the middle of its first line.
    static var elbow: CGFloat { 11 }
    private var line: Color { Color.primary.opacity(0.14) }

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            Color.clear.frame(width: 12).frame(maxHeight: .infinity)
                .overlay(alignment: .topLeading) {
                    VStack(spacing: 0) {
                        Rectangle().fill(line).frame(width: 1.5, height: Self.elbow)
                        Rectangle().fill(isLast ? Color.clear : line).frame(width: 1.5)
                    }
                }
                .overlay(alignment: .topLeading) {
                    Rectangle().fill(line).frame(width: 11, height: 1.5).offset(y: Self.elbow - 0.75)
                }
                .accessibilityHidden(true)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, isLast ? 0 : 2)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

