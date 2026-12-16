import Foundation

/// The choices that make Hostwatch stay quiet: trusted developers, muted chains, signs marked Not a Threat, the
/// firewall's mode. Sealed through `Vault`, never in the preferences file, which any program running as you can
/// write: adding itself there silenced Hostwatch from the next launch (ADR 0045). Read from disk each time, so the
/// MCP server sees what the app last saved. Deleting the file only makes Hostwatch stricter, the firewall aside.
final class SealedPreferences: @unchecked Sendable {   // the file is only read and written under `lock`
    struct Values: Codable, Equatable {
        var trustedTeams: [String]?
        var trustedTeamsSeeded: Bool?
        var ignoredStories: [String]?
        var storyExceptions: [String]?
        var firewallMode: String?
    }

    /// The preference keys these values lived under before 0.31.
    static let movedKeys = ["trustedTeams", "trustedTeamsSeeded", "ignoredStories", "storyExceptions", "firewallMode"]

    /// A test run gets a scratch file: one sealed with the test key would replace the real choices.
    static let shared: SealedPreferences = {
        if Vault.isTestProcess {
            return SealedPreferences(url: FileManager.default.temporaryDirectory
                .appendingPathComponent("hw-sealed-\(UUID().uuidString).json"))
        }
        let prefs = SealedPreferences(url: AppPaths.support.appendingPathComponent("quiet.json"))
        prefs.migrate(from: .standard)
        return prefs
    }()

    let url: URL
    private let lock = NSLock()

    init(url: URL) { self.url = url }

    var values: Values {
        lock.lock(); defer { lock.unlock() }
        return load()
    }

    /// Read, change, write: one step, so two changes never undo each other.
    func update(_ change: (inout Values) -> Void) {
        lock.lock(); defer { lock.unlock() }
        var v = load()
        let before = v
        change(&v)
        guard v != before else { return }
        save(v)
    }

    /// Once, after an update from a version that kept these in the preferences file: they move here and leave it.
    /// A value already sealed wins, so a key written to the preferences file later is never taken in.
    func migrate(from defaults: UserDefaults) {
        let found = Self.movedKeys.filter { defaults.object(forKey: $0) != nil }
        guard !found.isEmpty else { return }
        update { v in
            if v.trustedTeams == nil { v.trustedTeams = defaults.stringArray(forKey: "trustedTeams") }
            if v.trustedTeamsSeeded == nil, defaults.object(forKey: "trustedTeamsSeeded") != nil {
                v.trustedTeamsSeeded = defaults.bool(forKey: "trustedTeamsSeeded")
            }
            if v.ignoredStories == nil { v.ignoredStories = defaults.stringArray(forKey: "ignoredStories") }
            if v.storyExceptions == nil { v.storyExceptions = defaults.stringArray(forKey: "storyExceptions") }
            if v.firewallMode == nil { v.firewallMode = defaults.string(forKey: "firewallMode") }
        }
        // Removed only once sealed: a failed write leaves them where they were, for the next launch.
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        for key in found { defaults.removeObject(forKey: key) }
    }

    private func load() -> Values {
        guard let data = Vault.shared.read(url) else { return Values() }
        return (try? JSONDecoder().decode(Values.self, from: data)) ?? Values()
    }

    private func save(_ v: Values) {
        guard let data = try? JSONEncoder().encode(v) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Vault.shared.write(data, to: url)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
