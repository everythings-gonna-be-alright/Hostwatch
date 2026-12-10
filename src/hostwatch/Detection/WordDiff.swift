import Foundation

/// The exact words that changed between a removed line and the added one that took its place. Offsets are in UTF-8, on
/// whole words. Pure.
enum WordDiff {
    /// Lines with less in common than this are another line, not a changed one: marking them would mark everything.
    static let alike = 0.45
    static let wordLimit = 400
    /// Longer runs of changed lines are rewrites: pairing them up costs time and says little.
    static let runLimit = 60

    struct Word: Hashable {
        let text: ArraySlice<UInt8>
        let start: Int
        var end: Int { start + text.count }
        var isSpace: Bool { text.first.map { $0 == 32 || $0 == 9 } ?? true }
        static func == (a: Word, b: Word) -> Bool { a.text.elementsEqual(b.text) }
        func hash(into h: inout Hasher) { for c in text { h.combine(c) } }
    }

    static func words(_ line: String) -> [Word] {
        let s = Array(line.utf8)
        var out: [Word] = [], i = 0
        while i < s.count {
            var j = i + 1
            if CodeInk.isWord(s[i]) { while j < s.count, CodeInk.isWord(s[j]) { j += 1 } }
            else if s[i] == 32 || s[i] == 9 { while j < s.count, s[j] == 32 || s[j] == 9 { j += 1 } }
            out.append(Word(text: s[i..<j], start: i))
            i = j
        }
        return out
    }

    /// How much two lines share, from 0 to 1, spaces aside.
    static func likeness(_ a: [Word], _ b: [Word]) -> Double {
        var left: [Word: Int] = [:], size = 0, same = 0
        for w in a where !w.isSpace { left[w, default: 0] += 1; size += w.text.count }
        for w in b where !w.isSpace {
            size += w.text.count
            if let n = left[w], n > 0 { left[w] = n - 1; same += 2 * w.text.count }
        }
        return size == 0 ? 0 : Double(same) / Double(size)
    }

    static func marks(_ a: [Word], _ b: [Word]) -> (old: [Range<Int>], new: [Range<Int>]) {
        guard a.count <= wordLimit, b.count <= wordLimit else { return ([], []) }
        var gone: Set<Int> = [], fresh: Set<Int> = []
        for c in b.difference(from: a) {
            switch c {
            case .remove(let i, _, _): gone.insert(i)
            case .insert(let i, _, _): fresh.insert(i)
            }
        }
        return (ranges(a, gone), ranges(b, fresh))
    }

    /// Changed words as stretches: two with only a space between read as one.
    private static func ranges(_ words: [Word], _ changed: Set<Int>) -> [Range<Int>] {
        var out: [Range<Int>] = []
        for (i, w) in words.enumerated() where changed.contains(i) {
            if let last = out.last, last.upperBound == w.start || i > 0 && words[i - 1].isSpace && words[i - 1].start == last.upperBound {
                out[out.count - 1] = last.lowerBound..<w.end
            } else {
                out.append(w.start..<w.end)
            }
        }
        return out.filter { r in words.contains { $0.start >= r.lowerBound && $0.end <= r.upperBound && !$0.isSpace } }
    }

    /// Marks the changed words in each run of removed lines followed by added ones.
    static func mark(_ lines: inout [LineDiff.Line]) {
        var i = 0
        while i < lines.count {
            guard lines[i].kind == .removed else { i += 1; continue }
            let start = i
            while i < lines.count, lines[i].kind == .removed { i += 1 }
            let middle = i
            while i < lines.count, lines[i].kind == .added { i += 1 }
            guard middle < i, middle - start <= runLimit, i - middle <= runLimit else { continue }
            let old = lines[start..<middle].map { words($0.text) }, new = lines[middle..<i].map { words($0.text) }
            var from = 0
            for (n, a) in old.enumerated() {
                // The most alike of the added lines still free, in order: a change rarely swaps lines.
                let best = (from..<new.count).map { (j: $0, like: likeness(a, new[$0])) }.max { ($0.like, $1.j) < ($1.like, $0.j) }
                guard let best, best.like >= alike, best.like < 1 else { continue }
                let m = marks(a, new[best.j])
                lines[start + n].marks = m.old
                lines[middle + best.j].marks = m.new
                from = best.j + 1
                if from >= new.count { break }
            }
        }
    }
}
