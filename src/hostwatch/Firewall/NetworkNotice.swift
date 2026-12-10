import Foundation

/// What a notification about your network says: someone reaching for this Mac, or a program opening a port to others.
enum NetworkNotice {
    struct Notice: Equatable {
        var kind: NotificationKind
        var title: String
        var body: String
    }

    static func about(_ alert: NetworkAlert) -> Notice {
        switch alert {
        case let .portScan(remote, device, ports):
            return Notice(kind: .scans, title: "This Mac is being scanned",
                          body: "\(who(device, remote)) tried \(ports) ports within a minute.")
        case let .newDeviceReached(remote, device, port):
            return Notice(kind: .scans, title: "A new device reached this Mac",
                          body: "\(who(device, remote)), first seen today, connected to port \(named(port)).")
        case let .untrustedTry(remote, device, port, network):
            return Notice(kind: .scans, title: "Someone tried to reach this Mac",
                          body: "\(who(device, remote)) tried port \(named(port)) on \(network), a network you don't trust.")
        case let .sweep(program, path, host, hosts, ports):
            let name = versionedProgramName(path) ?? program
            return Notice(kind: .stories, title: "\(name) is scanning your network",
                          body: hosts >= NetworkMapPolicy.sweepHosts ? "It reached \(hosts) devices within a minute."
                                                                     : "It tried \(ports) ports on \(host) within a minute.")
        case let .largeUpload(program, path, destination, bytes):
            return Notice(kind: .stories, title: "\(versionedProgramName(path) ?? program) sent a lot of data",
                          body: "\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) within an hour to "
                              + "\(destination), which it first reached today.")
        case let .routerChanged(ip, _, _):
            return Notice(kind: .stories, title: "Your router changed",
                          body: "\(ip) answers from different hardware. A new router does this, and so does someone posing as it.")
        }
    }

    /// One notice per program, however many ports it opened. `id` replaces its last one.
    static func opened(_ listeners: [NetListener]) -> [(id: String, notice: Notice)] {
        Dictionary(grouping: listeners) { $0.proc.isEmpty ? $0.name : $0.proc }.sorted { $0.key < $1.key }.map { program, list in
            let ports = Array(Set(list.map(\.port))).sorted()
            let name = versionedProgramName(program) ?? list[0].name
            let system = SignatureBuilder.isSealedSystem(list[0].proc) ? ", part of macOS," : ""
            let others = "Other devices on your network can try to connect."
            guard ports.count > 1 else {
                return (program + "|\(ports[0])", Notice(kind: .ports, title: "Port \(named(ports[0])) is open to your network",
                                                         body: "\(name)\(system) started listening. \(others)"))
            }
            let shown = ports.prefix(4).map(String.init).joined(separator: ", ") + (ports.count > 4 ? " and \(ports.count - 4) more" : "")
            return (program + "|many", Notice(kind: .ports, title: "\(name) opened \(ports.count) ports to your network",
                                              body: "Ports \(shown). \(others)"))
        }
    }

    private static func who(_ device: String, _ remote: String) -> String { device == remote ? remote : "\(device) (\(remote))" }
    private static func named(_ port: Int) -> String { PortNames.name(port).map { "\(port) (\($0))" } ?? String(port) }
}
