import Foundation

/// A short command Hostwatch carries out by itself: open a page, filter its list, light up what matches. No model is
/// asked and nothing leaves the Mac, so it is instant and works with any engine. The chat shows it as a UI command.
/// Anything longer or vaguer than these is a question for the assistant.
enum UICommand: Equatable, Sendable {
    /// What stands for a UI command in the list of what the assistant can do: none of the model's tools.
    static let tool = "ui_command"
    case open(AssistantPlace)
    /// "" clears the filter.
    case filter(AssistantPlace, String)
    case select(AssistantPlace, String)

    /// The most words a filter or a selection may have. More is a question, not a name.
    static let most = 5

    /// Words that make it a question for the assistant ("highlight what uses the most CPU").
    private static let questionWords: Set<String> = ["what", "which", "who", "why", "how", "when", "where", "that", "most", "top",
                                                     "using", "uses", "used", "biggest", "busiest", "new", "suspicious", "dangerous"]
    private static let polite: Set<String> = ["please", "hey", "just"]

    static func parse(_ text: String, on page: AssistantPlace) -> UICommand? {
        if let place = AssistantPlace.asked(text) { return .open(place) }
        var words = text.split { !$0.isLetter && !$0.isNumber && !".-_".contains($0) }.map(String.init)
        while let w = words.first, polite.contains(w.lowercased()) { words.removeFirst() }
        while let w = words.last, polite.contains(w.lowercased()) { words.removeLast() }
        let low = words.map { $0.lowercased() }
        guard !low.isEmpty else { return nil }
        if words.count <= 3, let place = place(low[...]).flatMap({ $0.rest.isEmpty ? $0.place : nil }) { return .open(place) }

        if ["clear filter", "clear the filter", "clear search", "clear the search", "reset filter", "reset the filter", "remove filter",
            "remove the filter", "show all", "show everything"].contains(low.joined(separator: " ")) {
            return page.searches ? .filter(page, "") : nil
        }
        let verbs: [([String], Bool)] = [(["filter"], true), (["search"], true), (["show", "only"], true), (["only", "show"], true),
                                         (["select"], false), (["highlight"], false), (["light", "up"], false), (["point", "at"], false), (["point", "to"], false)]
        guard let (verb, filters) = verbs.first(where: { low.starts(with: $0.0) }) else { return nil }
        var rest = Array(words.dropFirst(verb.count)), lowRest = Array(low.dropFirst(verb.count))
        var target = page
        func drop(_ n: Int, end: Bool = false) {
            if end { rest.removeLast(n); lowRest.removeLast(n) } else { rest.removeFirst(n); lowRest.removeFirst(n) }
        }
        // "filter events by curl", "search the network for apple.com"
        if let found = place(lowRest[...]), found.rest.count < lowRest.count, !found.rest.isEmpty {
            target = found.place
            drop(lowRest.count - found.rest.count)
        }
        while let w = lowRest.first, ["for", "by", "on", "with", "the", "named", "called"].contains(w) { drop(1) }
        // "filter curl in events", "select apple.com on the network page"
        if let i = lowRest.lastIndex(where: { $0 == "in" || $0 == "on" }), i > 0,
           let found = place(lowRest[(i + 1)...]), found.rest.isEmpty {
            target = found.place
            drop(lowRest.count - i, end: true)
        }
        let name = rest.joined(separator: " ")
        guard !rest.isEmpty, rest.count <= most, !lowRest.contains(where: questionWords.contains) else { return nil }
        if filters { return target.searches ? .filter(target, name) : nil }
        return .select(target, name)
    }

    /// A page named at the start of `words` ("the network page ..."): the page and the words after its name.
    private static func place(_ words: ArraySlice<String>) -> (place: AssistantPlace, rest: ArraySlice<String>)? {
        var w = words
        while let f = w.first, ["the", "my", "a"].contains(f) { w = w.dropFirst() }
        var best: (AssistantPlace, Int)?
        for p in AssistantPlace.allCases {
            for name in [p.title.lowercased().split { !$0.isLetter }.map(String.init), p.rawValue.split(separator: "_").map(String.init)]
            where w.starts(with: name) && name.count > (best?.1 ?? 0) {
                best = (p, name.count)
            }
        }
        guard let (p, n) = best else { return nil }
        var rest = w.dropFirst(n)
        while let f = rest.first, ["page", "tab", "list", "view"].contains(f) { rest = rest.dropFirst() }
        return (p, rest)
    }

    /// What it did, in the chat's words.
    func done(_ name: String) -> String {
        switch self {
        case .open: "Opened \(name)"
        case .filter(_, let text): text.isEmpty ? "Cleared the filter in \(name)" : "Filtered \(name) by “\(text)”"
        case .select: "Highlighted \(name)"
        }
    }
}
