import Foundation

/// Which programs already listen to your network, so a new one is news. source: docs/adr/0017-network-map.md
/// Ports only this Mac can reach are left out: every development server opens one.
struct PortWatch: Equatable {
    /// Program and port, and when they were last seen. Nil until the first report, which is this Mac as it was.
    private(set) var known: [String: Date]?

    init(known: [String: Date]? = nil) { self.known = known }

    /// macOS hands these out by itself: a program that asks for any free port gets another one each time.
    static let dynamicPorts = 49_152
    /// A program and port unseen for this long are new again.
    static let memory: TimeInterval = 90 * 86_400

    /// The listeners never seen before.
    mutating func report(_ listeners: [NetListener], now: Date) -> [NetListener] {
        guard !listeners.isEmpty else { return [] }                // a failed look, not a Mac without listeners
        let open = listeners.filter(Self.counts)
        let before = known
        var after = (before ?? [:]).filter { now.timeIntervalSince($0.value) < Self.memory }
        var new: [NetListener] = []
        for l in open {
            let key = Self.key(l)
            if before != nil, after[key] == nil { new.append(l) }
            after[key] = now
        }
        known = after
        return new
    }

    /// Others can reach it, and it isn't Hostwatch or one of macOS's own services on a port of the moment (AirDrop,
    /// Handoff). macOS on a fixed port counts: that is Remote Login or Screen Sharing being turned on.
    static func counts(_ l: NetListener) -> Bool {
        l.scope != .local && !StoryEngine.isOwn(l.proc)
            && !(l.port >= dynamicPorts && SignatureBuilder.isSealedSystem(l.proc))
    }

    /// The same program after an update is the same one. A build in a temporary folder is known by its name, since
    /// its folder is new on every run.
    static func key(_ l: NetListener) -> String {
        let path = SignatureBuilder.normalize(l.proc)
        let program = path.isEmpty || SignatureBuilder.isDropZone(path) ? "temporary:" + l.name : path
        return program + "|" + (l.port >= dynamicPorts ? "any" : String(l.port))
    }
}
