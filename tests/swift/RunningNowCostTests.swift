import AppKit
import SwiftUI
import Testing
@testable import Hostwatch

/// Running Now on screen: a refresh writes new values into the rows that are there, and everything you do with a row
/// still means the process it shows.
@MainActor @Suite(.serialized) struct RunningNowCost {
    /// A busy Mac's list: a few programs at work, hundreds near zero whose CPU wavers below what the list shows.
    static func list(_ n: Int, tick: Int) -> [RunningProcessInfo] {
        var seed = UInt64(tick + 1) &* 0x9E37_79B9_7F4A_7C15
        func next() -> Double { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Double(seed % 10_000) / 10_000 }
        return (0..<n).map { i in
            let cpu = i < 12 ? Double(30 - i * 2) + next() * 3 : i < 60 ? next() * 0.6 : next() * 0.04
            return RunningProcessInfo(pid: 100 + i, ppid: 1, start: 1_800_000_000 + Double(i), uid: 501, user: "alex", name: "proc\(i)",
                                      path: "/usr/bin/proc\(i)", args: "proc\(i) --serve", cpu: cpu, cpuTime: Double(tick) * cpu / 30,
                                      mem: 1_000_000 * Int64(i + 1), threads: 4, written: 1000)
        }
    }

    /// The page in a window off the screen, with its table.
    @MainActor final class Page {
        let running = RunningProcesses()
        let window: NSWindow
        let table: NSTableView

        init(_ list: [RunningProcessInfo]) async throws {
            running.request = { true }
            running.showing = true
            running.receive(list)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("running-cost-\(UUID().uuidString)")
            let actions = HUDActions(openFullScreen: {}, openExclusions: {}, toggleCollector: {}, quit: {}, askAI: { _ in })
            let host = NSHostingView(rootView: RunningProcessesView(running: running, signatures: SignatureStore(directory: folder),
                                                                    search: "", launches: LaunchIndex([], pids: []),
                                                                    showSpawn: { _ in }, actions: actions)
                .frame(width: 1200, height: 900))
            let frame = NSRect(x: -6000, y: -6000, width: 1200, height: 900)
            window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderBack(nil)
            try await Task.sleep(for: .seconds(1))               // not a nested run loop: that holds the main queue
            func find(_ v: NSView) -> NSTableView? { v as? NSTableView ?? v.subviews.lazy.compactMap(find).first }
            table = try #require(find(host))
        }

        func show(_ list: [RunningProcessInfo]) async throws {
            running.receive(list)
            try await Task.sleep(for: .milliseconds(500))
        }
        /// As the table should list them.
        var order: [RunningRow] { running.rows.sorted(using: running.sortOrder) }
        /// The views on screen, row by row.
        var cells: [ObjectIdentifier] {
            let shown = table.rows(in: table.visibleRect)
            return (shown.location..<NSMaxRange(shown)).flatMap { row in
                (table.rowView(atRow: row, makeIfNecessary: false)?.subviews ?? []).map(ObjectIdentifier.init)
            }
        }
        func close() { running.showing = false; window.orderOut(nil); window.contentView = nil }
    }

    @Test func processesTradingPlacesKeepTheirRowsViews() async throws {
        let page = try await Page(Self.list(400, tick: 0))
        defer { page.close() }
        let before = page.cells, first = page.order.map(\.pid)
        #expect(before.count > 100)
        try await page.show(Self.list(400, tick: 7))
        #expect(page.order.map(\.pid) != first)                 // they did trade places
        #expect(page.cells == before)
    }

    @Test func aRowStillMeansTheProcessItShows() async throws {
        let page = try await Page(Self.list(400, tick: 0))
        defer { page.close() }
        let picked = try #require(page.running.rows.first { $0.name == "proc7" })
        page.running.selection = picked.id
        var next = Self.list(400, tick: 3)
        next[7].cpu = 99
        try await page.show(next)
        #expect(page.table.selectedRow == 0 && page.running.selected?.name == "proc7")      // selected, it moved to the top
        page.table.selectRowIndexes([3], byExtendingSelection: false)
        try await Task.sleep(for: .milliseconds(300))
        #expect(page.running.selection == page.order[3].id)
    }

    @Test func pointingAtAProcessFarDownScrollsToIt() async throws {
        let page = try await Page(Self.list(400, tick: 0))
        defer { page.close(); Spotlight.shared.clear() }
        let row = 300
        #expect(!page.table.rows(in: page.table.visibleRect).contains(row))
        Spotlight.shared.show(.processes([page.order[row].pid], by: ""))
        try await Task.sleep(for: .seconds(1))
        #expect(page.table.rows(in: page.table.visibleRect).contains(row))
    }

    @Test func anOpenMenuHoldsTheListStill() {
        let running = RunningProcesses()
        running.showing = true
        defer { running.showing = false }
        running.receive(Self.list(5, tick: 0))
        let shown = running.rows
        let menu = NSMenu()
        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: menu)
        running.receive(Self.list(5, tick: 1))
        #expect(running.rows == shown)
        NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: menu)
        running.receive(Self.list(5, tick: 1))
        #expect(running.rows != shown)
    }

    @Test func behindAnotherAppItAsksLessOften() {
        let running = RunningProcesses()
        var asks = 0, front = true
        running.request = { asks += 1; return true }
        running.inFront = { front }
        running.showing = true
        defer { running.showing = false }
        let start = Date()
        asks = 0
        for s in stride(from: 3.0, through: 18, by: 3) { running.tick(now: start.addingTimeInterval(s)) }
        #expect(asks == 6)
        front = false
        asks = 0
        for s in stride(from: 21.0, through: 36, by: 3) { running.tick(now: start.addingTimeInterval(s)) }
        #expect(asks == 2)
    }
}
