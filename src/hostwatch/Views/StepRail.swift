import SwiftUI

// A story told as steps on a line: a node per step, the line joining them, the step's content beside its node.
// Events ▸ Agents ▸ Trace uses it for a turn's reasoning, replies and tool calls. Any list of things that happened
// one after another can (DESIGN.md §11).

/// One step on the rail. The line runs through the whole height, except above the first node and below the last, and
/// breaks at each mark so it never shows through one. With `time`, a column on the left says when the step happened:
/// read down, the time runs on, and the last step's arrow says where the story is heading.
struct RailStep<Content: View>: View {
    let symbol: String
    var tint: Color = .secondary
    /// A small dot, not a tile: a step in passing (routine reading folded, reasoning alone).
    var quiet = false
    var isFirst = false
    var isLast = false
    /// A step that needs a look: the node turns to the attention colour, with its own icon.
    var attention = false
    /// Happening now: the node pulses (a running agent's last step).
    var pulsing = false
    /// When, in the time column ("+1:40", "now"). Nil: no column. Empty: the column, blank.
    var time: String? = nil
    @ViewBuilder var content: Content

    static var node: CGFloat { 22 }
    /// The time column's width: "+12:05" in small digits.
    static var gutter: CGFloat { 44 }
    private static var dot: CGFloat { 8 }
    private var mark: CGFloat { quiet && !attention ? Self.dot : Self.node }
    private var line: Color { Color.primary.opacity(0.2) }

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.s) {
            if let time {
                Text(time)
                    .font(.caption2.weight(time == "now" ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(time == "now" ? .secondary : .tertiary)
                    .lineLimit(1)
                    .frame(width: Self.gutter, height: Self.node, alignment: .trailing)
            }
            nodeView
                .frame(width: Self.node, height: Self.node)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(alignment: .top) {
                    VStack(spacing: 0) {
                        Rectangle().fill(isFirst ? Color.clear : line).frame(width: 1.5, height: (Self.node - mark) / 2)
                        Color.clear.frame(height: mark)
                        Rectangle().fill(isLast ? Color.clear : line).frame(width: 1.5)
                    }
                }
                .overlay(alignment: .top) {
                    // Where the story is heading: an arrowhead into the last step.
                    if isLast && !isFirst {
                        Image(systemName: "arrowtriangle.down.fill").font(.system(size: 6)).foregroundStyle(line)
                            .offset(y: (Self.node - mark) / 2 - 7)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.trailing, DS.Space.m - DS.Space.s)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, isLast ? 0 : DS.Space.m)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var nodeView: some View {
        let color = attention ? DS.attention : tint
        if quiet && !attention {
            Circle().fill(Color.secondary.opacity(0.55)).frame(width: Self.dot, height: Self.dot)
                .accessibilityHidden(true)
        } else {
            Image(systemName: attention ? "exclamationmark.triangle.fill" : symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(color)
                .symbolEffect(.pulse, options: .repeating, isActive: pulsing)
                .frame(width: Self.node, height: Self.node)
                .background(Circle().fill(color.opacity(0.16)))
                .overlay(Circle().strokeBorder(color.opacity(0.22), lineWidth: 0.5))
                .accessibilityHidden(true)
        }
    }
}

/// When a step happened after its start, as the rail's time column shows it: "+0:12", "+1:40", "+62:05".
func railTime(_ seconds: Double) -> String {
    let t = Int(max(0, seconds))
    return "+\(t / 60):" + String(format: "%02d", t % 60)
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

