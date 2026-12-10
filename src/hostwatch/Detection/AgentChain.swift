import Foundation

// A command an agent runs, judged by what came before it in the session: where the program came from, and what the
// same command read before it went online. Pure: events in, a mark out. Stories judges one process tree for the whole
// Mac. This follows files from one command to the next. source: docs/adr/0033-agent-commands-judged-by-their-chain.md

struct AgentChain {
    /// What the chain says about one event, kept on it: the list, the trace and the graph then agree.
    indirect enum Mark: Equatable, Sendable {
        /// It runs a program this session compiled in a temporary folder.
        case built
        /// It runs something this session downloaded.
        case downloaded(file: String, with: String)
        /// It goes online after its command read a secret, itself or through a file another command copied it to.
        case sent(Secret)
    }

    struct Secret: Equatable, Sendable {
        /// "SSH keys", as the pattern names the place.
        var label: String
        var program: String
        var path: String
        var at: Double
    }

    private enum Origin: Equatable { case download(String), build }

    /// How long after a secret a connection is still the same story.
    static let memory: Double = 600

    /// The agent's processes: what one of them starts is a command.
    private var agents: Set<Int>
    private var parents = BoundedMap<Int, Int>(limit: 4_096)
    private var exact = BoundedMap<String, Origin>(limit: 2_000)
    /// By file name, for the paths a command line gives without a folder.
    private var named = BoundedMap<String, Origin>(limit: 2_000)
    /// Those only ever given without a folder.
    private var bare = BoundedMap<String, Origin>(limit: 2_000)
    private var secrets = BoundedMap<Int, Secret>(limit: 200)
    private var carriers = BoundedMap<String, Secret>(limit: 100)
    private var carried: [String] = []
    private var wrote = BoundedMap<Int, [String]>(limit: 1_000)
    private var unpacking = BoundedMap<Int, String>(limit: 200)
    /// Commands whose download goes down a pipe.
    private var piped = BoundedMap<Int, String>(limit: 200)

    init(agents: Set<Int>) { self.agents = agents }

    mutating func join(_ pid: Int) { agents.insert(pid) }

    mutating func learn(_ e: ActivityEvent) -> Mark? {
        if !agents.contains(e.pid), e.ppid > 1, e.kind == .exec || parents[e.pid] == nil { parents[e.pid] = e.ppid }
        guard let command = command(of: e.pid) else { return nil }         // the agent itself: no command's doing
        switch e.kind {
        case .exec: return launched(e, command)
        case .file: touched(e, command); return nil
        case .net:
            guard let s = secrets[command], e.quiet == .none, e.ts >= s.at, e.ts - s.at < Self.memory, NetSignals.isPublic(e) else { return nil }
            return .sent(s)
        }
    }

    /// The process the agent started that this one belongs to, nil for the agent itself.
    private func command(of pid: Int) -> Int? {
        guard !agents.contains(pid) else { return nil }
        var p = pid
        for _ in 0..<64 {
            guard let parent = parents[p], !agents.contains(parent), parent > 1 else { return p }
            p = parent
        }
        return p
    }

    // MARK: Launches

    private mutating func launched(_ e: ActivityEvent, _ command: Int) -> Mark? {
        let name = Self.base(e.target).lowercased(), words = SignatureBuilder.shellTokens(e.args).dropFirst().map { $0 }
        for path in carried where e.args.contains(path) { if let s = carriers[path] { secrets[command] = later(s, e.ts) } }
        // A tool by its name counts only from where tools are installed: anyone can name a file in /tmp "ld".
        if !SignatureBuilder.isDropZone(SignatureBuilder.normalize(e.target)) {
            if Self.downloaders.contains(name) {
                let files = Self.outputs(words, name: name) + (wrote[e.pid] ?? [])          // `curl … > x`: the shell opened x
                for f in files { remember(f, .download(name)) }
                if files.isEmpty { piped[command] = name }
            } else if Self.builders.contains(name) {
                for f in Self.outputs(words, name: name) { remember(f, .build) }
            } else if Self.unpackers.contains(name) {
                let from = words.compactMap { origin(of: $0) }.first { $0 != .build }
                if case .download(let tool)? = from { unpacking[e.pid] = tool } else if let tool = piped[command] { unpacking[e.pid] = tool }
            }
        }
        switch origin(of: e.target) {
        case .download(let tool)?: return .downloaded(file: e.target, with: tool)
        case .build?: if e.signatureRisk == .high, e.signatureReason.contains("temp") { return .built }
        case nil: break
        }
        if let script = Self.script(words, name: name), case .download(let tool)? = origin(of: script) { return .downloaded(file: script, with: tool) }
        return nil
    }

    /// The script an interpreter was given: its first word that is no option. Inline code has none.
    private static func script(_ words: [String], name: String) -> String? {
        guard name.hasPrefix("python") || SignatureBuilder.interpreters.contains(name),
              !words.contains(where: { ["-c", "-e", "-E", "--eval", "-m", "-lc"].contains($0) }) else { return nil }
        return words.first { !$0.hasPrefix("-") }
    }

    /// The files a download or a compiler was told to write.
    private static func outputs(_ words: [String], name: String) -> [String] {
        var out: [String] = []
        for (i, w) in words.enumerated() {
            let short = w.hasPrefix("-") && !w.hasPrefix("--")
            if ["--output", "--output-document"].contains(w) || short && w.hasSuffix("o") && name != "wget" || name == "wget" && w == "-O" {
                if i + 1 < words.count, words[i + 1] != "-" { out.append(words[i + 1]) }
            } else if let r = w.range(of: "--output=") {
                out.append(String(w[r.upperBound...]))
            } else if w == "--remote-name" || short && name == "curl" && w.contains("O") {
                out += words.filter { $0.contains("://") }.compactMap { URL(string: $0)?.lastPathComponent }.filter { !$0.isEmpty && $0 != "/" }
            }
        }
        return out
    }

    // MARK: Files

    private mutating func touched(_ e: ActivityEvent, _ command: Int) {
        let path = Self.plain(e.target)
        if e.extra.contains("w") {
            let name = Self.base(e.proc).lowercased()
            if !SignatureBuilder.isDropZone(SignatureBuilder.normalize(e.proc)) {
                if let tool = unpacking[e.pid] { remember(path, .download(tool)) }
                else if Self.downloaders.contains(name) { remember(path, .download(name)) }
                else if Self.builders.contains(name) { remember(path, .build) }
            }
            // The first few: a copy of a key is one file, a build writes thousands.
            if (wrote[e.pid]?.count ?? 0) < 8 { wrote[e.pid] = (wrote[e.pid] ?? []) + [path] }
            if let s = secrets[command], s.program == e.name, (wrote[e.pid]?.count ?? 0) < 8 { carry(s, in: path) }
        } else if e.quiet == .none, e.signatureRisk == .high, let label = ProtectionPolicy.label(of: e.signaturePattern), label != "persistence" {
            let s = Secret(label: label, program: e.name, path: e.target, at: e.ts)
            secrets[command] = s
            for f in wrote[e.pid] ?? [] { carry(s, in: f) }                // `cat key > x` opens x first
        } else if let s = carriers[path], secrets[command]?.path != s.path {
            secrets[command] = later(s, e.ts)
        }
    }

    private mutating func carry(_ s: Secret, in path: String) {
        guard !path.hasPrefix("/dev/") else { return }
        if carriers[path] == nil { carried.append(path); if carried.count > carriers.limit { carried.removeFirst() } }
        carriers[path] = s
    }

    private func later(_ s: Secret, _ at: Double) -> Secret { var c = s; c.at = at; return c }

    private mutating func remember(_ path: String, _ origin: Origin) {
        let p = Self.plain(path)
        if p.hasPrefix("/") { exact[p] = origin } else { bare[Self.base(p)] = origin }
        named[Self.base(p)] = origin
    }

    /// A full path is looked up as it is, unless the file was only ever named without its folder.
    private func origin(of path: String) -> Origin? {
        let p = Self.plain(path)
        guard !p.isEmpty, !SignatureBuilder.isSealedSystem(p) else { return nil }
        if p.hasPrefix("/") { return exact[p] ?? bare[Self.base(p)] }
        return named[Self.base(p)]
    }

    // MARK: Words

    private static func base(_ path: String) -> String { (path as NSString).lastPathComponent }
    /// /private/tmp and /tmp are one folder.
    private static func plain(_ path: String) -> String {
        for root in ["/private/tmp/", "/private/var/"] where path.hasPrefix(root) { return String(path.dropFirst("/private".count)) }
        return path
    }

    private static let downloaders: Set<String> = ["curl", "wget", "aria2c", "http", "https", "xh"]
    private static let unpackers: Set<String> = ["tar", "bsdtar", "unzip", "ditto", "gunzip", "gzip", "xz", "7z", "7zz"]
    private static let builders: Set<String> = ["clang", "clang++", "gcc", "g++", "cc", "c++", "ld", "ld64", "ld.lld", "swiftc", "swift-frontend",
                                                "rustc", "go", "link", "lipo", "libtool", "cargo"]
}

extension AgentChain {
    /// Recorded events with their marks, for Time Travel: what the live ones got as they came.
    static func marked(_ events: [ActivityEvent], agents: Set<Int>) -> [ActivityEvent] {
        var chain = AgentChain(agents: agents), marks: [Int: Mark] = [:]
        for i in events.indices.sorted(by: { events[$0].ts < events[$1].ts }) { if let m = chain.learn(events[i]) { marks[i] = m } }
        guard !marks.isEmpty else { return events }
        var out = events
        for (i, m) in marks { out[i].chain = m }
        return out
    }
}
