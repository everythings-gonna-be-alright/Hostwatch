import Foundation

/// Who tried to connect to this Mac: a device on your network (all its addresses together) or one address elsewhere,
/// with everything it tried. What the map's Tried to Connect button lists, and what its count counts.
struct MapCaller: Identifiable, Equatable {
    /// The map's node for it, so choosing it selects that node.
    var id: String
    var title: String
    var symbol: String
    /// Where it is, or what kind of device.
    var place: String
    /// The addresses it tried from, the latest first.
    var addresses: [String]
    /// The latest first.
    var tries: [MapInbound]
    /// It tried since you last looked.
    var isNew: Bool
    var blocked: Bool

    var count: Int { tries.reduce(0) { $0 + $1.count } }
    var lastSeen: Date { tries.first?.lastSeen ?? .distantPast }
    /// Nothing answered any of its tries.
    var refused: Bool { tries.allSatisfy { $0.refused >= $0.count } }
    /// The title is its address: shown once, as data.
    var isAddress: Bool { addresses.contains(title) }

    /// "Reached Python on port 8000. Refused on 22 SSH, 445 SMB and 3 more ports."
    var what: String {
        func list(_ ports: [String], _ shown: Int = 4) -> String {
            let more = ports.count - shown
            return more > 0 ? ports.prefix(shown).joined(separator: ", ") + " and \(more) more \(more == 1 ? "port" : "ports")"
                : ports.joined(separator: ", ")
        }
        func unique(_ ports: [String]) -> [String] { ports.reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }
        let reached = unique(tries.filter { $0.refused < $0.count }
            .map { $0.listener.isEmpty ? "port \(Self.port($0.port))" : "\($0.listener) on port \($0.port)" })
        let closed = unique(tries.filter { $0.refused >= $0.count }.map { Self.port($0.port) })
        return [reached.isEmpty ? nil : "Reached \(list(reached)).",
                closed.isEmpty ? nil : "Refused on \(closed.count == 1 ? "port " : "")\(list(closed))."].compactMap { $0 }.joined(separator: " ")
    }

    private static func port(_ p: Int) -> String { PortNames.name(p).map { "\(p) \($0)" } ?? String(p) }

    /// Everyone who tried on this network or from elsewhere: new ones first, then the latest. Pure.
    static func list(devices: [MapDevice], inbound: [MapInbound], routes: NetRoutes, network: String,
                     blockedAddresses: Set<String>, seenUntil: Date) -> [MapCaller] {
        let here = devices.filter { $0.isOn(network) }
        let owner = Dictionary(here.flatMap { d in d.ips.map { ($0, d) } }, uniquingKeysWith: { a, _ in a })
        let tries = inbound.filter { $0.network == nil || network.isEmpty || $0.network == network }
        return Dictionary(grouping: tries) { owner[$0.remote].map { "dev:" + $0.mac } ?? address($0.remote, routes) }.map { id, list in
            let list = list.sorted { $0.lastSeen != $1.lastSeen ? $0.lastSeen > $1.lastSeen : $0.port < $1.port }
            let remote = list[0].remote, device = owner[remote], local = id.hasPrefix("dev:")
            let router = device?.ips.contains(routes.gateway) == true
            return MapCaller(
                id: id,
                title: router && device?.yourName.isEmpty == true ? "Router" : device?.title ?? remote,
                symbol: router ? "wifi.router" : device?.symbol ?? (local ? "questionmark.circle" : "globe"),
                place: device.map { $0.kind.isEmpty ? "On your network" : $0.kind }
                    ?? (local ? "On your network" : NetworkMapPolicy.isLocal(remote) ? "From another private network" : "From the internet"),
                addresses: list.map(\.remote).reduce(into: []) { if !$0.contains($1) { $0.append($1) } },
                tries: list, isNew: list[0].lastSeen > seenUntil,
                blocked: device?.blocked == true || list.contains { blockedAddresses.contains($0.remote) })
        }
        .sorted { $0.isNew != $1.isNew ? $0.isNew : $0.lastSeen != $1.lastSeen ? $0.lastSeen > $1.lastSeen : $0.id < $1.id }
    }

    /// The builder's node for an address no device has.
    private static func address(_ ip: String, _ routes: NetRoutes) -> String {
        (NetworkMapPolicy.isYourNetwork(ip, routes: routes) ? "dev:ip:" : "net:") + ip
    }

    /// The narrowest time, from the one chosen, in which the map draws it.
    func range(from chosen: MapRange, now: Date = Date()) -> MapRange {
        ([chosen] + MapRange.allCases).first { r in
            let window = DateInterval(start: r.since(now), end: now.addingTimeInterval(3600))
            return tries.contains { $0.count(in: window) > 0 }
        } ?? .week
    }
}

extension NetworkMapStore {
    var callers: [MapCaller] {
        MapCaller.list(devices: Array(devices.values), inbound: Array(inbound.values), routes: routes, network: network,
                       blockedAddresses: blockedAddresses, seenUntil: seenUntil)
    }
}
