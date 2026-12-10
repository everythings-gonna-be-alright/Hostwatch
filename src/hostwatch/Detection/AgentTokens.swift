import Foundation

// Every running session's tokens, for All Sessions. The trace reads one transcript whole, this one reads only the
// figures of each reply, in pieces, and goes on from where it stopped.

struct AgentTokenCount: Equatable, Sendable {
    var usage = TokenUsage()
    /// The transcript was too long to read from its start: the count is what its end holds.
    var partial = false
    fileprivate(set) var offset: UInt64 = 0
    /// The replies counted last: each is written once per part, all with the same figures.
    fileprivate(set) var recent: [String] = []

    /// The most of one transcript that is read: past it, its end only (758 MB seen).
    static let window: UInt64 = 64 << 20
    static let piece = 4 << 20

    /// Goes on with what was appended. Reads the disk: off the main thread only.
    func updated(from path: String) -> AgentTokenCount {
        var c = self
        guard let h = FileHandle(forReadingAtPath: path) else { return c }
        defer { try? h.close() }
        guard let size = try? h.seekToEnd() else { return c }
        if size < c.offset { c = AgentTokenCount() }                  // another file took its place
        var cutFirst = false
        if c.offset == 0, size > Self.window { c.offset = size - Self.window; c.partial = true; cutFirst = true }
        try? h.seek(toOffset: c.offset)
        var pending = Data()
        while !Task.isCancelled {
            let more = autoreleasepool { try? h.read(upToCount: Self.piece) }
            guard let more, !more.isEmpty else { break }
            pending.append(more)
            guard let end = pending.lastIndex(of: 0x0A) else { continue }
            var whole = pending[pending.startIndex...end]
            c.offset += UInt64(whole.count)
            pending = Data(pending[pending.index(after: end)...])
            if cutFirst { whole = whole.firstIndex(of: 0x0A).map { whole[whole.index(after: $0)...] } ?? Data(); cutFirst = false }
            autoreleasepool { c.count(whole) }
        }
        return c
    }

    private static let mark = Data(#""usage""#.utf8)

    mutating func count(_ lines: Data) {
        for line in lines.split(separator: 0x0A) where line.range(of: Self.mark) != nil {
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any], obj["type"] as? String == "assistant",
                  let message = obj["message"] as? [String: Any], let id = message["id"] as? String, !recent.contains(id),
                  let u = TokenUsage(message["usage"]) else { continue }
            usage = usage + u
            recent.append(id)
            if recent.count > 40 { recent.removeFirst(recent.count - 40) }
        }
    }
}

/// The running sessions' tokens, read again every few seconds while All Sessions is on screen.
@MainActor
final class AgentTokens: ObservableObject {
    @Published private(set) var counts: [Int: AgentTokenCount] = [:]
    private var pathOf: [Int: String] = [:]

    /// `paths`: each session's transcript. One at a time, in the background.
    func read(_ paths: [(id: Int, path: String)]) async {
        counts = counts.filter { c in paths.contains { $0.id == c.key && $0.path == pathOf[c.key] } }
        for (id, path) in paths {
            let old = counts[id] ?? AgentTokenCount()
            let new = await Task.detached(priority: .utility) { old.updated(from: path) }.value
            if Task.isCancelled { return }
            pathOf[id] = path
            if new != counts[id] { counts[id] = new }
        }
    }
}
