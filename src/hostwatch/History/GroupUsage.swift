import Foundation

/// CPU, memory and disk use of an app or a group of programs over time, added up from the once-a-minute process
/// lists. Feed it the lists in order, then `finish`. Pure, so it is testable without a store.
struct GroupUsage {
    struct Use: Equatable, Sendable {
        var cpu = 0.0              // % of one core
        var memory = 0.0           // bytes
        var disk = 0.0             // bytes written a second

        static func + (a: Use, b: Use) -> Use { Use(cpu: a.cpu + b.cpu, memory: a.memory + b.memory, disk: a.disk + b.disk) }
        func times(_ k: Double) -> Use { Use(cpu: cpu * k, memory: memory * k, disk: disk * k) }
        func value(_ by: MCPServer.TopBy) -> Double { switch by { case .cpu: cpu; case .memory: memory; case .disk: disk } }
    }

    struct Series: Equatable, Sendable {
        var name: String
        var points: [Use]                    // one for each of `times`
    }

    /// One process of the group, with what it used in the range.
    struct Member: Equatable, Sendable {
        var info: RunningProcessInfo
        var series: String
        var cpuSeconds = 0.0
        var written = 0.0
        var peakMemory: Int64 = 0
        var last = 0.0
    }

    struct Result: Equatable, Sendable {
        var times: [Date] = []               // a time missing between two others is a gap: nothing was recorded
        var step: TimeInterval = 60          // seconds one point stands for
        var series: [Series] = []
        var members: [Member] = []
        var lastList = 0.0
        var running: Int { members.filter { $0.last >= lastList }.count }
        var total: [Use] { times.indices.map { i in series.reduce(Use()) { $0 + $1.points[i] } } }
    }

    /// What was asked for: nothing named means every program.
    let names: [String]
    private let from: Double, step: Double
    private var before: (t: Double, alive: [Int: RunningProcessInfo])?
    private var buckets: [Int: (seconds: Double, sums: [String: Use])] = [:]
    private var known: [Int: (start: Double, series: String?)] = [:]
    private var members: [String: Member] = [:]
    private var lastList = 0.0

    static let mostPoints = 60

    init(names: [String], from: Date, to: Date) {
        self.names = names.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        self.from = from.timeIntervalSince1970
        step = max(60, (to.timeIntervalSince(from) / Double(Self.mostPoints) / 60).rounded(.up) * 60)
    }

    // MARK: Who belongs

    /// Which line a process is part of, nil when it wasn't asked for. One name is split into what the app runs
    /// (its renderers, its GPU process), several names are one line each, none is a line per app.
    static func series(of p: RunningProcessInfo, names: [String]) -> String? {
        let app = ResourceSeries.program(path: p.path, name: p.name)
        guard !names.isEmpty else { return app }
        guard let i = names.firstIndex(where: { matches(app, $0) || matches(p.name, $0) || Int($0) == p.pid }) else { return nil }
        return names.count == 1 ? p.name : names[i]
    }

    /// The name holds the text from the start of a word: "chrome" is Google Chrome, "node" isn't "anode".
    static func matches(_ name: String, _ text: String) -> Bool {
        var rest = name[...]
        while let r = rest.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) {
            if r.lowerBound == name.startIndex || !(name[name.index(before: r.lowerBound)].isLetter) { return true }
            rest = rest[name.index(after: r.lowerBound)...]
        }
        return false
    }

    // MARK: Adding up

    /// Lists hold CPU time and bytes since each process started, so use is the difference between two lists. After a
    /// silence (Hostwatch closed, the Mac asleep) there is no telling when it was used: that stretch is left out.
    mutating func add(_ t: Double, _ alive: [Int: RunningProcessInfo]) {
        defer { before = (t, alive); lastList = t }
        let earlier = before.flatMap { t > $0.t && t - $0.t <= ProcessHistory.maxAge ? $0 : nil }
        let seconds = earlier.map { t - $0.t } ?? 0
        var sums: [String: Use] = [:]
        for p in alive.values {
            let line: String?
            if let k = known[p.pid], k.start == p.start { line = k.series } else {
                line = Self.series(of: p, names: names)
                known[p.pid] = (p.start, line)
            }
            guard let line else { continue }
            var cpu = 0.0, written = 0.0
            if let earlier {
                let old = earlier.alive[p.pid].flatMap { $0.start == p.start ? $0 : nil }
                // Started in between: all of it is new. Older than that and only now listed: can't be told apart.
                if old != nil || p.start >= earlier.t - 1 {
                    cpu = max(0, p.cpuTime - (old?.cpuTime ?? 0))
                    written = Double(max(0, (p.written ?? 0) - (old?.written ?? 0)))
                }
                sums[line, default: Use()] = sums[line, default: Use()]
                    + Use(cpu: cpu / seconds * 100, memory: Double(p.mem), disk: written / seconds)
            }
            let key = "\(p.pid)-\(p.start)"
            var m = members[key] ?? Member(info: p, series: line)
            m.info = p; m.last = t
            m.cpuSeconds += cpu; m.written += written
            m.peakMemory = max(m.peakMemory, p.mem)
            members[key] = m
        }
        guard earlier != nil else { return }
        let i = Int(((t - from) / step).rounded(.down))
        var b = buckets[i] ?? (0, [:])
        b.seconds += seconds
        for (name, use) in sums { b.sums[name] = (b.sums[name] ?? Use()) + use.times(seconds) }
        buckets[i] = b
    }

    /// The `limit` lines with the most of `by`, the rest together as Other.
    func finish(by: MCPServer.TopBy, limit: Int = 6) -> Result {
        let order = buckets.keys.sorted()
        var sums: [String: Double] = [:]
        for m in members.values { sums[m.series] = 0 }
        for b in buckets.values { for (name, use) in b.sums { sums[name, default: 0] += use.value(by) } }
        let ranked = sums.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
        // Asked for by name: every one has its line, whatever it used.
        let shown = names.count > 1 ? ranked : Array(ranked.prefix(ranked.count == limit + 1 ? limit + 1 : limit))
        let rest = ranked.dropFirst(shown.count)
        func point(_ i: Int, _ lines: some Sequence<String>) -> Use {
            guard let b = buckets[i], b.seconds > 0 else { return Use() }
            return lines.reduce(Use()) { $0 + (b.sums[$1] ?? Use()) }.times(1 / b.seconds)
        }
        var series = shown.map { name in Series(name: name, points: order.map { point($0, [name]) }) }
        if !rest.isEmpty { series.append(Series(name: ResourceSeries.other, points: order.map { point($0, rest) })) }
        let hidden = Set(rest)
        func use(_ m: Member) -> Double { switch by { case .cpu: m.cpuSeconds; case .memory: Double(m.peakMemory); case .disk: m.written } }
        return Result(times: order.map { Date(timeIntervalSince1970: from + (Double($0) + 0.5) * step) }, step: step, series: series,
                      members: members.values.map { m in
                          var m = m
                          if hidden.contains(m.series) { m.series = ResourceSeries.other }
                          return m
                      }.sorted { (use($0), $1.info.pid) > (use($1), $0.info.pid) },
                      lastList: lastList)
    }
}

extension ProcessHistory {
    /// The use of the named programs between two times. The list just before `from` gives the first minute its start.
    func usage(names: [String], from: Date, to: Date, by: MCPServer.TopBy) -> GroupUsage.Result {
        var usage = GroupUsage(names: names, from: from, to: to)
        forEachList(from: from, to: to) { t, alive in usage.add(t, alive); return true }
        return usage.finish(by: by)
    }
}
