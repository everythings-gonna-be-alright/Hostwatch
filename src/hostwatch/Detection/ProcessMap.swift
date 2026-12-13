import Foundation

/// What one process does on this Mac, as a map: what started it, what it started, the files, hosts and other programs
/// it touched, and why it uses CPU and memory, in plain words. Built from Hostwatch's records only (a trace or a Watch
/// Closely recording), never from a model's words, so the drawing shows what happened.
struct ProcessMap: Equatable, Sendable {
    enum Kind: String, Sendable { case started, files, network, programs, system }

    struct Item: Equatable, Identifiable, Sendable {
        var name: String
        var count: Int
        var id: String { name }
    }

    /// One arm of the map: a kind of thing it did, the biggest few, and how many in all.
    struct Branch: Equatable, Identifiable, Sendable {
        var kind: Kind
        var title: String
        var items: [Item]
        var total: Int
        /// Something worth a second look (changed how the Mac starts, its permissions, another program).
        var attention = false
        var id: Kind { kind }
    }

    struct Sample: Equatable, Sendable {
        var date: Date
        var cpu: Double              // % of one core
        var memory: Double           // bytes
    }

    var name: String
    var path: String
    var pid: Int
    /// What the program is for, when Hostwatch knows it.
    var purpose: String?
    /// Who started it, nearest first: "zsh", "Terminal", "launchd".
    var ancestors: [String]
    var branches: [Branch]
    var usage: [Sample]
    var cpuSeconds: Double?
    var peakMemory: Double?
    var seconds: Double
    var running: Bool
    /// What its CPU and memory went to, when the collector could look inside it (Watch Closely only).
    var cost: ProcessCost? = nil

    var averageCPU: Double? {
        usage.isEmpty ? (cpuSeconds.map { seconds > 0 ? $0 / seconds * 100 : 0 }) : usage.map(\.cpu).reduce(0, +) / Double(usage.count)
    }
    var peakCPU: Double? { usage.map(\.cpu).max() }
    var memory: Double? { peakMemory ?? usage.map(\.memory).max() }

    func branch(_ kind: Kind) -> Branch? { branches.first { $0.kind == kind } }
    var isEmpty: Bool { branches.isEmpty && usage.isEmpty && cost == nil }
}

// MARK: - From Hostwatch's records

extension ProcessMap {
    static let shown = 4

    /// From `trace_process`'s data.
    init?(trace o: [String: Any]) {
        guard let p = o["process"] as? [String: Any], let pid = (p["pid"] as? NSNumber)?.intValue else { return nil }
        func int(_ d: [String: Any], _ k: String) -> Int { (d[k] as? NSNumber)?.intValue ?? 0 }
        func counted(_ k: String) -> [Item] {
            (o[k] as? [[String: Any]] ?? []).map { Item(name: $0["name"] as? String ?? "", count: int($0, "count")) }.filter { !$0.name.isEmpty }
        }
        let name = p["name"] as? String ?? "?", path = p["path"] as? String ?? ""
        let date = { (s: Any?) in (s as? String).flatMap { try? Date($0, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true)) } }
        let started = date(p["started"]), ended = date(p["ended"]) ?? Date()
        let children = (o["children"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        var branches: [Branch] = []
        if int(o, "child_count") > 0 {
            branches.append(Branch(kind: .started, title: "Started", items: Self.tally(children), total: int(o, "child_count")))
        }
        let folders = counted("folders")
        if int(o, "file_opens") > 0 {
            branches.append(Branch(kind: .files, title: "Files", items: Self.areas(folders.map { ($0.name, $0.count) }), total: int(o, "file_opens")))
        }
        if int(o, "connections") > 0 {
            branches.append(Branch(kind: .network, title: "Network", items: Array(counted("hosts").prefix(Self.shown)), total: int(o, "connections")))
        }
        let usage = (o["usage"] as? [[String: Any]] ?? []).compactMap { u -> Sample? in
            date(u["time"]).map { Sample(date: $0, cpu: (u["cpu_percent"] as? NSNumber)?.doubleValue ?? 0, memory: (u["memory_bytes"] as? NSNumber)?.doubleValue ?? 0) }
        }
        self.init(name: name, path: path, pid: pid, purpose: ProcessPurpose.of(name: name, path: path)?.does,
                  ancestors: (o["ancestors"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String },
                  branches: branches, usage: usage, cpuSeconds: (p["cpu_seconds"] as? NSNumber)?.doubleValue,
                  peakMemory: (p["peak_memory_bytes"] as? NSNumber)?.doubleValue,
                  seconds: started.map { max(1, ended.timeIntervalSince($0)) } ?? 0, running: p["running"] as? Bool ?? false)
    }

    /// From a Watch Closely recording, with the CPU and memory sampled while it ran.
    init(profile p: BehaviorProfile, usage: [Sample], ancestors: [String]) {
        var branches: [Branch] = []
        let started = p.processes.filter { $0.pid != p.pid }.map { ($0.path as NSString).lastPathComponent }
        if !started.isEmpty { branches.append(Branch(kind: .started, title: "Started", items: Self.tally(started), total: started.count)) }
        if !p.files.isEmpty {
            let folders = Dictionary(grouping: p.files, by: { (Self.tilde($0.key, home: p.home) as NSString).deletingLastPathComponent })
                .map { ($0.key, $0.value.reduce(0) { $0 + $1.value.count }) }
            branches.append(Branch(kind: .files, title: "Files", items: Self.areas(folders), total: p.files.count + p.filesDropped))
        }
        if !p.network.isEmpty {
            let hosts = p.network.map { Item(name: Self.host($0.key), count: $0.value) }
            branches.append(Branch(kind: .network, title: "Network", items: Self.merged(hosts), total: p.network.values.reduce(0, +)))
        }
        let others = p.targets.map { Item(name: "\($0.action) \(($0.path as NSString).lastPathComponent)", count: $0.count) }
            + p.ipc.map { Item(name: $0.key, count: $0.value) }
        if !others.isEmpty {
            branches.append(Branch(kind: .programs, title: "Other programs", items: Self.merged(others), total: others.reduce(0) { $0 + $1.count },
                                   attention: !p.targets.isEmpty))
        }
        let system = [p.persistence, p.privileges, p.system].flatMap { $0.map { Item(name: $0.key, count: $0.value) } }
            + (p.execMemory > 0 ? [Item(name: "made memory executable", count: p.execMemory)] : [])
        if !system.isEmpty {
            branches.append(Branch(kind: .system, title: "Changed the Mac", items: Self.merged(system), total: system.reduce(0) { $0 + $1.count }, attention: true))
        }
        self.init(name: p.name, path: p.path, pid: p.pid, purpose: ProcessPurpose.of(name: p.name, path: p.path)?.does, ancestors: ancestors,
                  branches: branches, usage: usage, cpuSeconds: nil, peakMemory: nil, seconds: max(1, p.seconds), running: !p.finished,
                  cost: p.cost)
    }

    /// Names counted, most first: "swift-frontend ×120".
    static func tally(_ names: [String]) -> [Item] {
        merged(names.map { Item(name: $0, count: 1) })
    }

    static func merged(_ items: [Item]) -> [Item] {
        var counts: [String: Int] = [:]
        for i in items { counts[i.name, default: 0] += i.count }
        return counts.map { Item(name: $0.key, count: $0.value) }.sorted { ($0.count, $1.name) > ($1.count, $0.name) }.prefix(shown).map { $0 }
    }

    /// Folders as the places you know: your documents, app data, caches, temporary files, the system.
    static func areas(_ folders: [(String, Int)]) -> [Item] {
        merged(folders.map { Item(name: area($0.0), count: $0.1) })
    }

    static func area(_ folder: String) -> String {
        let f = folder.hasPrefix(AppPaths.userHome) ? "~" + folder.dropFirst(AppPaths.userHome.count) : folder
        let rules: [(String, String)] = [
            ("~/Library/Caches", "Caches"), ("~/Library/Developer", "Developer data"), ("~/Library/Containers", "App data"),
            ("~/Library/Application Support", "App data"), ("~/Library/Preferences", "Settings"), ("~/Library/Mail", "Mail"),
            ("~/Library", "Your Library"), ("~/Documents", "Documents"), ("~/Desktop", "Desktop"), ("~/Downloads", "Downloads"),
            ("/private/var/folders", "Temporary files"), ("/var/folders", "Temporary files"), ("/tmp", "Temporary files"),
            ("/private/tmp", "Temporary files"), ("/Applications", "Apps"), ("/System", "macOS"), ("/usr", "macOS"),
            ("/Library", "Shared Library"), ("/opt/homebrew", "Homebrew"), ("/dev", "Devices"),
        ]
        for (prefix, name) in rules where f == prefix || f.hasPrefix(prefix + "/") { return name }
        if f.hasPrefix("~/.") { return "~/" + (f.dropFirst(2).split(separator: "/").first.map(String.init) ?? "") }
        if f.hasPrefix("~/") { return "~/" + (f.dropFirst(2).split(separator: "/").first.map(String.init) ?? "") }
        return f.isEmpty ? "/" : f
    }

    static func tilde(_ path: String, home: String) -> String { path.hasPrefix(home) ? AppPaths.userHome + path.dropFirst(home.count) : path }

    /// "TCP api.example.com:443" → "api.example.com".
    static func host(_ s: String) -> String {
        let last = s.split(separator: " ").last.map(String.init) ?? s
        guard let colon = last.lastIndex(of: ":"), !last.hasSuffix("]") || last.contains("]:") else { return last }
        return String(last[..<colon]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    }
}

// MARK: - In plain words

extension ProcessMap {
    /// The first line: what it is.
    var summary: String {
        if let purpose { return "\(name) \(purpose)." }
        let folder = (path as NSString).deletingLastPathComponent
        return folder.isEmpty ? "\(name) is a program Hostwatch has no notes about." : "\(name) is a program in \(Self.area(folder))."
    }

    /// Why it uses the CPU, in one or two sentences, from what it was seen doing.
    var cpuWhy: String? {
        guard let avg = averageCPU else { return nil }
        let peak = peakCPU.map { max($0, avg) }
        let level = avg < 3 && (peak ?? 0) < 20 ? "It barely uses the CPU: about \(Self.percent(avg)) of one core."
            : "It used about \(Self.percent(avg)) of one core" + (peak.map { $0 > avg * 1.5 ? ", up to \(Self.percent($0))." : "." } ?? ".")
        guard avg >= 3 || (peak ?? 0) >= 20 else { return level }
        var why: String?
        if let measured = cost?.cpuSentence {
            why = measured                      // measured beats inferred
        } else if let started = branch(.started), started.total >= 5, let top = started.items.first {
            let what = ProcessPurpose.of(name: top.name, path: "")?.does.map { ", which \($0)" } ?? ""
            why = "Much of the work is done by the \(started.total) programs it started, mostly \(top.name)\(what)."
        } else if let files = branch(.files), Double(files.total) / max(seconds / 60, 1) > 100, let top = files.items.first {
            why = "It opened \(files.total) files, mostly in \(top.name). Going through that many takes CPU."
        } else if let net = branch(.network), Double(net.total) / max(seconds / 60, 1) > 20, let top = net.items.first {
            why = "It made \(net.total) connections, mostly to \(top.name). Sending and receiving data takes CPU."
        } else if let known = ProcessPurpose.of(name: name, path: path)?.cpu {
            why = known
        }
        return [level, why].compactMap { $0 }.joined(separator: " ")
    }

    /// How much memory it holds and whether that is a lot for what it is.
    var memoryWhy: String? {
        guard let m = memory, m > 0 else { return nil }
        let size = m < 100e6 ? "little" : m < 1e9 ? "a moderate amount of" : m < 4e9 ? "a lot of" : "a very large amount of"
        let line = "It holds \(size) memory: \(Self.bytes(m)) at most."
        return [line, cost?.memorySentence ?? ProcessPurpose.of(name: name, path: path)?.memory].compactMap { $0 }.joined(separator: " ")
    }

    /// Things worth a second look, in words.
    var notes: [String] {
        branches.filter(\.attention).map { b in
            b.kind == .system ? "It changed how the Mac works: \(b.items.map(\.name).prefix(2).joined(separator: ", "))."
                : "It reached into other programs: \(b.items.map(\.name).prefix(2).joined(separator: ", "))."
        }
    }

    static func percent(_ v: Double) -> String { v < 10 ? String(format: "%.1f%%", v) : "\(Int(v.rounded()))%" }
    static func bytes(_ v: Double) -> String { ByteCountFormatter.string(fromByteCount: Int64(v), countStyle: .memory) }
}

/// What well-known programs are for, and why they use what they use. Matched by name, never trusted for a verdict:
/// a program can take any name, so this only explains, it never makes anything look safe.
struct ProcessPurpose: Sendable {
    var does: String?
    var cpu: String? = nil
    var memory: String? = nil

    static func of(name: String, path: String) -> ProcessPurpose? {
        let n = name.lowercased()
        if let exact = table[n] { return exact }
        for (prefix, p) in prefixes where n.hasPrefix(prefix) { return p }
        if path.contains(".app/Contents/MacOS/") {
            let app = path.components(separatedBy: ".app/").first.map { ($0 as NSString).lastPathComponent } ?? ""
            if !app.isEmpty, app.lowercased() != n { return ProcessPurpose(does: "is part of \(app)") }
        }
        return nil
    }

    private static let browserMemory = "A browser keeps every open page in memory, so many tabs mean many gigabytes."
    private static let table: [String: ProcessPurpose] = [
        "kernel_task": .init(does: "is macOS's core", cpu: "High CPU here often means macOS is slowing the Mac down to keep it cool."),
        "windowserver": .init(does: "draws everything on your screens", cpu: "Animations, many windows and external displays make it work harder."),
        "mds_stores": .init(does: "indexes your files for Spotlight search", cpu: "It works hard after many files change, then settles."),
        "mds": .init(does: "runs Spotlight search indexing"),
        "mdworker_shared": .init(does: "reads files for Spotlight's index", cpu: "Many new or changed files keep it busy for a while."),
        "photoanalysisd": .init(does: "finds faces and scenes in your Photos library", cpu: "It runs mostly when the Mac is idle and on power."),
        "cloudd": .init(does: "syncs your iCloud data"), "bird": .init(does: "syncs iCloud Drive files", cpu: "Big uploads or downloads keep it busy."),
        "backupd": .init(does: "makes Time Machine backups", cpu: "It reads every changed file to back it up."),
        "softwareupdated": .init(does: "checks for and installs macOS updates"),
        "nsurlsessiond": .init(does: "downloads and uploads in the background for apps"),
        "trustd": .init(does: "checks certificates for secure connections"),
        "syspolicyd": .init(does: "checks that apps are safe to open (Gatekeeper)"),
        "xprotectservice": .init(does: "scans for known malware (XProtect)"),
        "logd": .init(does: "keeps macOS's logs"), "coreaudiod": .init(does: "plays and records sound"),
        "launchd": .init(does: "starts and supervises every other process"),
        "spotlight": .init(does: "shows Spotlight search"), "finder": .init(does: "shows your files and the desktop"),
        "node": .init(does: "runs JavaScript programs", cpu: "Build tools, servers and dev tools written in JavaScript run inside it.",
                      memory: "JavaScript programs keep their data in memory, and big projects need a lot of it."),
        "bun": .init(does: "runs JavaScript programs"), "deno": .init(does: "runs JavaScript programs"),
        "python": .init(does: "runs Python programs"), "python3": .init(does: "runs Python programs"),
        "ruby": .init(does: "runs Ruby programs"), "java": .init(does: "runs Java programs", memory: "Java reserves memory up front for its programs."),
        "swift-frontend": .init(does: "compiles Swift code", cpu: "Compiling is pure CPU work, one copy per file at once."),
        "swift-build": .init(does: "builds Swift packages"), "clang": .init(does: "compiles C, C++ and Objective-C code", cpu: "Compiling is pure CPU work."),
        "rustc": .init(does: "compiles Rust code", cpu: "Compiling is pure CPU work."), "cargo": .init(does: "builds Rust projects"),
        "go": .init(does: "builds and runs Go programs"), "xcodebuild": .init(does: "builds Xcode projects"),
        "git": .init(does: "manages versions of code"), "ssh": .init(does: "connects to another computer securely"),
        "zsh": .init(does: "runs commands you or a program type"), "bash": .init(does: "runs commands you or a program type"),
        "sh": .init(does: "runs commands you or a program type"),
        "claude": .init(does: "is Claude Code, an AI coding agent", cpu: "Its own work is light. The programs it starts do the heavy lifting."),
        "codex": .init(does: "is Codex, an AI coding agent"), "gemini": .init(does: "is Gemini CLI, an AI coding agent"),
        "docker": .init(does: "manages containers"),
        "com.docker.backend": .init(does: "runs Docker's Linux machine", memory: "The Linux machine keeps the memory it was given."),
        "qemu-system-aarch64": .init(does: "runs a virtual machine", cpu: "Everything inside the virtual machine shows up here.",
                                     memory: "A virtual machine holds all the memory it was given."),
        "hostwatch": .init(does: "is Hostwatch, watching this Mac"),
    ]
    private static let prefixes: [(String, ProcessPurpose)] = [
        ("google chrome helper (renderer)", .init(does: "draws a web page in Chrome", cpu: "Busy pages, video and ads keep it working.", memory: browserMemory)),
        ("google chrome helper", .init(does: "does work for Chrome (network, graphics, extensions)", memory: browserMemory)),
        ("google chrome", .init(does: "is the Chrome browser", memory: browserMemory)),
        ("com.apple.webkit.webcontent", .init(does: "draws a web page in Safari or an app", memory: browserMemory)),
        ("safari", .init(does: "is the Safari browser", memory: browserMemory)),
        ("firefox", .init(does: "is the Firefox browser", memory: browserMemory)),
        ("mdworker", .init(does: "reads files for Spotlight's index")),
        ("python3.", .init(does: "runs Python programs")),
        ("electron", .init(does: "runs an app built on a browser engine", memory: "Each window is a small browser with its own memory.")),
    ]
}
