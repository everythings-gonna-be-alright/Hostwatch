import Foundation

/// Claude's advice on a held connection, in its parts: the answer it suggests and why, what the program and the
/// destination are, and the risks. Claude is asked for this shape (`FirewallAdvice.instructions`) and the question
/// shows it as one card. Works on a partial answer while it streams. An answer without the shape parses to nothing,
/// and the window shows it as text.
struct ClaudeAdvice: Equatable {
    enum Answer: String { case allow = "Allow", block = "Block" }

    var suggests: Answer?
    /// Why, as Markdown, without the answer word that leads it ("Unless you ran this curl yourself.").
    var why = ""
    var program = ""
    var destination = ""
    var risks: [String] = []

    var hasShape: Bool { suggests != nil || !why.isEmpty || !program.isEmpty || !destination.isEmpty || !risks.isEmpty }

    private enum Part: String, CaseIterable { case advice, program, destination, risks }

    static func parse(_ answer: String) -> ClaudeAdvice {
        var advice = ClaudeAdvice(), part: Part?
        for raw in answer.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let (label, rest) = labelled(line) {
                part = label
                if label == .risks { if !rest.isEmpty { advice.risks.append(chip(rest)) } } else { advice.add(rest, to: label) }
            } else if part == .risks, let item = bullet(line) {
                advice.risks.append(chip(item))
            } else if let part, part != .risks, !line.isEmpty {
                advice.add(line, to: part)                    // a sentence that went on to the next line
            }
        }
        if let (answer, rest) = leadingAnswer(advice.why) { advice.suggests = answer; advice.why = rest }
        return advice
    }

    private mutating func add(_ text: String, to part: Part) {
        guard !text.isEmpty else { return }
        func joined(_ s: String) -> String { s.isEmpty ? text : s + " " + text }
        switch part {
        case .advice: why = joined(why)
        case .program: program = joined(program)
        case .destination: destination = joined(destination)
        case .risks: break
        }
    }

    /// "**Advice:** **Block**, unless…" → (.advice, "**Block**, unless…"). Bold, a heading's # or a bullet around the
    /// label are Claude's styling, not part of what it says.
    private static func labelled(_ line: String) -> (Part, String)? {
        var s = Substring(line)
        while let c = s.first, "#*-_ ".contains(c) { s = s.dropFirst() }
        for part in Part.allCases {
            guard s.lowercased().hasPrefix(part.rawValue) else { continue }
            var rest = s.dropFirst(part.rawValue.count)
            while let c = rest.first, "*_ ".contains(c) { rest = rest.dropFirst() }
            guard rest.first == ":" else { return nil }
            rest = rest.dropFirst()
            while let c = rest.first, "*_ ".contains(c) { rest = rest.dropFirst() }
            return (part, String(rest).trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    private static func bullet(_ line: String) -> String? {
        for mark in ["- ", "* ", "• ", "– "] where line.hasPrefix(mark) {
            return String(line.dropFirst(mark.count)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    /// A risk as a chip: no closing full stop, no bold.
    private static func chip(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
        if t.hasSuffix(".") { t.removeLast() }
        return t
    }

    /// "**Block**, unless you ran it." → (.block, "Unless you ran it."). "Allow it if…" keeps its words: the answer
    /// is the sentence's verb, not a label before it.
    private static func leadingAnswer(_ why: String) -> (Answer, String)? {
        var s = Substring(why)
        while let c = s.first, "*_ ".contains(c) { s = s.dropFirst() }
        for answer in [Answer.allow, .block] {
            guard s.lowercased().hasPrefix(answer.rawValue.lowercased()) else { continue }
            var rest = s.dropFirst(answer.rawValue.count)
            if let c = rest.first, c.isLetter { return nil }   // "Blocking", "Allowed"
            while let c = rest.first, "*_".contains(c) { rest = rest.dropFirst() }
            let separated = rest.first.map { ",.:;–—-".contains($0) } ?? true
            guard separated else { return (answer, String(s).replacingOccurrences(of: "**", with: "")) }
            while let c = rest.first, ",.:;–—- ".contains(c) { rest = rest.dropFirst() }
            return (answer, rest.prefix(1).uppercased() + rest.dropFirst())
        }
        return nil
    }
}
