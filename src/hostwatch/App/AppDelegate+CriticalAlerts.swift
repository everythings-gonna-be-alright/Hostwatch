import AppKit
import Combine

extension AppDelegate {
    /// Watches the collector and the network filter, and opens where to fix it from a click on the notification.
    func setUpCriticalAlerts() {
        guard !AppPaths.isDemo else { return }                   // the demo's collector is made up
        criticalAlerts.onOpenPackages = { [weak self] in
            guard let self else { return }
            self.rulesTab.open(.packages)
            self.model.windowTab = 4
            self.openActivityWindow(fullScreen: false)
        }
        criticalAlerts.onOpenNetwork = { [weak self] in self?.openDomains() }
        networkMap.onOpened = { [weak self] listeners in self?.criticalAlerts.portsOpened(listeners) }
        criticalAlerts.onOpenStory = { [weak self] id in
            guard let self else { return }
            // Deleted or joined into another since: the list still says what is there.
            if let story = self.stories.stories.first(where: { $0.id == id }) { self.openStoryDetails(story) } else { self.openStories() }
        }
        criticalAlerts.onOpenAgent = { [weak self] id in self?.openAgent(id) }
        criticalAlerts.onOpenAgentRun = { [weak self] id in self?.openAgentRun(id) }
        criticalAlerts.onOpen = { [weak self] problem in
            guard let self else { return }
            switch problem {
            case .collectorDown: self.openSettings(.general)
            case .sensorBlind:
                if self.criticalAlerts.sensorWhy == .fullDiskAccess { self.showFullDiskAccessAlert(afterFailure: true) }
                else { self.openSettings(.general) }
            case .filterStopped:
                self.rulesTab.open(.firewall)
                self.model.windowTab = 4
                self.openActivityWindow(fullScreen: false)
            }
        }
        alertDot = criticalAlerts.$active.receive(on: RunLoop.main).sink { [weak self] problems in
            let why = problems.contains(.collectorDown) ? "Hostwatch isn't watching: the collector stopped"
                : problems.contains(.sensorBlind) ? "Hostwatch can't see launches or file opens"
                : problems.contains(.filterStopped) ? "The network filter stopped" : ""
            MenuBarIcon.showAlert(!problems.isEmpty, on: self?.statusItem?.button, why: why)
        }
        collector.isConnected = { [weak self] in self?.model.connected ?? false }
        collectorWatch = model.$connected.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] connected in
            if !connected { self?.criticalAlerts.sensorUnknown() }
            self?.collector.connectionChanged(connected)
            self?.criticalAlerts.connectionChanged()
        }
        model.onPlannedRestart = { [weak self] in self?.criticalAlerts.plannedRestart() }
        model.onSensor = { [weak self] status in
            self?.collector.sensorChanged(status)
            self?.criticalAlerts.sensor(status)
        }
        firewall.onFilterStopped = { [weak self] why in self?.criticalAlerts.filterStopped(why: why) }
        firewall.onFilterRunning = { [weak self] in self?.criticalAlerts.filterRunning() }
        // Expected: you want it (started, not stopped or removed since) and it ran here before. Not what macOS says
        // about the service: disabled behind Hostwatch's back, it reads as off, and that is the case to report.
        criticalAlerts.start(expected: { [weak self] in
            guard let self else { return false }
            if self.model.connected { self.collector.connectedOnce = true }
            return self.collector.wanted && self.collector.connectedOnce
        }, connected: { [weak self] in self?.model.connected ?? false })
    }
}
