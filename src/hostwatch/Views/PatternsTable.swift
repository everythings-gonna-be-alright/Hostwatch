import AppKit
import SwiftUI

/// The Patterns list as an AppKit outline view, as Events is (ADR 0010). SwiftUI's Table walked every row on each
/// update: with 12,000 patterns that was most of a tab switch. AppKit asks only for the rows on screen, and each
/// visible cell keeps the SwiftUI content the Table drew.
/// source: docs/adr/0010-appkit-event-list.md
struct PatternsTable: NSViewRepresentable {
    var rows: [PatternItem]
    /// Changes when `rows` was rebuilt (the page's body runs far more often than the rows change).
    var version: Int
    var twoLine: Bool
    @Binding var selection: Set<String>
    @Binding var sortOrder: [KeyPathComparator<PatternItem>]
    /// One cell's content: the column's id and the row.
    var cell: (PatternItem, String) -> AnyView
    /// A group row's band, across the whole row.
    var band: (PatternItem) -> AnyView
    var onDoubleClick: (PatternItem) -> Void
    /// The right-clicked row's id (and with it the selection): the menu.
    var menu: (String) -> NSMenu?

    struct Column {
        let id: String
        let title: String
        let width: CGFloat
        let min: CGFloat
        let max: CGFloat
    }

    /// Ids are `PatternItem.sortColumns` keys: a header click sorts by that key.
    static let twoLineColumns: [Column] = [
        Column(id: "status", title: "Status", width: 104, min: 96, max: 140),
        Column(id: "process", title: "Pattern", width: 520, min: 220, max: 10_000),
        Column(id: "decided", title: "Decided By", width: 260, min: 140, max: 10_000),
        Column(id: "count", title: "Seen", width: 90, min: 70, max: 120),
    ]
    static let oneLineColumns: [Column] = [
        Column(id: "status", title: "Status", width: 112, min: 100, max: 160),
        Column(id: "kind", title: "Kind", width: 56, min: 24, max: 64),
        Column(id: "process", title: "Process", width: 110, min: 60, max: 600),
        Column(id: "pattern", title: "Pattern", width: 360, min: 160, max: 10_000),
        Column(id: "decided", title: "Decided By", width: 96, min: 56, max: 220),
        Column(id: "signer", title: "Signer", width: 130, min: 70, max: 220),
        Column(id: "reason", title: "Reason", width: 140, min: 60, max: 10_000),
        Column(id: "count", title: "Count", width: 70, min: 50, max: 100),
        Column(id: "first", title: "First Seen", width: 90, min: 70, max: 130),
        Column(id: "last", title: "Last Seen", width: 90, min: 70, max: 130),
    ]

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        ScrollingList.size(proposal)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let outline = OutlineView()
        outline.style = .inset
        outline.rowSizeStyle = .custom
        outline.intercellSpacing = NSSize(width: 3, height: 2)
        outline.usesAlternatingRowBackgroundColors = false
        outline.backgroundColor = .clear                     // the ground is the scroll view's (RowBand.groundUnder)
        outline.allowsMultipleSelection = true
        outline.allowsColumnReordering = false
        outline.indentationPerLevel = 0     // a lone pattern and a grouped one line up: the heading marks the group
        outline.headerView = LegendHeaderView(frame: NSRect(x: 0, y: 0, width: 0, height: 28))
        // The Pattern column takes up or gives up the room when the list's width changes (`fit`). Only the last
        // column did, and it could give 20 points: opening the inspector pushed Decided By and the group buttons off.
        outline.columnAutoresizingStyle = .noColumnAutoresizing
        outline.dataSource = context.coordinator
        outline.delegate = context.coordinator
        outline.target = context.coordinator
        outline.doubleAction = #selector(Coordinator.doubleClicked)
        outline.itemMenu = { [weak coordinator = context.coordinator] item in coordinator?.menu(for: item) }
        outline.onEscape = { [weak coordinator = context.coordinator] in coordinator?.clearSelection() }

        let scroll = NSScrollView()
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.contentView.drawsBackground = false
        scroll.documentView = outline
        RowBand.groundUnder(scroll)
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        context.coordinator.outline = outline
        context.coordinator.apply(self, reload: true)
        scroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.widthChanged),
                                               name: NSView.frameDidChangeNotification, object: scroll.contentView)
        return scroll
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        let room = context.environment.askBarRoom
        if view.additionalSafeAreaInsets.bottom != room { view.additionalSafeAreaInsets.bottom = room }
        context.coordinator.apply(self, reload: context.coordinator.version != version)
    }

    @MainActor
    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
        var parent: PatternsTable
        weak var outline: OutlineView?
        var version = -1
        private var layout: Bool?
        private var restoring = false
        private var applyingSelection = false
        /// Groups you folded: every other group opens when it appears (GroupExpansion's rule on the SwiftUI lists).
        private var folded: Set<String> = []
        private var expanding = false
        private var byID: [String: PatternItem] = [:]
        private var topLevel: [NSString] = []
        private var children: [String: [NSString]] = [:]

        init(_ parent: PatternsTable) { self.parent = parent }

        func apply(_ next: PatternsTable, reload: Bool) {
            parent = next
            guard let outline else { return }
            if layout != next.twoLine {
                layout = next.twoLine
                setColumns(outline)
                outline.rowHeight = next.twoLine ? 40 : 26
                load(next.rows, version: next.version)
            } else if reload {
                load(next.rows, version: next.version)
            }
            syncSortIndicator()
            syncSelection(scroll: !reload)
        }

        private func setColumns(_ outline: OutlineView) {
            restoring = true
            defer { restoring = false }
            outline.autosaveTableColumns = false
            for c in outline.tableColumns { outline.removeTableColumn(c) }
            let columns = parent.twoLine ? PatternsTable.twoLineColumns : PatternsTable.oneLineColumns
            for c in columns {
                let column = NSTableColumn(identifier: .init(c.id))
                column.title = c.title
                column.width = c.width
                column.minWidth = c.min
                column.maxWidth = c.max
                column.sortDescriptorPrototype = NSSortDescriptor(key: c.id, ascending: true)
                outline.addTableColumn(column)
            }
            outline.outlineTableColumn = outline.tableColumns.first
            // Each layout keeps its own widths from the last run.
            outline.autosaveName = parent.twoLine ? "PatternsTable2" : "PatternsTable1"
            outline.autosaveTableColumns = true
            for (i, c) in columns.enumerated() {
                let at = outline.column(withIdentifier: .init(c.id))
                if at >= 0, at != i { outline.moveColumn(at, toColumn: i) }
            }
            fit()
        }

        @objc func widthChanged() { fit() }

        /// The columns fill the visible width exactly: the Pattern column gets what is left, and when it is at its
        /// least the others give up room down to theirs, right to left. Only when all are at their least does the list
        /// scroll sideways. Measured from the laid-out columns: the inset style pads both sides, and adding up widths
        /// and spacing missed that padding and cut off the last column.
        func fit() {
            guard let outline, let room = outline.enclosingScrollView?.contentView.bounds.width, room > 0 else { return }
            let columns = outline.tableColumns
            let fillID = parent.twoLine ? "process" : "pattern"
            guard !columns.isEmpty, let fill = columns.first(where: { $0.identifier.rawValue == fillID }) else { return }
            outline.tile()
            let used = outline.rect(ofColumn: columns.count - 1).maxX + outline.rect(ofColumn: 0).minX
            var spare = (room - used).rounded(.down)
            guard abs(spare) >= 1 else { return }
            let width = min(max(fill.width + spare, fill.minWidth), fill.maxWidth)
            spare -= width - fill.width
            fill.width = width
            guard spare < 0 else { return }
            var over = -spare
            for c in columns.reversed() where c !== fill && over > 0 {
                let give = min(over, c.width - c.minWidth)
                c.width -= give
                over -= give
            }
        }

        private func load(_ rows: [PatternItem], version: Int) {
            guard let outline else { return }
            self.version = version
            byID.removeAll(keepingCapacity: true)
            children.removeAll(keepingCapacity: true)
            topLevel = rows.map { $0.id as NSString }
            for row in rows {
                byID[row.id] = row
                if let kids = row.children {
                    children[row.id] = kids.map { $0.id as NSString }
                    for k in kids { byID[k.id] = k }
                }
            }
            // A reload keeps selected row numbers, not ids: the selection goes back by id at once, or it flickers.
            applyingSelection = true
            defer {
                applyingSelection = false
                syncSelection(scroll: false)
            }
            outline.reloadData()
            guard !children.isEmpty else { return }
            expanding = true
            defer { expanding = false }
            for id in topLevel where children[id as String] != nil && !folded.contains(id as String) {
                outline.expandItem(id)
            }
        }

        private func syncSortIndicator() {
            guard let outline, let first = parent.sortOrder.first else { return }
            guard let key = PatternItem.sortColumns.first(where: { $0.value(.forward).keyPath == first.keyPath })?.key,
                  outline.tableColumns.contains(where: { $0.identifier.rawValue == key }) else { return }
            let wanted = NSSortDescriptor(key: key, ascending: first.order == .forward)
            if outline.sortDescriptors.first?.key != wanted.key || outline.sortDescriptors.first?.ascending != wanted.ascending {
                applyingSelection = true           // the indicator change must not write the binding back
                outline.sortDescriptors = [wanted]
                applyingSelection = false
            }
        }

        private func syncSelection(scroll: Bool) {
            guard let outline else { return }
            let current = Set(outline.selectedRowIndexes.compactMap { outline.item(atRow: $0) as? NSString }.map { $0 as String })
            guard current != parent.selection else { return }
            applyingSelection = true
            defer { applyingSelection = false }
            // Rows by id in one pass, not a lookup per selected row (⌘A selects them all).
            var rows: [String: Int] = [:]
            rows.reserveCapacity(outline.numberOfRows)
            for row in 0..<outline.numberOfRows { if let id = outline.item(atRow: row) as? NSString { rows[id as String] = row } }
            var indexes = IndexSet()
            for id in parent.selection { if let row = rows[id] { indexes.insert(row) } }
            outline.selectRowIndexes(indexes, byExtendingSelection: false)
            if scroll, let first = indexes.first { outline.scrollRowToVisible(first) }
        }

        private func item(_ any: Any?) -> PatternItem? { (any as? NSString).flatMap { byID[$0 as String] } }

        // MARK: Data source

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            guard let item = item as? NSString else { return topLevel.count }
            return children[item as String]?.count ?? 0
        }

        func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            guard let item = item as? NSString else { return topLevel[index] }
            return children[item as String]![index]
        }

        func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
            (item as? NSString).map { children[$0 as String] != nil } ?? false
        }

        func outlineViewItemDidCollapse(_ notification: Notification) {
            guard !expanding, let id = notification.userInfo?["NSObject"] as? NSString else { return }
            folded.insert(id as String)
        }

        func outlineViewItemDidExpand(_ notification: Notification) {
            guard !expanding, let id = notification.userInfo?["NSObject"] as? NSString else { return }
            folded.remove(id as String)
        }

        // Fixed heights: AppKit never measures a row (the Table measured each one, every time it came into view).
        func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
            self.item(item)?.isGroup == true ? 34 : outlineView.rowHeight
        }

        func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
            guard let row = self.item(item) else { return nil }
            if row.isGroup {
                let view = outlineView.makeView(withIdentifier: GroupRowView.identifier, owner: nil) as? GroupRowView
                    ?? { let r = GroupRowView(); r.identifier = GroupRowView.identifier; return r }()
                view.set(band: parent.band(row), toolTip: row.entry.process)
                return view
            }
            return outlineView.makeView(withIdentifier: GlassRowView.identifier, owner: nil) as? GlassRowView
                ?? { let r = GlassRowView(); r.identifier = GlassRowView.identifier; return r }()
        }

        func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            guard let row = self.item(item), !row.isGroup, let column = tableColumn?.identifier.rawValue else { return nil }
            let cell = outlineView.makeView(withIdentifier: HostCell.identifier, owner: nil) as? HostCell
                ?? { let c = HostCell(); c.identifier = HostCell.identifier; return c }()
            cell.show(parent.cell(row, column))
            return cell
        }

        func outlineView(_ outlineView: NSOutlineView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard !applyingSelection, !restoring, let d = outlineView.sortDescriptors.first, let key = d.key,
                  let make = PatternItem.sortColumns[key] else { return }
            parent.sortOrder = [make(d.ascending ? .forward : .reverse)]
        }

        // MARK: Selection, clicks

        func outlineViewSelectionDidChange(_ notification: Notification) {
            guard !applyingSelection, let outline else { return }
            let ids = Set(outline.selectedRowIndexes.compactMap { outline.item(atRow: $0) as? NSString }.map { $0 as String })
            if ids != parent.selection { parent.selection = ids }
        }

        func clearSelection() {
            if !parent.selection.isEmpty { parent.selection = [] }
        }

        @objc func doubleClicked() {
            guard let outline, outline.clickedRow >= 0, let row = item(outline.item(atRow: outline.clickedRow)), !row.isGroup else { return }
            parent.onDoubleClick(row)
        }

        func menu(for item: Any) -> NSMenu? {
            guard let id = item as? NSString else { return nil }
            // The click selected the row first: the menu reads the selection as it is now.
            outlineViewSelectionDidChange(Notification(name: NSOutlineView.selectionDidChangeNotification))
            return parent.menu(id as String)
        }
    }

    /// A cell holding SwiftUI content, reused by AppKit as rows scroll. It never sizes itself: rows have fixed heights.
    final class HostCell: NSTableCellView {
        static let identifier = NSUserInterfaceItemIdentifier("patterncell")
        private let host = NSHostingView(rootView: AnyView(EmptyView().hostwatchStyle()))

        override init(frame: NSRect) {
            super.init(frame: frame)
            host.sizingOptions = []
            host.translatesAutoresizingMaskIntoConstraints = false
            addSubview(host)
            NSLayoutConstraint.activate([
                host.leadingAnchor.constraint(equalTo: leadingAnchor),
                host.trailingAnchor.constraint(equalTo: trailingAnchor),
                host.topAnchor.constraint(equalTo: topAnchor),
                host.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        func show(_ content: AnyView) {
            host.rootView = AnyView(content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).hostwatchStyle())
        }
    }
}
