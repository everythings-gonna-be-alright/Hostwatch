import Foundation

/// Every Hostwatch setting, sealed through `Vault` in one file instead of the preferences file, which any program
/// running as you can rewrite (`defaults write`). A `UserDefaults`, so engines and `@AppStorage(key, store: .sealed)`
/// keep their code: reads come from memory, changes are written off the main thread (ADR 0046).
/// Only AppKit's own keys (window frames, open panels) stay in the preferences file.
final class SealedDefaults: UserDefaults {   // `values`, `registered`, `dirty`, `saving` only touched under `lock`
    static let fileName = "settings.plist"

    /// A test run gets a scratch file, and nothing moves out of the real preferences. So does the root collector:
    /// it has no settings, and reaching for a data key as root would make one of its own.
    nonisolated(unsafe) static let shared: SealedDefaults = {   // its state is only touched under its lock
        if Vault.isTestProcess || getuid() == 0 { return scratch() }
        let sealed = SealedDefaults(url: AppPaths.support.appendingPathComponent(fileName))
        sealed.moveIn(from: .standard, domain: Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName,
                      quiet: SealedPreferences(url: SealedPreferences.fileURL), freshInstall: Vault.shared.madeKeyThisRun)
        return sealed
    }()

    /// A throwaway store in the temporary folder: tests and the command-line replays.
    static func scratch() -> SealedDefaults {
        SealedDefaults(url: FileManager.default.temporaryDirectory.appendingPathComponent("hw-settings-\(UUID().uuidString).plist"))
    }

    let url: URL
    private let lock = NSLock()
    private var values: [String: Any]
    private var registered: [String: Any] = [:]
    /// Keys changed since the last write: only these are laid over the file, so another process's keys survive.
    private var dirty = Set<String>()
    private var saving = false

    init(url: URL) {
        self.url = url
        values = Self.load(url) ?? [:]
        super.init(suiteName: nil)!
    }

    // MARK: Reading

    override func object(forKey key: String) -> Any? {
        lock.lock(); defer { lock.unlock() }
        return values[key] ?? registered[key]
    }

    override func value(forKey key: String) -> Any? { object(forKey: key) }
    override func string(forKey key: String) -> String? { object(forKey: key) as? String }
    override func array(forKey key: String) -> [Any]? { object(forKey: key) as? [Any] }
    override func dictionary(forKey key: String) -> [String: Any]? { object(forKey: key) as? [String: Any] }
    override func data(forKey key: String) -> Data? { object(forKey: key) as? Data }
    override func stringArray(forKey key: String) -> [String]? { object(forKey: key) as? [String] }

    override func integer(forKey key: String) -> Int {
        switch object(forKey: key) {
        case let n as NSNumber: return n.intValue
        case let s as String: return Int(s) ?? Int(Double(s) ?? 0)
        default: return 0
        }
    }

    override func double(forKey key: String) -> Double {
        switch object(forKey: key) {
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s) ?? 0
        default: return 0
        }
    }

    override func float(forKey key: String) -> Float { Float(double(forKey: key)) }

    override func bool(forKey key: String) -> Bool {
        switch object(forKey: key) {
        case let n as NSNumber: return n.boolValue
        case let s as String: return ["yes", "true", "1"].contains(s.lowercased())
        default: return false
        }
    }

    override func url(forKey key: String) -> URL? {
        guard let s = string(forKey: key) else { return nil }
        return s.hasPrefix("/") || s.hasPrefix("~") ? URL(fileURLWithPath: (s as NSString).expandingTildeInPath) : URL(string: s)
    }

    override func dictionaryRepresentation() -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        return registered.merging(values) { _, set in set }
    }

    override func persistentDomain(forName domainName: String) -> [String: Any]? {
        lock.lock(); defer { lock.unlock() }
        return values
    }

    override func register(defaults: [String: Any]) {
        lock.lock(); defer { lock.unlock() }
        registered.merge(defaults) { _, new in new }
    }

    // MARK: Writing

    override func set(_ value: Any?, forKey key: String) {
        guard let value else { removeObject(forKey: key); return }
        change(key, to: value)
    }

    override func setValue(_ value: Any?, forKey key: String) { set(value, forKey: key) }
    override func set(_ value: Int, forKey key: String) { change(key, to: value) }
    override func set(_ value: Float, forKey key: String) { change(key, to: value) }
    override func set(_ value: Double, forKey key: String) { change(key, to: value) }
    override func set(_ value: Bool, forKey key: String) { change(key, to: value) }
    override func set(_ url: URL?, forKey key: String) {
        guard let url else { removeObject(forKey: key); return }
        change(key, to: url.isFileURL ? url.path : url.absoluteString)
    }

    override func removeObject(forKey key: String) { change(key, to: nil) }

    override func removePersistentDomain(forName domainName: String) {
        let keys: [String] = { lock.lock(); defer { lock.unlock() }; return Array(values.keys) }()
        keys.forEach(removeObject(forKey:))
    }

    @discardableResult override func synchronize() -> Bool { flush(sync: false); return true }

    /// Observers (`@AppStorage`) hear of the change: they read back, so the lock is not held while they run.
    private func change(_ key: String, to value: Any?) {
        willChangeValue(forKey: key)
        lock.lock()
        values[key] = value.map { $0 as AnyObject }   // bridged as UserDefaults returns it: `as? Bool` on a stored 1 works
        dirty.insert(key)
        let schedule = !saving
        saving = true
        lock.unlock()
        didChangeValue(forKey: key)
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: self)
        // Changes made together (a slider dragged, a reset) land in one write.
        nonisolated(unsafe) let store = self   // its state is only touched under its lock
        if schedule { DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) { store.flush(sync: false) } }
    }

    /// Writes what changed. `sync`: at quit and before a reset exits, written before returning.
    func flush(sync: Bool) {
        lock.lock()
        let changed = dirty.map { ($0, values[$0]) }
        let fallback = values
        dirty.removeAll()
        saving = false
        lock.unlock()
        guard !changed.isEmpty else { return }
        let job = Job(url: url, changed: changed, fallback: fallback)
        DiskWriter.write(sync: sync) { job.run() }
    }

    /// One write: the file as it is now, with this process's changes laid over it.
    private struct Job: @unchecked Sendable {   // plist values copied out of the lock, never shared after
        let url: URL
        let changed: [(String, Any?)]
        let fallback: [String: Any]

        func run() {
            // A key that exists but can't be opened: writing would put plain settings over sealed ones.
            guard !Vault.shared.isLocked else { return }
            var merged = SealedDefaults.load(url) ?? fallback
            for (key, value) in changed { merged[key] = value }
            guard let data = try? PropertyListSerialization.data(fromPropertyList: merged, format: .binary, options: 0) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Vault.shared.write(data, to: url)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    fileprivate static func load(_ url: URL) -> [String: Any]? {
        guard let data = Vault.shared.read(url) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    // MARK: Moving in

    /// Keys macOS writes for the app itself (window frames, panels) stay in the preferences file, and so does the
    /// old bundle identifier's marker, which `Migration` reads before any setting.
    static func isSystemKey(_ key: String) -> Bool {
        key == Migration.markerKey || ["NS", "Apple", "com.apple.", "AK", "WebKit"].contains { key.hasPrefix($0) }
    }

    /// Set once the preferences file was emptied into this store: it is never read again.
    static let movedKey = "settingsMovedIn"

    /// Settings found when the sealed store had no record of moving in, on a Mac whose data key already existed:
    /// the first launch after updating from 0.30, or a program that removed the store and wrote the preferences file.
    /// Hostwatch can't tell these apart, so nothing is taken in until you decide (`decide`, ADR 0046).
    struct Review: Sendable {
        /// What the preferences file holds, AppKit's keys left out. Empty: the store was just gone.
        var found: [String: String]
        var keys: [String]
    }

    private var pendingReview: Review?
    var review: Review? { lock.lock(); defer { lock.unlock() }; return pendingReview }

    /// Once per store: a fresh install (the run that made the data key) takes nothing in. Otherwise what's in the
    /// preferences file waits for your answer. Deleting the store never brings anything in by itself.
    func moveIn(from defaults: UserDefaults, domain: String, quiet: SealedPreferences, freshInstall: Bool) {
        guard object(forKey: Self.movedKey) == nil else { return }
        let found = (defaults.persistentDomain(forName: domain) ?? [:]).filter { !Self.isSystemKey($0.key) }
        if freshInstall { settle(found.keys, in: defaults); return }
        let review = Review(found: found.mapValues { Self.describe($0) }, keys: Array(found.keys))
        lock.lock(); pendingReview = review; lock.unlock()
    }

    /// Your answer: bring in what the preferences file holds (it's yours, from before), or start from the defaults.
    /// Either way the preferences file is emptied and you're never asked again.
    func decide(bringIn: Bool, from defaults: UserDefaults = .standard, quiet: SealedPreferences? = nil) {
        lock.lock(); let review = pendingReview; pendingReview = nil; lock.unlock()
        guard let review else { return }
        if bringIn {
            (quiet ?? SealedPreferences.shared).migrate(from: defaults)
            for key in review.keys where !SealedPreferences.movedKeys.contains(key) && object(forKey: key) == nil {
                if let value = defaults.object(forKey: key) { set(value, forKey: key) }
            }
        }
        settle(review.keys, in: defaults)
    }

    /// Marks the move done, then empties the preferences file: removed only once sealed, so a failed write leaves
    /// them where they were.
    private func settle(_ keys: some Sequence<String>, in defaults: UserDefaults) {
        set(true, forKey: Self.movedKey)
        flush(sync: true)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        for key in keys { defaults.removeObject(forKey: key) }
    }

    /// A value as a short line, for the review.
    static func describe(_ value: Any) -> String {
        switch value {
        case let a as [Any]: return a.count == 1 ? "1 entry" : "\(a.count) entries"
        case let d as [String: Any]: return d.count == 1 ? "1 entry" : "\(d.count) entries"
        case is Data: return "saved data"
        case let n as NSNumber where CFGetTypeID(n) == CFBooleanGetTypeID(): return n.boolValue ? "on" : "off"
        default: return "\(value)"
        }
    }

    /// Settings reset: AppKit's window frames go too.
    static func forgetSystemKeys() {
        let domain = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
        UserDefaults.standard.removePersistentDomain(forName: domain)
    }
}

extension UserDefaults {
    /// Hostwatch's settings: `@AppStorage(key, store: .sealed)`, never the plain preferences file.
    static var sealed: UserDefaults { SealedDefaults.shared }
}
