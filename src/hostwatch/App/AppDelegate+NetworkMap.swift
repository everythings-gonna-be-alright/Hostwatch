import AppKit
import SystemConfiguration

// The network map's wiring: its alerts become stories, and the map gets the firewall's outgoing connections and the
// interfaces' names.

extension AppDelegate {
    /// A story, and its notification in its own words. One you ignored raises neither.
    func raiseNetworkStory(_ alert: NetworkAlert) {
        guard raise(alert), !AppPaths.isDemo, let story = stories.stories.first else { return }
        criticalAlerts.networkAlert(NetworkNotice.about(alert), story: story.id)
    }

    private func raise(_ alert: NetworkAlert) -> Bool {
        switch alert {
        case let .portScan(remote, device, ports):
            return stories.raise(.portScan, origin: "\(device) (\(remote))",
                          note: "tried \(ports) ports on this Mac within a minute", target: remote)
        case let .sweep(program, path, host, hosts, ports):
            return stories.raise(.portScan, origin: versionedProgramName(path) ?? program,
                          note: hosts >= NetworkMapPolicy.sweepHosts ? "reached \(hosts) devices on your network within a minute"
                                                                     : "tried \(ports) ports on \(host) within a minute",
                          target: host)
        case let .newDeviceReached(remote, device, port):
            return stories.raise(.newDevice, origin: "\(device) (\(remote))",
                          note: "a device first seen today connected to port \(port) on this Mac", target: "\(remote):\(port)")
        case let .largeUpload(program, path, destination, bytes):
            // Claude Code sends its context to Anthropic by design (Hostwatch's own AI calls too): not a leak.
            if CodingAgent.of(path) == .claude, destination.lowercased().contains("anthropic") { return false }
            let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            return stories.raise(.largeUpload, origin: versionedProgramName(path) ?? program,
                          note: "sent \(size) within an hour to \(destination), which it first reached today", target: destination)
        case let .untrustedTry(remote, device, port, network):
            return stories.raise(.newDevice, origin: "\(device) (\(remote))",
                          note: "tried to connect to port \(port) on this Mac, on \(network), a network you don't trust",
                          target: "\(remote):\(port)")
        case let .routerChanged(ip, old, new):
            return stories.raise(.routerChanged, origin: "Router (\(ip))",
                          note: "the router's hardware address changed from \(old) to \(new). A new router does this, and so "
                              + "does someone on your network posing as it", target: ip)
        }
    }

    /// Every outgoing connection in the range, a destination marked new as the domain inventory says.
    func mapOutgoing(_ window: DateInterval) -> [MapOutgoing] {
        let now = Date()
        return networkMap.outgoingList(window) { [domains] group in
            domains.records[group].map { domains.isNew($0, now: now) } ?? false
        }
    }

    /// "en0" -> "Wi-Fi", from System Configuration.
    nonisolated static func interfaceName(_ bsd: String) -> String {
        let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        for i in all where SCNetworkInterfaceGetBSDName(i) as String? == bsd {
            if let name = SCNetworkInterfaceGetLocalizedDisplayName(i) as String? { return name }
        }
        return bsd
    }
}

// MARK: Network profiles

extension AppDelegate {
    static let restoreModeKey = "untrustedNetworkRestoreMode"

    /// On a network you don't trust (and asked for it), the firewall asks about new connections. Off or Watch go back
    /// to how they were when the Mac is on another network, or you trust this one. A mode you set yourself in the
    /// meantime (Strict) is left alone.
    func applyNetworkProfile(_ p: NetworkProfile?) {
        let defaults = UserDefaults.standard
        if let p, !p.trusted, p.firewallAsks {
            if firewall.mode == .off || firewall.mode == .watch {
                defaults.set(firewall.mode.rawValue, forKey: Self.restoreModeKey)
                firewall.mode = .ask
            }
        } else if let raw = defaults.string(forKey: Self.restoreModeKey), let mode = FirewallMode(rawValue: raw) {
            defaults.removeObject(forKey: Self.restoreModeKey)
            if firewall.mode == .ask { firewall.mode = mode }
        }
    }
}

// MARK: Blocking from the map

/// What the map's right-click menu does beyond the map's own blocks (devices, addresses, ports): a program's
/// connections through their patterns, a domain through your destinations in Protection.
struct NetworkMapActions {
    var blockProgram: (String, Bool) -> Void = { _, _ in }
    var programBlocked: (String) -> Bool = { _ in false }
    var blockDomain: (String, Bool) -> Void = { _, _ in }
    var domainBlocked: (String) -> Bool = { _ in false }
    /// Every domain blocked for any program (your destinations), for drawing them red at once.
    var blockedDomains: () -> Set<String> = { [] }
    /// The firewall stops connections (Ask or Strict): a program's or domain's block needs it, the map's own don't.
    var firewallStops: () -> Bool = { false }
    /// Ask AI who an address is and why it tried to reach this Mac.
    var askAboutTries: (String) -> Void = { _ in }
    /// Patterns, showing this one selected.
    var showPattern: (String) -> Void = { _ in }
    /// Takes the red off a destination's connections, for a block from earlier.
    var forgetBlocked: (String) -> Void = { _ in }
}

extension AppDelegate {
    func mapActions() -> NetworkMapActions {
        NetworkMapActions(
            blockProgram: { [weak self] path, on in
                guard let self else { return }
                let keys = self.networkMap.patternKeys(program: path)
                self.firewall.mark(on ? .suspicious : .safe, keys: keys, in: self.signatures,
                                   note: on ? "blocked on the network map" : "allowed on the network map")
                if !on { self.networkMap.forgetBlocked { $0.path == path } }
            },
            programBlocked: { [weak self] path in
                guard let self else { return false }
                let keys = self.networkMap.patternKeys(program: path)
                return !keys.isEmpty && keys.allSatisfy { [.suspicious, .dangerous].contains(self.signatures.status(forKey: $0)) }
            },
            blockDomain: { [weak self] domain, on in
                guard let self else { return }
                var list = self.protection.destinations
                if let i = list.firstIndex(where: { $0.target == domain }) {
                    list[i].others = on ? .block : .firewall
                    list[i].on = true
                    if !on, list[i].exceptions.allowed.isEmpty, list[i].exceptions.blocked.isEmpty { list.remove(at: i) }
                } else if on {
                    list.append(Destination(target: domain, others: .block))
                }
                self.protection.destinations = list
                if !on { self.networkMap.forgetBlocked { NetworkMapBuilder.isBlocked(domain: $0.group, in: [domain]) } }
            },
            domainBlocked: { [weak self] domain in
                self?.protection.destinations.contains { $0.target == domain && $0.on && $0.others == .block } ?? false
            },
            blockedDomains: { [weak self] in
                Set(self?.protection.destinations.filter { $0.on && $0.others == .block }.map(\.target) ?? [])
            },
            firewallStops: { [weak self] in self?.firewall.mode == .ask || self?.firewall.mode == .strict },
            askAboutTries: { [weak self] remote in self?.openIncomingDetails(remote) },
            showPattern: { [weak self] key in
                guard let self else { return }
                _ = self.openPlace(.patterns, search: "")
                self.signatures.scope = .init(title: "Blocked on the network map", keys: [key])
                self.signatures.selection = [key]
            },
            forgetBlocked: { [weak self] target in
                self?.networkMap.forgetBlocked { $0.ip == target || NetworkMapBuilder.isBlocked(domain: $0.group, in: [target]) }
            })
    }

    /// Ask AI about an address that tried to reach this Mac: the map's tries, the threat lists and the story about it.
    func openIncomingDetails(_ remote: String) {
        var snapshot = networkMap.incoming(remote)
        snapshot.threatList = Array(Set(snapshot.ports.compactMap { intel.listedIP(remote, port: String($0.port)) })).sorted()
        let story = StoryEngine.networkStory(about: [remote], in: stories.stories)
        if let story { snapshot.story = StoryEngine.evidence(for: story) }
        let details = IncomingDetails(snapshot)
        let window = SecondaryWindow.make(title: "Ask AI: \(snapshot.title)", size: NSSize(width: 780, height: 820), root: IncomingDetailView(
            details: details, analysis: details.analysis,
            openStory: story.map { s in { [weak self] in self?.openStoryDetails(s) } }))
        let closing = ObjectIdentifier(window)            // which window: the notification itself stays on its side
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                details.analysis.cancel()
                self?.askWindows.removeAll { ObjectIdentifier($0) == closing }
            }
        }
        askWindows.append(window)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
