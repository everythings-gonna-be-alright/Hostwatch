import Foundation

/// A moment as people and models write it, in this Mac's time: "30m", "today", "14:00", "3 pm", "yesterday 9:30",
/// "2026-12-11 14:00", or ISO 8601 with a zone. A clock time alone is the last one that has passed: history has no future.
enum TimeText {
    static func read(_ text: String, now: Date, calendar: Calendar = .current) -> Date? {
        let raw = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !raw.isEmpty else { return nil }
        let day = calendar.startOfDay(for: now)
        if raw == "today" { return day }
        if raw == "yesterday" { return calendar.date(byAdding: .day, value: -1, to: day) }
        if raw == "now" { return now }
        if let unit = raw.last, let n = Double(raw.dropLast()), n >= 0, "smhdw".contains(unit) {
            return now.addingTimeInterval(-n * ["s": 1, "m": 60, "h": 3600, "d": 86400, "w": 604_800][unit]!)
        }
        // A date and a clock time without a zone: this Mac's. Before ISO, whose date-only form would take the date and drop the time.
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.timeZone = calendar.timeZone
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            local.dateFormat = format
            if let d = local.date(from: raw.replacingOccurrences(of: "t", with: "T")) { return d }
        }
        for f in MCPServer.isoFormatters { if let d = f.date(from: text.trimmingCharacters(in: .whitespaces)) { return d } }
        // "today 9:30", "yesterday 15:00", or a clock time alone.
        var words = raw, base: Date?
        for (word, days) in [("today", 0), ("yesterday", -1)] where words.hasPrefix(word + " ") {
            words = String(words.dropFirst(word.count + 1)); base = calendar.date(byAdding: .day, value: days, to: day)
        }
        guard let (h, m, s) = clock(words), let at = calendar.date(bySettingHour: h, minute: m, second: s, of: base ?? day) else { return nil }
        if base == nil, at > now { return calendar.date(byAdding: .day, value: -1, to: at) }
        return at
    }

    /// "14:05", "14:05:30", "3 pm", "3pm", "3:30 pm", "9 am".
    private static func clock(_ text: String) -> (Int, Int, Int)? {
        var t = text.replacingOccurrences(of: " ", with: "")
        var add = 0
        if t.hasSuffix("am") || t.hasSuffix("pm") {
            add = t.hasSuffix("pm") ? 12 : 0
            t.removeLast(2)
            guard let h = Int(t.split(separator: ":").first ?? ""), (1...12).contains(h) else { return nil }
            let m = t.contains(":") ? Int(t.split(separator: ":")[1]) : 0
            guard let m, (0..<60).contains(m) else { return nil }
            return (h % 12 + add, m, 0)
        }
        let parts = t.split(separator: ":").map { Int($0) }
        guard (2...3).contains(parts.count), parts.allSatisfy({ $0 != nil }) else { return nil }
        let h = parts[0]!, m = parts[1]!, s = parts.count == 3 ? parts[2]! : 0
        guard (0..<24).contains(h), (0..<60).contains(m), (0..<60).contains(s) else { return nil }
        return (h, m, s)
    }
}
