import AppKit
import SwiftUI

/// Pills, tags and marks for the AppKit event list, drawn once per look and reused as images.
/// source: docs/adr/0010-appkit-event-list.md
@MainActor
final class BadgeImages {
    static let shared = BadgeImages()

    private var cache: [String: NSImage] = [:]
    private var symbols: [String: NSImage] = [:]
    private var appearance = ""

    /// The image for `key` in the current appearance, rendering `make()` the first time.
    func image<V: View>(_ key: String, _ make: () -> V) -> NSImage {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let look = dark ? "dark" : "light"
        if look != appearance { cache.removeAll(); appearance = look }
        if cache.count > 2000 { cache.removeAll() }      // badge texts vary: never let the cache grow without end
        if let hit = cache[key] { return hit }
        let renderer = ImageRenderer(content: make().environment(\.colorScheme, dark ? .dark : .light))
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        let image = renderer.nsImage ?? NSImage(size: .zero)
        cache[key] = image
        return image
    }

    /// An SF Symbol at a size and weight (tinting is the image view's).
    func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight = .regular) -> NSImage {
        let key = "\(name)|\(size)|\(weight.rawValue)"
        if let hit = symbols[key] { return hit }
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
            ?? NSImage(size: .zero)
        symbols[key] = image
        return image
    }

    func statusPill(_ status: SignatureStatus) -> NSImage { image("status:\(status.rawValue)") { StatusPill(status: status) } }
    func knownBadPill() -> NSImage { image("knownbad") { KnownBadPill() } }
    func knownBadTag(_ detail: String) -> NSImage { image("knownbadtag") { KnownBadTag(detail: detail) } }
    func vital(_ badge: ProcessVitals.Badge) -> NSImage { image("vital:\(badge)") { VitalBadgeView(badge: badge) } }
    func fileMode(_ mode: String) -> NSImage { image("mode:\(mode)") { FileModeIcon(mode: mode) } }
    func proto(_ proto: String) -> NSImage { image("proto:\(proto)") { ProtocolTag(proto: proto) } }
    func agent(_ agent: CodingAgent, size: CGFloat, tinted: Bool = false) -> NSImage {
        image("agent:\(agent):\(size):\(tinted)") { AgentBadge(agent: agent, size: size, tinted: tinted) }
    }
    func kindTile(_ kind: EventKind) -> NSImage { image("kindtile:\(kind.rawValue)") { KindTile(kind: kind) } }
    func capsule(count: Int, noun: String) -> NSImage { image("count:\(count):\(noun)") { CountCapsule(count: count, noun: noun) } }
    func plainMark() -> NSImage {
        image("plainmark") { RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.quaternary).frame(width: 16, height: 16) }
    }
}

/// One cell: up to three images, then a label. Views are kept and hidden rather than made per row.
final class EventCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("event")
    private let stack = NSStackView()
    private let icons = (0..<3).map { _ in NSImageView() }
    private let label = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        clipsToBounds = true                             // a column too narrow cuts its content, never the next column's
        stack.orientation = .horizontal
        stack.spacing = 5
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        for icon in icons {
            icon.imageScaling = .scaleNone
            icon.setContentHuggingPriority(.required, for: .horizontal)
            icon.setContentCompressionResistancePriority(.required, for: .horizontal)
            stack.addArrangedSubview(icon)
        }
        label.lineBreakMode = .byTruncatingTail
        label.usesSingleLineMode = true
        label.maximumNumberOfLines = 1
        label.cell?.truncatesLastVisibleLine = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        stack.addArrangedSubview(label)
        addSubview(stack)
        // The right edge gives way first: when the images don't fit, a required right edge broke the left one,
        // so the row slid left and a marker overlapped the status pill.
        let trailing = stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -2)
        trailing.priority = .defaultHigh
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            trailing,
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        textField = label
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    struct Icon {
        var image: NSImage
        var tint: NSColor? = nil
        var toolTip: String? = nil
    }

    func set(icons: [Icon] = [], text: String? = nil, color: NSColor = .labelColor, font: NSFont,
             truncation: NSLineBreakMode = .byTruncatingTail, toolTip: String? = nil) {
        for (i, view) in self.icons.enumerated() {
            if i < icons.count {
                view.image = icons[i].image
                view.contentTintColor = icons[i].tint
                view.toolTip = icons[i].toolTip
                view.isHidden = false
            } else {
                view.isHidden = true
            }
        }
        label.isHidden = text == nil
        // One line per row: a multi-line command (a shell script) drew shifted up and clipped, so its line breaks
        // show as ⏎ (the tooltip keeps the whole text).
        label.stringValue = (text ?? "").contains(where: \.isNewline)
            ? (text ?? "").split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }.joined(separator: " ⏎ ")
            : text ?? ""
        label.textColor = color
        label.font = font
        label.lineBreakMode = truncation
        label.toolTip = toolTip
        self.toolTip = nil
    }
}

/// A plain row whose selection is Liquid Glass, as the window's tab bar (DESIGN.md: selection, not the accent colour:
/// the system's accent fill isn't Liquid Glass, and with a graphite accent it was grey). The text keeps its colours.
/// Several rows selected together are one block (`SelectionRun`): a lens per row stacked into a grey wall in which
/// you couldn't tell selected from not.
final class GlassRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("glassrow")
    /// The selection: real Liquid Glass behind the row's cells, as the tab bar's lens, a little larger than a stripe.
    private var lens: NSGlassEffectView?

    override var isSelected: Bool {
        didSet { if isSelected != oldValue { updateLens() } }
    }
    override var isPreviousRowSelected: Bool {
        didSet { if isPreviousRowSelected != oldValue { updateLens() } }
    }
    override var isNextRowSelected: Bool {
        didSet { if isNextRowSelected != oldValue { updateLens() } }
    }

    /// One row alone gets the lens. In a run the block is drawn (`drawSelection`), with no lens.
    private var alone: Bool { isSelected && !isPreviousRowSelected && !isNextRowSelected }

    private func updateLens() {
        needsDisplay = true
        guard alone else { lens?.removeFromSuperview(); lens = nil; return }
        guard lens == nil else { return }
        let glass = NSGlassEffectView(frame: bounds.insetBy(dx: 6, dy: -1))
        glass.cornerRadius = 8
        glass.autoresizingMask = [.width, .height]
        addSubview(glass, positioned: .below, relativeTo: nil)
        lens = glass
    }

    override func layout() {
        super.layout()
        lens?.frame = bounds.insetBy(dx: 6, dy: -1)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        if !alone { lens?.removeFromSuperview(); lens = nil }
    }

    /// A run of selected rows: one block in the selection fill, rounded only at its ends, outlined round the whole run
    /// and with one mark down its leading edge, the same on every row whatever its indent. A filled tile alone read as
    /// a group's band.
    override func drawSelection(in dirtyRect: NSRect) {
        guard isSelected, !alone else { return }
        // The run's first row is on top on screen: maxY, or minY in a flipped view.
        let first = !isPreviousRowSelected, last = !isNextRowSelected
        let run = isFlipped ? SelectionRun(top: last, bottom: first) : SelectionRun(top: first, bottom: last)
        let block = run.rect(in: bounds)
        NSColor.labelColor.withAlphaComponent(SelectionRun.fill).setFill()
        run.path(block).fill()
        NSColor.labelColor.withAlphaComponent(SelectionRun.edge).setStroke()
        let edge = run.outline(block.insetBy(dx: 0.5, dy: 0))
        edge.lineWidth = 1
        edge.stroke()
        NSColor.labelColor.withAlphaComponent(SelectionRun.mark).setFill()
        let low: CGFloat = run.bottom ? 7 : 0, high: CGFloat = run.top ? 7 : 0
        NSBezierPath(roundedRect: NSRect(x: block.minX + 4, y: block.minY + low, width: 3, height: block.height - low - high),
                     xRadius: 1.5, yRadius: 1.5).fill()
    }

    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    /// Nothing of its own: the table draws the ground and the stripes under the rows (OutlineView.drawBackground). A
    /// row view fills itself with the table's ground colour and hid the stripes.
    override func drawBackground(in dirtyRect: NSRect) {}
}

/// Where a row stands in a run of selected rows, and the block's shape, with `top` meaning the maxY edge.
struct SelectionRun {
    var top: Bool
    var bottom: Bool
    /// `DS.selectionFill`'s strength, the outline's and the leading mark's: all in the text colour, as all selection
    /// here (never the accent, which can be graphite).
    static let fill: CGFloat = 0.16
    static let edge: CGFloat = 0.4
    static let mark: CGFloat = 0.8

    /// The row's part of the block: inset at the sides as the lens is, a gap only where the run starts or ends.
    func rect(in bounds: NSRect) -> NSRect {
        let gapTop: CGFloat = top ? 1 : 0, gapBottom: CGFloat = bottom ? 1 : 0
        return NSRect(x: bounds.minX + 6, y: bounds.minY + gapBottom, width: bounds.width - 12,
                      height: bounds.height - gapTop - gapBottom)
    }

    /// The run's edge without the lines where rows join: down both sides, across only at the run's ends.
    func outline(_ r: NSRect, radius: CGFloat = 8) -> NSBezierPath {
        let p = NSBezierPath()
        let tr = top ? radius : 0, br = bottom ? radius : 0
        p.move(to: NSPoint(x: r.minX, y: r.minY + br))
        p.line(to: NSPoint(x: r.minX, y: r.maxY - tr))
        if top {
            p.appendArc(withCenter: NSPoint(x: r.minX + tr, y: r.maxY - tr), radius: tr, startAngle: 180, endAngle: 90, clockwise: true)
            p.line(to: NSPoint(x: r.maxX - tr, y: r.maxY))
            p.appendArc(withCenter: NSPoint(x: r.maxX - tr, y: r.maxY - tr), radius: tr, startAngle: 90, endAngle: 0, clockwise: true)
        } else {
            p.move(to: NSPoint(x: r.maxX, y: r.maxY))
        }
        p.line(to: NSPoint(x: r.maxX, y: r.minY + br))
        if bottom {
            p.appendArc(withCenter: NSPoint(x: r.maxX - br, y: r.minY + br), radius: br, startAngle: 0, endAngle: -90, clockwise: true)
            p.line(to: NSPoint(x: r.minX + br, y: r.minY))
            p.appendArc(withCenter: NSPoint(x: r.minX + br, y: r.minY + br), radius: br, startAngle: 270, endAngle: 180, clockwise: true)
        }
        return p
    }

    /// Rounded at the run's ends only, so rows in the middle join.
    func path(_ r: NSRect, radius: CGFloat = 8) -> NSBezierPath {
        let p = NSBezierPath()
        let tr = top ? radius : 0, br = bottom ? radius : 0
        p.move(to: NSPoint(x: r.minX, y: r.minY + br))
        if br > 0 { p.appendArc(withCenter: NSPoint(x: r.minX + br, y: r.minY + br), radius: br, startAngle: 180, endAngle: 270) }
        p.line(to: NSPoint(x: r.maxX - br, y: r.minY))
        if br > 0 { p.appendArc(withCenter: NSPoint(x: r.maxX - br, y: r.minY + br), radius: br, startAngle: 270, endAngle: 360) }
        p.line(to: NSPoint(x: r.maxX, y: r.maxY - tr))
        if tr > 0 { p.appendArc(withCenter: NSPoint(x: r.maxX - tr, y: r.maxY - tr), radius: tr, startAngle: 0, endAngle: 90) }
        p.line(to: NSPoint(x: r.minX + tr, y: r.maxY))
        if tr > 0 { p.appendArc(withCenter: NSPoint(x: r.minX + tr, y: r.maxY - tr), radius: tr, startAngle: 90, endAngle: 180) }
        p.close()
        return p
    }
}

/// A group row: the band itself, with the same SwiftUI band the other lists draw, laid across the row past the
/// disclosure triangle. Group rows are few, so hosting SwiftUI here costs nothing noticeable.
final class GroupRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("grouprow")
    private let host = NSHostingView(rootView: AnyView(EmptyView().hostwatchStyle()))

    override init(frame: NSRect) {
        super.init(frame: frame)
        host.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),   // past the triangle
            host.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -22),
            host.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// A section heading, as Mail and Finder group a list: no tile, a hairline above it. A grey tile read as a
    /// selected row, and a run of selected rows as a group.
    override func drawBackground(in dirtyRect: NSRect) {
        if let table = superview as? NSTableView, table.row(for: self) == 0 { return }     // nothing above the first
        let y = isFlipped ? bounds.minY + 0.5 : bounds.maxY - 0.5
        NSColor.separatorColor.setStroke()
        let line = NSBezierPath()
        line.move(to: NSPoint(x: bounds.minX + 12, y: y))
        line.line(to: NSPoint(x: bounds.maxX - 12, y: y))
        line.lineWidth = 1
        line.stroke()
    }

    func set(_ item: EventItem, links: [BandLink]) {
        // A program group shows the program's icon (an AI session its maker's mark, the catch-all nothing).
        let icon = item.agent == nil && !item.isCatchAll ? ProcessIcons.icon(item.event.proc) : nil
        host.rootView = AnyView(GroupBand(title: item.groupTitle, facts: item.groupSubtitle, agent: item.agent, icon: icon,
                                          dimmed: item.isCatchAll, links: links, status: item.status,
                                          count: item.children?.count ?? 0, noun: "event").hostwatchStyle())
        toolTip = item.groupTitle
    }

    /// Any list's band (Patterns draws its own, with its links).
    func set(band: AnyView, toolTip: String) {
        host.rootView = AnyView(band.hostwatchStyle())
        self.toolTip = toolTip
    }

}

/// A menu item that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private var handler: () -> Void = {}

    /// `symbol`: a small SF Symbol before the title, as macOS's own menus show.
    convenience init(_ title: String, symbol: String? = nil, enabled: Bool = true, _ handler: @escaping () -> Void) {
        self.init(title: title, action: #selector(run), keyEquivalent: "")
        self.handler = handler
        self.target = self
        self.isEnabled = enabled
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    }

    @objc private func run() { handler() }
}

extension NSMenu {
    /// A disabled line of text, like SwiftUI's `Text` in a menu.
    func addLabel(_ text: String) {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        addItem(item)
    }

    func addSubmenu(_ title: String, symbol: String? = nil, _ fill: (NSMenu) -> Void) {
        let sub = NSMenu(title: title)
        sub.autoenablesItems = false
        fill(sub)
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        item.submenu = sub
        addItem(item)
    }
}
