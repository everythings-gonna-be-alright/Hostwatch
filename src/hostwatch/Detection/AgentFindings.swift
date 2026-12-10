import Foundation

// What in a coding agent's session needs a look: each thing once, with how often and when last, whatever the events
// list still holds. The sidebar's count, the list on top of the session and Ask AI all read these. Pure, but for the
// store of what you called fine. source: docs/adr/0032-agents-look-pause-limits.md

/// One thing worth a look.
struct AgentFinding: Codable, Identifiable, Equatable, Sendable {
    /// The most serious first: the list's order.
    enum Kind: String, Codable, Sendable, CaseIterable { case threat, stopped, secret, risky, beacon, outside }

    /// Kind and what it is about: forty writes to one folder are one finding.
    var id: String
    var kind: Kind
    /// Why, in words: "read SSH keys", "wrote outside its project folder".
    var reason: String
    /// The command, the path or the address it is about.
    var what: String
    /// The program that did it.
    var program: String
    var count = 1
    var first: Double
    var last: Double
    // For Block: the place or the address, as the limits name them.
    var path: String?
    var place: String?
    var site: String?
    var patternKey: String?
    /// What came before it made it worse (a secret read, then a connection): a later plain read doesn't unsay it.
    var chained: Bool?
}

/// Whether an event may be worth a look at all. Set where the app knows what you decided.
enum AgentQuiet: UInt8, Sendable {
    case none
    /// You marked its pattern Safe: only a threat list or a stop still shows.
    case safe
    /// You called this very thing fine in this project.
    case fine
}

enum AgentFindings {
    /// Most findings a session keeps: past it, the ones seen longest ago go.
    static let limit = 200

    /// The finding this event is, or nil.
    static func of(_ e: ActivityEvent, project: String) -> AgentFinding? {
        guard e.quiet != .fine else { return nil }
        func make(_ kind: AgentFinding.Kind, _ key: String, _ reason: String, _ what: String) -> AgentFinding {
            var f = AgentFinding(id: "\(kind.rawValue)|\(key)", kind: kind, reason: reason, what: what, program: e.name,
                                 first: e.ts, last: e.ts)
            switch e.kind {
            case .file: f.path = e.target; f.place = placeID(e)
            case .net: f.site = site(e)
            case .exec: f.patternKey = e.signatureKey
            }
            return f
        }
        let what = self.what(e)
        if !e.knownBad.isEmpty { return make(.threat, e.kind == .net ? site(e) : e.target, "on a threat list: \(e.knownBad)", what) }
        if e.protection != .none {
            let reason = "protection: " + (e.protectionReason.isEmpty ? "would be stopped" : e.protectionReason)
            return make(.stopped, e.protectionReason + "|" + (e.kind == .net ? site(e) : e.kind == .file ? area(e.target) : e.signatureKey), reason, what)
        }
        guard e.quiet == .none else { return nil }
        switch e.chain {
        case .downloaded(let file, let tool)?:
            let name = (file as NSString).lastPathComponent
            return make(.risky, "downloaded|" + name, "downloaded \(name) with \(tool), then ran it", what)
        case .sent(let s)?:
            // The same line the read is on: it got worse, it isn't a second thing.
            var f = make(.secret, secretKey("read", s.label, s.program), "read \(s.label), then connected to \(site(e))", AgentActivity.shortPath(s.path))
            f.chained = true
            f.site = nil; f.path = s.path
            f.place = ProtectedGroup.group(forLabel: s.label).map { AppPlace.group($0.id) }
            return f
        case .built?: return make(.risky, "built", "ran a program it built itself in a temporary folder", what)
        case nil: break
        }
        if e.signatureRisk == .high {
            // A sensitive place by a program not expected there: said as what was read, not as a pattern.
            if e.kind == .file, let label = ProtectionPolicy.label(of: e.signaturePattern) {
                let verb = e.extra.contains("w") ? "wrote to" : "read"
                let place = label == "persistence" ? "a place that starts programs by itself" : label
                return make(.secret, secretKey(verb, label, e.name), "\(verb) \(place)", what)
            }
            return make(.risky, e.signatureKey, e.signatureReason.isEmpty ? "high-risk pattern" : e.signatureReason, what)
        }
        if !e.beacon.isEmpty { return make(.beacon, site(e), "connects \(e.beacon) (beacon)", what) }
        if AgentActivity.writesOutside(e, project: project) {
            return make(.outside, area(e.target), "wrote outside its project folder", AgentActivity.shortPath(area(e.target)))
        }
        return nil
    }

    private static func secretKey(_ verb: String, _ label: String, _ program: String) -> String { "\(verb)|\(label)|\(program)" }

    /// Adds one to the list, or counts it on the one already there.
    static func add(_ f: AgentFinding, to list: inout [AgentFinding]) {
        if let i = list.firstIndex(where: { $0.id == f.id }) {
            list[i].count += f.count
            list[i].first = min(list[i].first, f.first)
            if list[i].chained == true, f.chained != true { list[i].last = max(list[i].last, f.last); return }
            if f.chained == true { list[i].chained = true }
            if f.last >= list[i].last { list[i].last = f.last; list[i].what = f.what; list[i].reason = f.reason }
        } else {
            list.append(f)
            if list.count > limit, let old = list.indices.min(by: { list[$0].last < list[$1].last }) { list.remove(at: old) }
        }
    }

    /// The most serious first, then the latest.
    static func ordered(_ list: [AgentFinding]) -> [AgentFinding] {
        let rank = Dictionary(uniqueKeysWithValues: AgentFinding.Kind.allCases.enumerated().map { ($1, $0) })
        return list.sorted { a, b in
            let (ra, rb) = (rank[a.kind] ?? 0, rank[b.kind] ?? 0)
            return ra != rb ? ra < rb : a.last != b.last ? a.last > b.last : a.id < b.id
        }
    }

    /// The finding's events among those the list still holds: what Show in Trace lands on.
    static func events(of f: AgentFinding, in events: [ActivityEvent], project: String) -> [ActivityEvent] {
        events.filter { of($0, project: project)?.id == f.id }
    }

    private static func what(_ e: ActivityEvent) -> String {
        switch e.kind {
        case .exec: String(AgentActivity.commandTitle(e).prefix(300))
        case .file: AgentActivity.shortPath(e.target)
        case .net: e.host.isEmpty ? e.target : e.host
        }
    }

    /// Where a connection went, as one place you can block: the domain, else the address.
    static func site(_ e: ActivityEvent) -> String {
        if !e.host.isEmpty, e.hostSource != "ptr" { return DomainRegistry.registrable(e.host) ?? e.host.lowercased() }
        return (e.remoteHost ?? e.target).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    }

    /// The built-in protected place a file is in ("group:ssh"), nil for any other.
    static func placeID(_ e: ActivityEvent) -> String? {
        ProtectionPolicy.label(of: e.signaturePattern).flatMap(ProtectedGroup.group(forLabel:)).map { AppPlace.group($0.id) }
    }

    /// The folder a write outside the project counts under: two levels below your home (three in Library and for a
    /// dot folder's own parts), so a build that writes two thousand files elsewhere is one line.
    static func area(_ path: String) -> String {
        let home = AppPaths.userHome
        let inHome = path.hasPrefix(home + "/")
        let parts = (inHome ? String(path.dropFirst(home.count)) : path).split(separator: "/").map(String.init)
        let depth = parts.first == "Library" || !inHome ? 3 : 2
        guard parts.count > 1 else { return path }
        let kept = parts.prefix(min(depth, parts.count - 1))
        return (inHome ? home : "") + "/" + kept.joined(separator: "/")
    }
}

/// What you called fine, per project: it isn't listed or counted there again. It decides nothing else: patterns,
/// stories and protection stay as they are.
struct AgentFineList: Codable, Equatable, Sendable {
    /// Project folder → finding ids.
    var marks: [String: Set<String>] = [:]

    func has(_ id: String, project: String) -> Bool { marks[project]?.contains(id) == true }
    func count(_ project: String) -> Int { marks[project]?.count ?? 0 }
    mutating func mark(_ id: String, project: String) { marks[project, default: []].insert(id) }
    mutating func forget(_ project: String) { marks[project] = nil }
    mutating func unmark(_ id: String, project: String) {
        marks[project]?.remove(id)
        if marks[project]?.isEmpty == true { marks[project] = nil }
    }

    /// A session's events with what you called fine in its project marked, so every view agrees with the list.
    func quieted(_ events: [ActivityEvent], project: String, cwd: String) -> [ActivityEvent] {
        guard let mine = marks[project], !mine.isEmpty else { return events }
        return events.map { e in
            guard let f = AgentFindings.of(e, project: cwd), mine.contains(f.id) else { return e }
            var c = e
            c.quiet = .fine
            return c
        }
    }
}
