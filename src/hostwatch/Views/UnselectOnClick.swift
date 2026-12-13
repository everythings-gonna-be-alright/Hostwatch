import AppKit
import SwiftUI

/// A click on the selected row unselects it (Running Now). SwiftUI's Table ignores that click, so a probe in a cell
/// finds its NSTableView and watches the table's clicks once. The unselect waits for the double-click interval: a
/// second click makes it a double-click, which opens the row instead. Clicks with ⌘ or ⇧ keep their usual meaning.
struct UnselectOnClick: NSViewRepresentable {
    let unselect: () -> Void

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.unselect = unselect }

    final class Probe: NSView {
        var unselect: () -> Void = {}

        override func hitTest(_ point: NSPoint) -> NSView? { nil }          // never takes a click itself

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            var view = superview
            while let v = view, !(v is NSTableView) { view = v.superview }
            guard let table = view as? NSTableView else { return }
            Watcher.watch(table) { [weak self] in self?.unselect() }
        }
    }

    /// One click monitor for each table, however many cells carry a probe.
    @MainActor private enum Watcher {
        static var tables: [ObjectIdentifier: (monitor: Any, unselect: () -> Void)] = [:]
        static var pending: DispatchWorkItem?

        static func watch(_ table: NSTableView, unselect: @escaping () -> Void) {
            let id = ObjectIdentifier(table)
            if let known = tables[id] { tables[id] = (known.monitor, unselect); return }
            let monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak table] event in
                guard let table else { stop(id); return event }
                clicked(table, event, id)
                return event
            }
            if let monitor { tables[id] = (monitor, unselect) }
        }

        private static func clicked(_ table: NSTableView, _ event: NSEvent, _ id: ObjectIdentifier) {
            guard event.window === table.window,
                  event.modifierFlags.intersection([.command, .shift, .control, .option]).isEmpty else { return }
            let point = table.convert(event.locationInWindow, from: nil)
            guard table.visibleRect.contains(point) else { return }
            pending?.cancel(); pending = nil
            let row = table.row(at: point)
            guard event.clickCount == 1, row >= 0, table.selectedRowIndexes == IndexSet(integer: row) else { return }
            let work = DispatchWorkItem { MainActor.assumeIsolated { tables[id]?.unselect() } }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
        }

        private static func stop(_ id: ObjectIdentifier) {
            if let monitor = tables.removeValue(forKey: id)?.monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}
