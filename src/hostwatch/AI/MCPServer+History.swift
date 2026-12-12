import Foundation

/// Reading the recorded history for the MCP tools: times as people write them, and a newest-first search of the files.
extension MCPServer {
    // MARK: Time

    func parseTime(_ text: String?, default fallback: Date?) throws -> Date? {
        guard let raw = text?.trimmingCharacters(in: .whitespaces).lowercased(), !raw.isEmpty else { return fallback }
        let cal = Calendar.current
        if raw == "today" { return cal.startOfDay(for: now()) }
        if raw == "yesterday" { return cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now())) }
        if let unit = raw.last, let n = Double(raw.dropLast()), "smhdw".contains(unit) {
            let seconds: Double = ["s": 1, "m": 60, "h": 3600, "d": 86400, "w": 604_800][unit]!
            return now().addingTimeInterval(-n * seconds)
        }
        for f in Self.isoFormatters { if let d = f.date(from: text!.trimmingCharacters(in: .whitespaces)) { return d } }
        throw ToolError("Cannot read the time \"\(text!)\". Use 30m, 24h, 7d, today, yesterday or an ISO 8601 date.")
    }

    // ISO8601DateFormatter is thread-safe (Apple's documentation); these are set up once and only read.
    nonisolated(unsafe) static let isoFormatters: [ISO8601DateFormatter] = {   // thread-safe, set up once
        let full = ISO8601DateFormatter()
        full.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        let day = ISO8601DateFormatter()
        day.formatOptions = [.withFullDate]
        return [full, plain, day]
    }()

    static let display: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    func show(_ d: Date) -> String { Self.display.string(from: d) }
    /// The same moment for a program to read, to the millisecond: `older_until` must not skip the rest of its second.
    func stamp(_ d: Date) -> String { Self.isoFormatters[0].string(from: d) }

    // MARK: History

    struct HistoryEvent {
        var date: Date
        var fields: [String: Any]
        func str(_ k: String) -> String { fields[k] as? String ?? "" }
        func int(_ k: String) -> Int { (fields[k] as? NSNumber)?.intValue ?? 0 }
    }

    struct ScanResult { var events: [HistoryEvent]; var files: Int; var budgetHit: Bool }

    /// A required search term and its spellings: a line matches when it contains any of them.
    /// Matching is on raw bytes (memmem), so lines are decoded only when every term is present.
    struct Term {
        let variants: [[UInt8]]
        init(exact: String) { variants = [Array(exact.utf8)] }
        /// Any of these exact strings.
        init(anyOf: [String]) { variants = anyOf.map { Array($0.utf8) } }
        /// Lines of these processes: `"pid":N` followed by `,` or `}` (whatever the field order).
        static func pids(_ pids: [Int]) -> Term { Term(anyOf: pids.flatMap { ["\"pid\":\($0),", "\"pid\":\($0)}"] }) }
        /// Case-insensitive for the usual spellings: as typed, lowercase, uppercase, Capitalized.
        init(text: String) {
            var forms = [text, text.lowercased(), text.uppercased(), text.prefix(1).uppercased() + text.dropFirst().lowercased()]
            // Some JSON writers escape "/" as "\/": match paths written either way.
            forms += forms.filter { $0.contains("/") }.map { $0.replacingOccurrences(of: "/", with: "\\/") }
            var seen = Set<String>()
            variants = forms.filter { !$0.isEmpty && seen.insert($0).inserted }.map { Array($0.utf8) }
        }
    }

    /// Newest-first matches between `since` and `until`. Lines must contain every `term` (byte search);
    /// `match` runs on the parsed event. Only files that can contain the range are read.
    func scanHistory(since: Date, until: Date, limit: Int, terms: [Term], pids: Set<Int>? = nil,
                     match: (HistoryEvent) -> Bool) -> ScanResult {
        // Newest file first; plain files are checked by name and modification time, compressed ones
        // by their block index (only blocks inside the range are decompressed).
        let files = HistoryFiles.list(in: data.history).reversed()
        var found: [HistoryEvent] = []
        var budget = data.historyByteBudget, read = 0, hit = false
        let iso = Self.isoFormatters[0]
        for file in files {
            // When did this file start and end? Files are newest first, so one ending before the
            // range means every remaining file does too.
            let (started, ended): (Date?, Date)
            switch file {
            case .plain(let url):
                started = Self.fileStart(url.lastPathComponent)
                ended = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                    ?? .distantFuture
            case .compressed(_, let index):
                // A file just started (being written, no finished block yet) has nothing to read: skip it, don't
                // take it for an old one (that ended the search before reading anything).
                guard let end = index.end else { continue }
                started = index.start
                ended = end
            }
            if ended < since { break }
            if let started, started > until { continue }
            read += 1
            var ring: [HistoryEvent] = []                       // newest `limit` matches in this file
            func consume(_ line: UnsafeRawBufferPointer) {
                guard line.count > 0 else { return }
                // Many processes at once (a traced tree): read the line's pid once and look it up, instead of a
                // byte search per pid.
                if let pids, !pids.contains(Self.linePid(line)) { return }
                for term in terms {
                    let hit = term.variants.contains { v in
                        v.withUnsafeBytes { memmem(line.baseAddress, line.count, $0.baseAddress, v.count) != nil }
                    }
                    if !hit { return }
                }
                let bytes = Data(line)
                // Events only: history also keeps the collector's network-map reports (`"kind":"netmap"`), and their
                // neighbour lists matched an address search as blank "events" of a process "netm".
                guard let obj = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any],
                      (obj["kind"] as? String).flatMap(EventKind.init(rawValue:)) != nil,
                      let ts = (obj["ts"] as? String).flatMap({ iso.date(from: $0) }),
                      ts >= since, ts <= until else { return }
                let e = HistoryEvent(date: ts, fields: obj)
                guard match(e) else { return }
                ring.append(e)
                if ring.count > limit { ring.removeFirst(ring.count - limit) }
            }
            HistoryFiles.forEachChunk(file, in: since...max(since, until)) { chunk in
                budget -= chunk.count
                chunk.withUnsafeBytes { raw in
                    guard let base = raw.baseAddress else { return }
                    var start = 0
                    while start < raw.count {
                        let end = memchr(base + start, 0x0A, raw.count - start).map { base.distance(to: $0) } ?? raw.count
                        consume(UnsafeRawBufferPointer(rebasing: raw[start..<end]))
                        start = end + 1
                    }
                }
                if budget <= 0 { hit = true; return false }
                return true
            }
            found.append(contentsOf: ring)
            if found.count >= limit || hit { break }
        }
        found.sort { $0.date > $1.date }
        return ScanResult(events: Array(found.prefix(limit)), files: read, budgetHit: hit)
    }

    static let pidKey = Array(#""pid":"#.utf8)

    /// The number after `"pid":` in a recorded line (-1 if none).
    static func linePid(_ line: UnsafeRawBufferPointer) -> Int {
        guard let base = line.baseAddress,
              let hit = pidKey.withUnsafeBytes({ memmem(base, line.count, $0.baseAddress, pidKey.count) }) else { return -1 }
        var i = base.distance(to: hit) + pidKey.count, n = -1
        while i < line.count, line[i] >= 48, line[i] <= 57 { n = max(n, 0) * 10 + Int(line[i] - 48); i += 1 }
        return n
    }

    /// "activity-20261101-071732-871.jsonl" -> its start time.
    static func fileStart(_ name: String) -> Date? {
        let parts = name.split(separator: "-")
        guard parts.count >= 3 else { return nil }
        let f = DateFormatter()
        f.dateFormat = "yyyyMMddHHmmss"
        return f.date(from: String(parts[1]) + String(parts[2]))
    }

    func line(_ e: HistoryEvent) -> String {
        "\(show(e.date))  \(e.str("kind").padding(toLength: 4, withPad: " ", startingAt: 0))  \(e.str("name")) (pid \(e.int("pid")) ← \(e.int("ppid")))  \(detail(e))"
    }

    func row(_ e: HistoryEvent) -> [String: Any] {
        var out: [String: Any] = ["time": stamp(e.date), "kind": e.str("kind"), "process": e.str("name"), "pid": e.int("pid"),
                                  "parent_pid": e.int("ppid"), "path": e.str("proc"), "detail": Self.cut(detail(e), 600)]
        if !e.str("host").isEmpty { out["host"] = e.str("host") }
        if (e.fields["inferred"] as? Bool) == true { out["inferred"] = true }
        return out
    }

    private func detail(_ e: HistoryEvent) -> String {
        var detail: String
        switch e.str("kind") {
        case "exec": detail = e.str("args").isEmpty ? e.str("target") : "\(e.str("target"))  ·  \(e.str("args"))"
        case "net":
            let host = e.str("host")
            detail = "\(e.str("extra")) " + (host.isEmpty ? e.str("target") : "\(host) [\(e.str("target"))]")
            if (e.fields["inferred"] as? Bool) == true { detail += "  (inferred: \(e.str("note")))" }
        default: detail = "\(e.str("extra")) \(e.str("target"))"
        }
        return detail
    }

    func expandHome(_ s: String) -> String {
        s.hasPrefix("~") ? FileManager.default.homeDirectoryForCurrentUser.path + s.dropFirst() : s
    }
}
