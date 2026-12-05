import AppKit

/// The background collector must be this copy's: macOS keeps one registration for the app's identifier, and the copy
/// that registered it last owns it. Opening another copy (an older one in Downloads, a second build) left this app
/// talking to that copy's collector. This copy takes it over by itself, with no question: macOS's password prompt is
/// the confirmation. Only while the other copy is open does it ask, with a banner, since taking over then would
/// bounce the collector between the two. Replacing the app in place needs none of this: the service follows the path.
extension AppDelegate {
    enum CollectorCopyStep: Equatable {
        case fine
        case takeOver
        /// The other copy is open: its folder, for the banner.
        case otherCopyOpen(String)
    }

    func setUpCollectorCopyCheck() {
        model.onCollectorHello = { [weak self] hello in self?.collectorSaidHello(hello) }
        collector.useThisCopy = { [weak self] in self?.takeOverCollector() }
        // The other copy quit: its collector is this one's to take.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] note in
            let gone = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .bundleURL?.standardizedFileURL.path
            MainActor.assumeIsolated {
                guard let self, let gone, self.collector.otherCopy == gone else { return }
                self.takeOverCollector()
            }
        }
    }

    private func collectorSaidHello(_ hello: [String: Any]?) {
        guard collector.usesDaemon, !collectorCopyAsked else { return }
        collectorHelloAt = hello == nil ? collectorHelloAt : Date()
        // Silence: an older collector. Right after the app was replaced in place, the old one keeps running until it
        // notices (within 30 s) and restarts as this version: act only if it's still the old one a minute later.
        if hello == nil {
            let asked = Date()
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
                guard let self, self.model.connected, (self.collectorHelloAt ?? .distantPast) < asked else { return }
                self.act(Self.collectorCopyStep(mine: self.myAppPath, theirs: nil, open: self.otherOpenCopies()))
            }
            return
        }
        let theirs = (hello?["app"] as? String).map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        act(Self.collectorCopyStep(mine: myAppPath, theirs: theirs, open: otherOpenCopies()))
    }

    private func act(_ step: CollectorCopyStep) {
        switch step {
        case .fine: collector.otherCopy = nil
        case .takeOver: takeOverCollector()
        case .otherCopyOpen(let path): collector.otherCopy = path
        }
    }

    /// Registers the service again from this copy: two password prompts from macOS, then this copy's collector
    /// connects. The drop between is a restart you asked for, not an outage (up to two minutes, the prompts included).
    func takeOverCollector() {
        guard !collectorCopyAsked else { return }
        collectorCopyAsked = true
        collector.otherCopy = nil
        criticalAlerts.plannedRestart(for: 120)
        collector.takeOver()
    }

    private var myAppPath: String { Bundle.main.bundleURL.standardizedFileURL.path }

    /// Other copies of Hostwatch running now, by their app's path.
    private func otherOpenCopies() -> [String] {
        guard let id = Bundle.main.bundleIdentifier else { return [] }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .compactMap { $0.bundleURL?.standardizedFileURL.path }
            .filter { $0 != myAppPath }
    }

    /// What to do about the collector's owner. `theirs`: the app the collector belongs to, nil when it's too old to
    /// say. `open`: other copies running now. Pure.
    nonisolated static func collectorCopyStep(mine: String, theirs: String?, open: [String]) -> CollectorCopyStep {
        if let theirs {
            if theirs == mine { return .fine }
            return open.contains(theirs) ? .otherCopyOpen(theirs) : .takeOver
        }
        // An old collector that names nobody: an open copy is the likely owner.
        return open.first.map { .otherCopyOpen($0) } ?? .takeOver
    }

    /// "~/Downloads" for a copy at ~/Downloads/Hostwatch.app: where it is, for the banner. Pure.
    nonisolated static func copyFolder(_ app: String, home: String = NSHomeDirectory()) -> String {
        let folder = (app as NSString).deletingLastPathComponent
        return folder.hasPrefix(home + "/") || folder == home ? "~" + folder.dropFirst(home.count) : folder
    }
}
