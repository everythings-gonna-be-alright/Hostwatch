import Foundation

/// The CPU % of each moment's process, from the two recorded lists around it, as Time Travel shows it. Fed the lists
/// once, oldest first, for all moments together: one walk however many events there are.
struct MomentCPU {
    private let moments: [(t: Double, pid: Int, index: Int)]
    private var next = 0
    private var before: (t: Double, alive: [Int: RunningProcessInfo])?
    /// One for each moment, in the order given. Nil: not running across two lists (a short-lived process), or not recorded.
    private(set) var cpu: [Double?]

    init(_ moments: [(t: Double, pid: Int)]) {
        self.moments = moments.enumerated().map { ($0.element.t, $0.element.pid, $0.offset) }.sorted { $0.t < $1.t }
        cpu = Array(repeating: nil, count: moments.count)
    }

    var done: Bool { next >= moments.count }

    mutating func add(_ t: Double, _ alive: [Int: RunningProcessInfo]) {
        defer { before = (t, alive) }
        // Moments up to this list need the one before it, within the gap Hostwatch fills.
        let b = before.flatMap { t > $0.t && t - $0.t <= ProcessHistory.maxAge ? $0 : nil }
        while next < moments.count, moments[next].t <= t {
            let m = moments[next]
            next += 1
            guard let b, m.t > b.t, let now = alive[m.pid] else { continue }
            if let old = b.alive[m.pid], old.start == now.start {
                cpu[m.index] = max(0, (now.cpuTime - old.cpuTime) / (t - b.t) * 100)
            } else if now.start > b.t, now.start < t {
                cpu[m.index] = max(0, now.cpuTime / max(t - now.start, 1) * 100)    // started in between
            }
        }
    }
}
