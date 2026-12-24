import Foundation

/// The patterns in memory, noting which changed since the last save. Every write goes through here, so a change can't
/// be left out of the journal.
struct TrackedPatterns {
    private(set) var all: [String: SignatureEntry] = [:]
    /// Written, added or removed since the last `takeChanges`.
    private(set) var touched = Set<String>()

    subscript(key: String) -> SignatureEntry? {
        get { all[key] }
        set {
            guard all[key] != newValue else { return }           // rules applied again leave most as they were
            all[key] = newValue
            touched.insert(key)
        }
    }

    mutating func replaceAll(_ new: [String: SignatureEntry]) {
        for key in all.keys where new[key] == nil { self[key] = nil }
        for (key, e) in new { self[key] = e }
    }

    mutating func removeAll() {
        touched.formUnion(all.keys)
        all.removeAll()
    }

    /// As read from disk: nothing to save.
    init(_ saved: [String: SignatureEntry] = [:]) { all = saved }

    mutating func takeChanges() -> (set: [SignatureEntry], gone: [String]) {
        var set: [SignatureEntry] = [], gone: [String] = []
        for key in touched { if let e = all[key] { set.append(e) } else { gone.append(key) } }
        touched.removeAll()
        return (set, gone)
    }
}

/// The patterns on disk: a snapshot (signatures-v2.json) and a journal of what changed since. source:
/// docs/adr/0052-decisions-go-to-the-journal.md
///
/// Crash-safe: the snapshot is replaced whole and carries a generation, journal lines of another one are ignored. Each
/// save is one sealed line, so it is there whole or not at all.
struct PatternFile: Sendable {
    let snapshot: URL
    var journal: URL { snapshot.deletingPathExtension().appendingPathExtension("journal") }

    init(directory: URL) { snapshot = directory.appendingPathComponent("signatures-v2.json") }

    /// What is saved besides the patterns: small, written whole when any of it changed.
    struct Extras: Codable, Sendable {
        var processRules: [SignatureEntry] = []
        var merges: [PatternMerge] = []
        var aliases: [String: String] = [:]
        var upgradeNotice: UpgradeNotice?
    }

    struct Saved: Sendable {
        var entries: [String: SignatureEntry]
        var extras: Extras
        var generation: Int
        /// The number of the last journal line applied.
        var sequence = 0
    }

    private struct Snapshot: Codable {
        var entries: [SignatureEntry]
        var processRules: [SignatureEntry]
        var merges: [PatternMerge]?
        var aliases: [String: String]?
        /// Which journal lines belong to this snapshot (nil: written before the journal existed).
        var generation: Int?
        var upgradeNotice: UpgradeNotice?
    }

    /// One save, for the snapshot of generation `g`. `s` only grows: a line copied back in behind a newer one (an old
    /// Safe after your Block) is ignored.
    struct Change: Codable, Sendable {
        var g: Int
        var s: Int?
        var set: [SignatureEntry]?
        var gone: [String]?
        var extras: Extras?
        /// Up to 0.30.1: one pattern a line, no number.
        var e: SignatureEntry?
    }

    // MARK: Reading

    /// Snapshot and journal together. Nil when nothing is saved, or it isn't Hostwatch's.
    func read() -> Saved? {
        // The journal first: read after the snapshot, it could have just been folded into a newer one and be gone.
        let lines = try? Data(contentsOf: journal)
        guard let data = Vault.shared.read(snapshot) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snap = try? decoder.decode(Snapshot.self, from: data) else { return nil }
        var saved = Saved(entries: Dictionary(snap.entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }),
                          extras: Extras(processRules: snap.processRules, merges: snap.merges ?? [], aliases: snap.aliases ?? [:],
                                         upgradeNotice: snap.upgradeNotice),
                          generation: snap.generation ?? 0)
        guard let lines else { return saved }
        for raw in lines.split(separator: 0x0A) {
            autoreleasepool {
                guard let line = Vault.shared.openLine(Data(raw)), let change = try? decoder.decode(Change.self, from: line) else { return }
                Self.apply(change, to: &saved)
            }
        }
        return saved
    }

    static func apply(_ c: Change, to saved: inout Saved) {
        guard c.g == saved.generation else { return }
        guard let s = c.s else {
            if saved.sequence == 0, let e = c.e { saved.entries[e.id] = e }
            return
        }
        guard s > saved.sequence else { return }
        saved.sequence = s
        for e in c.set ?? [] { saved.entries[e.id] = e }
        for key in c.gone ?? [] { saved.entries[key] = nil }
        if let extras = c.extras { saved.extras = extras }
    }

    // MARK: Writing (on the store's writer queue)

    /// A new snapshot, the journal folded into it. False when it couldn't be written: the old one still stands.
    func write(_ saved: Saved) -> Bool {
        autoreleasepool {
            let snap = Snapshot(entries: Array(saved.entries.values), processRules: saved.extras.processRules, merges: saved.extras.merges,
                                aliases: saved.extras.aliases, generation: saved.generation, upgradeNotice: saved.extras.upgradeNotice)
            guard let data = try? Self.encoder.encode(snap), (try? Vault.shared.write(data, to: snapshot)) != nil else { return false }
            try? FileManager.default.removeItem(at: journal)           // its lines were for the previous generation
            return true
        }
    }

    func append(_ change: Change) -> Bool {
        autoreleasepool {
            guard let line = try? Self.encoder.encode(change) else { return false }
            // A line break first: a line cut short by a crash would swallow this one.
            let out = Data([0x0A]) + Vault.shared.sealLine(line)
            if !FileManager.default.fileExists(atPath: journal.path) {
                return FileManager.default.createFile(atPath: journal.path, contents: out, attributes: [.posixPermissions: 0o600])
            }
            guard let h = try? FileHandle(forWritingTo: journal) else { return false }
            defer { try? h.close() }
            return (try? h.seekToEnd()) != nil && (try? h.write(contentsOf: out)) != nil
        }
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    /// The journal is as big as the snapshot: folding it in costs no more than it already has.
    var journalIsFull: Bool { Self.size(journal) > max(Self.size(snapshot), 1_000_000) }

    private static func size(_ url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
    }
}
