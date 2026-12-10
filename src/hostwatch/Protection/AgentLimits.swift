import Foundation

// Limits for the coding agents of one project: places they may not open, sites they may not reach, or the only sites
// they may. They hold for everything a session starts. source: docs/adr/0032-agents-look-pause-limits.md

struct AgentLimits: Codable, Equatable, Identifiable, Sendable {
    /// The project folder (a repository's main folder, its worktrees too).
    var project: String
    var on = true
    /// Built-in places ("group:ssh") and your folders and files, all blocked.
    var places: [AppPlace] = []
    var blockedSites: [String] = []
    /// Only `sites` may be reached (and the local network, and the agent's own service).
    var onlySites = false
    var sites: [String] = []

    var id: String { project }
    var name: String { (project as NSString).lastPathComponent }
    var isEmpty: Bool { places.isEmpty && blockedSites.isEmpty && !onlySites }
    var count: Int { places.count + blockedSites.count + (onlySites ? 1 : 0) }

    /// Built-in places a limit can name. Not the keychain: every program reads its files through macOS's own
    /// library, so a limit there would stop git and curl. Their passwords stay behind macOS's own question.
    static var groups: [ProtectedGroup] { ProtectedGroup.all.filter { $0.id != "keychain" } }
}

enum AgentLimitPolicy {
    /// The limits a session is under: its project's, the deepest folder that holds it. By the folder it started in and
    /// by its repository, so a worktree elsewhere keeps its project's limits.
    static func limits(for s: AgentSession, in all: [AgentLimits]) -> AgentLimits? {
        limits(root: s.root, cwd: s.cwd, in: all)
    }

    static func limits(root: String?, cwd: String, in all: [AgentLimits]) -> AgentLimits? {
        all.filter { l in l.on && !l.isEmpty && (l.project == root || !cwd.isEmpty && AccessRules.covers(l.project, cwd)) }
            .max { $0.project.count < $1.project.count }
    }

    /// Why the project's agents may not do this, or nil when they may.
    /// `own`: the agent itself made it, not a command it started.
    static func refusal(_ e: ActivityEvent, agent: CodingAgent, own: Bool, limits l: AgentLimits, home: String = AppPaths.userHome) -> String? {
        switch e.kind {
        case .exec: return nil
        case .file:
            return refusal(path: e.target, group: ProtectionPolicy.label(of: e.signaturePattern).flatMap(ProtectedGroup.group(forLabel:))?.id,
                           writes: e.extra.contains("w"), limits: l, home: home)
        case .net:
            // Seen only after it closed, its address a guess: nothing to act on.
            guard !e.inferred, let ip = e.remoteHost?.trimmingCharacters(in: CharacterSet(charactersIn: "[]")), !ip.isEmpty, ip != "?" else { return nil }
            return refusal(host: e.hostSource == "ptr" ? "" : e.host, ip: ip, service: own ? agent.service : [], limits: l)
        }
    }

    static func refusal(path: String, group: String? = nil, writes: Bool, limits l: AgentLimits, home: String = AppPaths.userHome) -> String? {
        l.places.first { $0.on && $0.depth(path: path, group: group, writes: writes, home: home) != nil }
            .map { "agents in \(l.name) may not open \($0.title)" }
    }

    /// `service`: the agent's own, let through for the agent itself only. A command could send your files there.
    static func refusal(host: String, ip: String, service: [String] = [], limits l: AgentLimits) -> String? {
        let place = host.isEmpty ? ip : host
        if l.blockedSites.contains(where: { covers($0, host: host, ip: ip) }) { return "agents in \(l.name) may not reach \(place)" }
        guard l.onlySites else { return nil }
        if SignatureBuilder.localBuckets.contains(SignatureBuilder.hostBucket(ip)) || host == "localhost" { return nil }
        if (l.sites + service).contains(where: { covers($0, host: host, ip: ip) }) { return nil }
        return "agents in \(l.name) may only reach the sites you listed, not \(place)"
    }

    private static func covers(_ site: String, host: String, ip: String) -> Bool {
        Destination(target: site.lowercased()).covers(host: host, ip: ip)
    }

    /// A Claude Code tool call that names something a limit covers, judged before it runs (the guard's hook). By its
    /// words alone: a path built by a script shows only when it is opened, which is stopped then.
    static func refusal(tool: String, input: [String: Any], cwd: String, limits l: AgentLimits, home: String = AppPaths.userHome) -> String? {
        let g = CommandGuard(home: home)
        switch tool {
        case "Bash":
            let (shell, _) = CommandGuard.splitHeredocs(input["command"] as? String ?? "")
            let text = g.expandHome(CommandGuard.commitMessage.replace(shell, with: "git commit -m ''"))
            for segment in CommandGuard.segments(text) {
                let tokens = CommandGuard.tokens(segment)
                let writer = tokens.contains { writers.contains(($0 as NSString).lastPathComponent) }
                for token in tokens {
                    if let host = host(inURL: token) {
                        if let why = refusal(host: host, ip: "", limits: l) { return why }
                        continue
                    }
                    // "--file=/x", "2>/x", "</x", "@/x" (curl's upload): the path inside the word.
                    let word = token.split(separator: "=").last.map(String.init) ?? token
                    let lead = word.prefix { "<>@&0123456789".contains($0) }
                    let path = String(word.dropFirst(lead.count))
                    if ["/", "~/", "./", "../"].contains(where: path.hasPrefix),
                       let why = refusal(path: g.resolve(path, cwd: cwd), writes: writer || lead.contains(">"), limits: l, home: home) { return why }
                }
            }
            return nil
        case "WebFetch":
            return host(inURL: input["url"] as? String ?? "").flatMap { refusal(host: $0, ip: "", limits: l) }
        default:
            let path = input["file_path"] as? String ?? input["notebook_path"] as? String ?? input["path"] as? String ?? ""
            guard !path.isEmpty else { return nil }
            return refusal(path: g.resolve(path, cwd: cwd), writes: !["Read", "Grep", "Glob"].contains(tool), limits: l, home: home)
        }
    }

    /// Commands that change the files they name: some places are limited for writing only.
    private static let writers: Set<String> = ["cp", "mv", "rm", "tee", "touch", "ln", "install", "sed", "mkdir", "dd", "rsync", "chmod", "defaults"]

    /// Why a place can't be a limit, or nil: one that holds the project, your home or the agent's own files would stop
    /// everything the agent does.
    static func refusal(adding path: String, project: String, home: String = AppPaths.userHome) -> String? {
        if AccessRules.covers(path, project) { return "The project is in this folder, so its agents couldn't work at all." }
        if AccessRules.covers(path, home) { return "This folder holds your home folder. Pick a folder inside it." }
        let own = ["/.claude", "/.codex", "/.cursor", "/.gemini"].map { home + $0 }
        if own.contains(where: { AccessRules.covers($0, path) }) { return "Agents keep their own settings and conversations here, so they couldn't start." }
        if ["/usr", "/bin", "/System", "/Library", "/opt", "/private", "/dev"].contains(path) { return "Every program reads from here. Pick a folder inside it." }
        return nil
    }

    private static func host(inURL text: String) -> String? {
        guard let r = text.range(of: #"https?://[^\s'"]+"#, options: .regularExpression) else { return nil }
        return URL(string: String(text[r]))?.host
    }
}

extension CodingAgent {
    /// Where the agent itself talks to: never cut off by "only these sites", or it could not work at all.
    var service: [String] {
        switch self {
        case .claude: ["anthropic.com", "claude.ai", "claude.com"]
        case .codex: ["openai.com", "chatgpt.com"]
        case .cursor: ["cursor.sh", "cursor.com"]
        case .gemini: ["googleapis.com", "google.com"]
        }
    }
}

extension AgentLimits {
    /// What changed, for the decision log: the act, and what it was about.
    static func changes(_ old: AgentLimits, _ new: AgentLimits) -> [(action: String, subject: String, allow: Bool)] {
        var out: [(String, String, Bool)] = []
        let was = old.places.map(\.title), now = new.places.map(\.title)
        out += now.filter { !was.contains($0) }.map { ("Blocked", $0, false) }
        out += was.filter { !now.contains($0) }.map { ("Unblocked", $0, true) }
        out += new.blockedSites.filter { !old.blockedSites.contains($0) }.map { ("Blocked", $0, false) }
        out += old.blockedSites.filter { !new.blockedSites.contains($0) }.map { ("Unblocked", $0, true) }
        if old.onlySites != new.onlySites { out.append((new.onlySites ? "Turned On" : "Turned Off", "only the listed sites", !new.onlySites)) }
        out += new.sites.filter { !old.sites.contains($0) }.map { ("Allowed", $0, true) }
        out += old.sites.filter { !new.sites.contains($0) && !new.blockedSites.contains($0) }.map { ("Removed", $0, false) }
        if old.on != new.on, !new.isEmpty { out.append((new.on ? "Turned On" : "Turned Off", "the project's limits", !new.on)) }
        return out.map { ($0.0, "agents in \(new.name): \($0.1)", $0.2) }
    }
}

/// Your limits, kept sealed: an agent could rewrite plain settings.
@MainActor
final class AgentLimitsStore: ObservableObject {
    @Published private(set) var all: [AgentLimits] = []
    private let fileURL: URL?
    /// Before and after: the collector forgets the answers it remembers, and the decision log notes it.
    var onChange: ((_ old: AgentLimits, _ new: AgentLimits) -> Void)?

    init(fileURL: URL? = AppPaths.support.appendingPathComponent("agent-limits.json")) {
        self.fileURL = fileURL
        if let fileURL, let data = Vault.shared.read(fileURL), let saved = try? JSONDecoder().decode([AgentLimits].self, from: data) {
            all = saved
        }
    }

    func limits(project: String) -> AgentLimits { all.first { $0.project == project } ?? AgentLimits(project: project) }

    /// Changes one project's limits. Emptied, they go.
    func edit(_ project: String, _ change: (inout AgentLimits) -> Void) {
        guard !project.isEmpty else { return }
        let old = limits(project: project)
        var l = old
        change(&l)
        var list = all.filter { $0.project != project }
        if !l.isEmpty || !l.sites.isEmpty { list.append(l) }
        guard list != all else { return }
        all = list.sorted { $0.project < $1.project }
        onChange?(old, l)
        guard let fileURL else { return }
        let saved = all
        DiskWriter.write(sync: false) {
            if let data = try? JSONEncoder().encode(saved) { try? Vault.shared.write(data, to: fileURL) }
        }
    }

    func blockPlace(_ place: String, isFolder: Bool = true, in project: String) {
        edit(project) { l in
            l.on = true
            if !l.places.contains(where: { $0.place == place }) { l.places.append(AppPlace(place: place, isFolder: isFolder)) }
        }
    }

    func blockSite(_ site: String, in project: String) {
        edit(project) { l in
            l.on = true
            l.sites.removeAll { $0 == site }
            if !l.blockedSites.contains(site) { l.blockedSites.append(site) }
        }
    }

    /// Undo of a block: only what it added goes, whatever you changed since stays. `was`: the limits before it.
    func takeBack(site: String, in project: String, was: AgentLimits) {
        edit(project) { l in
            if !was.blockedSites.contains(site) { l.blockedSites.removeAll { $0 == site } }
            if was.sites.contains(site), !l.sites.contains(site) { l.sites.append(site) }
            if !was.on { l.on = false }
        }
    }

    func takeBack(place: String, in project: String, was: AgentLimits) {
        edit(project) { l in
            if !was.places.contains(where: { $0.place == place }) { l.places.removeAll { $0.place == place } }
            if !was.on { l.on = false }
        }
    }
}
