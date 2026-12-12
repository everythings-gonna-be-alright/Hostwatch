import Foundation

/// What a selection on Patterns stands for. ⌘A selects every group row: each used to scan every pattern, and the
/// window asks several times a redraw (the status line, the inspector, the menus), which froze it for seconds.
/// Now one pass over the patterns, and the answer is kept until the selection or the patterns change.
struct SelectionMemo {
    var ids: Set<String>
    var revision: Int
    var count: Int
    var search: String
    var seenOnce: Bool
    var scope: SignatureStore.Scope?
    var keys: [String]
}

extension SignatureStore {
    func selectedKeys(_ ids: Set<String>) -> [String] {
        if let m = selectionMemo, m.revision == revision, m.count == entries.count, m.search == search,
           m.seenOnce == showSeenOnce, m.scope == scope, m.ids == ids {
            return m.keys
        }
        let searching = !search.trimmingCharacters(in: .whitespaces).isEmpty
        let keys = Self.keys(ids, entries: entries.values, sessionKeys: sessionKeys,
                             listed: { [self] e, s in listed(e, searching: s) }, searching: searching)
        selectionMemo = SelectionMemo(ids: ids, revision: revision, count: entries.count, search: search,
                                      seenOnce: showSeenOnce, scope: scope, keys: keys)
        return keys
    }

    /// One pass: the plain keys as they are, every listed pattern of a selected program or session.
    static func keys(_ ids: Set<String>, entries: some Collection<SignatureEntry>, sessionKeys: (Int) -> Set<String>,
                     listed: (SignatureEntry, Bool) -> Bool, searching: Bool = false) -> [String] {
        var out = Set<String>(), programs = Set<String>(), sessions = Set<String>()
        for id in ids {
            if id.hasPrefix(PatternItem.groupPrefix) {
                programs.insert(String(id.dropFirst(PatternItem.groupPrefix.count)))
            } else if id.hasPrefix(PatternItem.sessionPrefix) {
                if let pid = Int(id.dropFirst(PatternItem.sessionPrefix.count)) { sessions.formUnion(sessionKeys(pid)) }
            } else {
                out.insert(id)
            }
        }
        if !programs.isEmpty || !sessions.isEmpty {
            var names: [String: String] = [:]                      // one name per program path, not per pattern
            for e in entries {
                let inSession = sessions.contains(e.id)
                let inProgram = !programs.isEmpty && programs.contains(names[e.process] ?? {
                    let n = displayProcessName(e.process); names[e.process] = n; return n
                }())
                if (inSession || inProgram), listed(e, searching) { out.insert(e.id) }
            }
        }
        return out.sorted()
    }
}
