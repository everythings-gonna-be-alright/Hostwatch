import AppKit
import SwiftUI

/// Who really started an event's process: the recorded launches in memory first (short-lived shells), then the
/// process list recorded around that moment (long-lived ancestors: a terminal, Claude Code), then what is running now.
extension AppDelegate {
    func launchChainText(for event: ActivityEvent) -> String { launchChainReport(for: event).text }

    func launchChainReport(for event: ActivityEvent) -> LaunchChainReport {
        let at = event.ts > 0 ? event.ts : Date().timeIntervalSince1970
        // The latest launch of each pid at or before the event (history is newest first).
        var launches: [Int: ActivityEvent] = [:]
        var earlier: [LaunchStep] = []
        var own: ActivityEvent?             // a connection's or file's process: its own launch, for its command line
        for e in model.history where e.kind == .exec && (e.ts == 0 || e.ts <= at + 1) {
            if e.pid == event.pid, e.id != event.id, e.ts <= at {
                // A file or network event's process, or a launch known only by its pid: its own launch record.
                if event.kind != .exec || event.ppid == 0, own == nil { own = e; continue }
                // The same pid ran something else first (sh exec'ing bash): shown, but not a parent.
                earlier.append(LaunchStep(pid: e.pid, ppid: e.ppid, path: e.target, args: e.args, source: .launch))
                continue
            }
            if launches[e.pid] == nil { launches[e.pid] = e }
        }
        let snapshot = ProcessHistory(directory: history.directory).snapshot(at: Date(timeIntervalSince1970: at),
                                                                            cache: Self.processDayCache)
        let listed = Dictionary((snapshot?.processes ?? []).map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        let chain = LaunchChain.build(from: event.ppid > 0 ? event.ppid : own?.ppid ?? 0) { pid in
            if let e = launches[pid] { return LaunchStep(pid: pid, ppid: e.ppid, path: e.target, args: e.args, source: .launch) }
            if let p = listed[pid] { return LaunchStep(pid: pid, ppid: p.ppid, path: p.path, args: p.args, source: .list) }
            let path = ProcessList.path(pid)
            guard !path.isEmpty else { return nil }
            return LaunchStep(pid: pid, ppid: ProcessList.parent(pid), path: path, args: Self.liveArgs(pid, path), source: .live)
        }
        let session = event.session > 0 ? model.sessions.session(event.session)?.name : nil
        let path = event.kind == .exec && !event.target.isEmpty ? event.target : event.proc
        // A question comes while the connection waits: its launch may not have arrived yet, but the process is alive.
        var args = event.kind == .exec ? event.args : own?.args ?? listed[event.pid]?.args ?? ""
        if args.isEmpty { args = Self.liveArgs(event.pid, path) }
        let process = LaunchStep(pid: event.pid, ppid: event.ppid, path: path, args: args, source: .launch)
        return LaunchChainReport(process: process, steps: chain.steps, broken: chain.broken, session: session,
                                 earlier: Array(earlier.prefix(3)))
    }

    /// A running process's command line, masked as history's are. Empty when the pid now runs something else.
    static func liveArgs(_ pid: Int, _ path: String) -> String {
        guard pid > 1, !path.isEmpty, ProcessList.path(pid) == path else { return "" }
        let argv = ProcessTable.commandLine(pid)
        return argv.isEmpty ? "" : Agent.formatArgs(argv)
    }

    /// Today's process list, read once for a batch of lookups (a triage batch asks for 40 chains at once).
    static let processDayCache = ProcessDayCache()

    /// Triage context for a pattern: who started its example, only when that example's own launch is still in the
    /// recorded events (same pid, same program). Otherwise nil: a reused pid would tell a wrong story.
    func triageContext(for entry: SignatureEntry) -> TriageContext? {
        let program = entry.kind == .exec ? entry.exampleTarget : entry.exampleProc
        guard entry.examplePid > 0,
              let launch = model.history.first(where: { $0.kind == .exec && $0.pid == entry.examplePid && $0.target == program })
        else { return nil }
        var context = triageContext(for: launch)
        if entry.kind != .exec { context?.command = "" }       // a file's or connection's process: its launch isn't the subject
        return context
    }

    /// The whole chain behind one event, for the AI (`TriageChain`): a held launch's own, though it hasn't run yet.
    /// Nil when nothing above it is known.
    func triageContext(for event: ActivityEvent) -> TriageContext? {
        let report = launchChainReport(for: event)
        guard !report.steps.isEmpty else { return nil }
        let at = event.ts > 0 ? event.ts : Date().timeIntervalSince1970
        let pids = Set(report.steps.map(\.pid))
        let session = model.sessions.session(forPid: event.pid)?.name
            ?? report.steps.lazy.compactMap { self.model.sessions.session(forPid: $0.pid)?.name }.first
        let script = event.kind == .exec ? LaunchKinds.scriptFile(target: event.target, args: event.args, cwd: event.cwd) : nil
        return TriageChain.context(report: report, session: session, cwd: event.cwd,
                                   before: TriageChain.before(model.history, event: event, chain: pids, at: at),
                                   scriptPath: script, script: script.map(TriageChain.head) ?? "")
    }

    /// Events ▸ right-click ▸ Show Launch Chain: its own small window, one per request.
    func showLaunchChain(for event: ActivityEvent) {
        let report = launchChainReport(for: event)
        let window = SecondaryWindow.make(title: "Launch Chain: \(event.name)", size: NSSize(width: 640, height: 520),
                                          minSize: NSSize(width: 480, height: 320), miniaturizable: false) { close in
            LaunchChainView(report: report, close: close)
        }
        let closing = ObjectIdentifier(window)            // which window: the notification itself stays on its side
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.askWindows.removeAll { ObjectIdentifier($0) == closing } }
        }
        askWindows.append(window)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
