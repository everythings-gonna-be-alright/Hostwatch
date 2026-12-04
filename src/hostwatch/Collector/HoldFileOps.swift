import Foundation

// Links, clones, copies, renames and swaps of protected files, held like opens. Endpoint Security reports a file by
// one of its paths: a hard link or a clone made outside a protected place would later be opened there without a
// question, so the operation that makes the second name is judged as reading the file, and a move as changing it.

/// What a held file request does: an open, or an operation on two paths.
enum HoldOp: String, Sendable {
    case open, link, clone, copy, rename, exchange

    /// How the source and the destination are touched: a new name for the file reads it, a move changes it.
    var modes: (source: String, destination: String) {
        switch self {
        case .open, .link, .clone, .copy: return ("r", "w")
        case .rename, .exchange: return ("w", "w")
        }
    }

    /// The verb in the question's title ("ln wants to link to SSH keys"): nil for an open, which says read or change.
    var title: String? {
        switch self {
        case .open: return nil
        case .link: return "link to"
        case .clone, .copy: return "copy"
        case .rename: return "move"
        case .exchange: return "swap"
        }
    }

    /// One sentence for the question: what happens to the file. `into`: the protected file is the destination.
    func sentence(other: String, into: Bool = false) -> String? {
        switch self {
        case .open: return nil
        case .link:
            return into ? "It links \(other) into this protected place."
                : "It gives this file a second name at \(other). Any program could read it there without a question."
        case .clone, .copy:
            return into ? "It copies \(other) into this protected place." : "It copies this file to \(other)."
        case .rename:
            return into ? "It moves \(other) into this protected place." : "It moves this file to \(other)."
        case .exchange:
            return "It swaps the contents of this file with \(other)."
        }
    }
}

extension HoldRequest {
    /// An operation on two paths, as one request: the source in `file`, the destination in `other`, each with how
    /// it is touched (`HoldOp.modes`).
    static func fileOp(_ op: HoldOp, program: String, pid: Int, ppid: Int, source: String, destination: String,
                       uid: uid_t, seconds: TimeInterval) -> HoldRequest {
        var r = HoldRequest(what: .open, path: program, pid: pid, ppid: ppid, file: source, mode: op.modes.source,
                            uid: uid, seconds: seconds)
        r.op = op
        r.other = destination
        r.otherMode = op.modes.destination
        return r
    }

    /// A file request's fields for the app: the path that decides first (`HoldConfig.focused`), then the operation.
    var fileFields: [(String, JValue)] {
        let asked = asksOther ? (other, otherMode, file) : (file, mode, other)
        var f: [(String, JValue)] = [("file", .str(asked.0)), ("mode", .str(asked.1))]
        if op != .open {
            f += [("op", .str(op.rawValue)), ("other", .str(asked.2)), ("escapes", .bool(escapes)),
                  ("into", .bool(asksOther && op != .exchange))]
        }
        return f
    }
}

extension HoldConfig {
    /// One path of a held file request, settled without the app or nil to ask it. `escapes`: the file gets a second
    /// name (or new place) outside its protected place, so macOS's own tools don't pass by being macOS's.
    func localFile(_ file: String, mode: String, program: String, escapes: Bool) -> (allow: Bool, reason: String)? {
        guard let place = place(holding: file) else { return (true, "") }
        if !place.names.isEmpty, !place.names.contains((file as NSString).lastPathComponent) { return (true, "") }
        if place.writesOnly, !mode.contains("w") { return (true, "") }
        if HoldPlace.names(place.blocked, program) { return (false, "you always block it there") }
        if HoldPlace.names(place.owners, program) || place.othersPass { return (true, "") }
        if !escapes, Self.systemProgram(program) { return (true, "") }
        return nil
    }

    /// The deepest protected place covering `file`.
    func place(holding file: String) -> HoldPlace? {
        places.compactMap { p in p.depth(file).map { (p, $0) } }.max(by: { $0.1 < $1.1 })?.0
    }

    /// A held open, or both paths of an operation: the stricter outcome wins (block, then ask, then allow).
    func localFileRequest(_ r: HoldRequest) -> (allow: Bool, reason: String)? {
        let sides = self.sides(r)
        return sides.map { localFile($0.file, mode: $0.mode, program: r.path, escapes: $0.escapes) }
            .min(by: { Self.strictness($0) < Self.strictness($1) }) ?? (true, "")
    }

    /// The request turned to face the path that decides, so the app is asked about the right file and told whether
    /// it leaves its place. An open, or a launch, is unchanged.
    func focused(_ r: HoldRequest) -> HoldRequest {
        guard r.what == .open, r.op != .open else { return r }
        let sides = self.sides(r)
        let outcomes = sides.map { localFile($0.file, mode: $0.mode, program: r.path, escapes: $0.escapes) }
        // Ties keep the source: it is what the question is about unless only the destination is protected.
        let pick = outcomes.count > 1 && Self.strictness(outcomes[1]) < Self.strictness(outcomes[0]) ? 1 : 0
        var out = r
        out.asksOther = pick == 1
        out.escapes = sides[pick].escapes
        return out
    }

    /// The paths a request touches and whether each leaves its place: the source of a link, clone, copy or move
    /// (both files of a swap) when the other path isn't inside the same protected place.
    private func sides(_ r: HoldRequest) -> [(file: String, mode: String, escapes: Bool)] {
        guard r.op != .open, !r.other.isEmpty else { return [(r.file, r.mode, false)] }
        func leaves(_ from: String, _ to: String) -> Bool {
            guard let place = place(holding: from) else { return false }
            return place.depth(to) == nil
        }
        return [(r.file, r.mode, leaves(r.file, r.other)),
                (r.other, r.otherMode, r.op == .exchange && leaves(r.other, r.file))]
    }

    private static func strictness(_ o: (allow: Bool, reason: String)?) -> Int {
        guard let o else { return 1 }
        return o.allow ? 2 : 0
    }
}
