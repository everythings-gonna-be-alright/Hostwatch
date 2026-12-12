import CryptoKit
import Foundation
import Synchronization

// What a session changed on disk: each file it wrote, how it stands now against how it was when the session started,
// and the difference. The collector sees a file opened for writing, not a deletion, so the disk and git say the rest.
// Git only hands over stored file contents here (GitReader): a repository an agent worked in is not trusted.
// source: docs/adr/0032-agents-look-pause-limits.md

/// A file a session wrote, as its events tell.
struct AgentWrite: Equatable, Sendable {
    var path: String
    var count = 1
    var last: Double
    var program: String

    /// Only the files someone would look for: not temporary files, caches or git's own bookkeeping.
    static func matters(_ e: ActivityEvent) -> Bool {
        e.kind == .file && e.extra.contains("w") && matters(e.target)
    }

    private static func matters(_ path: String) -> Bool {
        guard path.hasPrefix("/"), !AgentActivity.isGitBookkeeping(path) else { return false }
        return !AgentActivity.isOwnPlace(path) || TempWorktrees.holds(path)
    }

    /// One name for a file under /tmp, which is /private/tmp: an editor's write and the collector's event agree.
    static func key(_ path: String) -> String {
        path.hasPrefix("/tmp/") ? "/private" + path : path
    }

    /// The files its transcript says it wrote since the session started: known after Hostwatch was restarted too,
    /// which forgets the events.
    static func said(_ entries: [TranscriptEntry], since: Date) -> [String: AgentWrite] {
        var list: [String: AgentWrite] = [:]
        for e in entries where e.kind == .tool && AgentTranscript.kind(e.tool) == .write && !e.failed && e.end != nil
            && e.ts >= since.timeIntervalSince1970 && matters(e.target) {
            let path = key(e.target)
            list[path, default: AgentWrite(path: path, count: 0, last: e.ts, program: "claude")].count += 1
            list[path]?.last = e.ts
        }
        return list
    }

    static func add(_ e: ActivityEvent, to list: inout [String: AgentWrite]) {
        guard matters(e) else { return }
        let path = key(e.target)
        if var w = list[path] {
            w.count += 1
            if e.ts >= w.last { w.last = e.ts; w.program = e.name }
            list[path] = w
        } else if list.count < limit {
            list[path] = AgentWrite(path: path, last: e.ts, program: e.name)
        }
    }

    static let limit = 3_000
}

struct AgentChange: Identifiable, Equatable, Sendable {
    enum State: String, Sendable {
        case created, edited, deleted
        /// Written, and now as it was before.
        case same
        /// Git leaves it out: build output, dependencies.
        case ignored
    }

    var write: AgentWrite
    var state: State
    var outside: Bool
    /// Its repository and the commit the session started from, nil outside a repository.
    var repo: String?
    var base: String?
    /// Lines added and removed since the session started, nil until counted or for a file that can't be compared.
    var added: Int?
    var removed: Int?

    var id: String { write.path }
    var path: String { write.path }
    /// Created, edited or deleted: what the lists show first and count.
    var changed: Bool { state != .same && state != .ignored }
}

/// A git worktree under /tmp is real work, so what an agent writes there counts. Everything else there is temporary.
/// Asked for every file event, so each folder's answer is kept.
enum TempWorktrees {
    static let places = ["/tmp/", "/private/tmp/"]
    private static let known = Mutex<[String: Bool]>([:])

    static func holds(_ path: String) -> Bool {
        guard places.contains(where: path.hasPrefix) else { return false }
        let dir = (path as NSString).deletingLastPathComponent
        if let k = known.withLock({ $0[dir] }) { return k }
        var up = dir, found = false
        while places.allSatisfy({ up.count > $0.count }) {
            if FileManager.default.fileExists(atPath: up + "/.git") { found = true; break }
            up = (up as NSString).deletingLastPathComponent
        }
        known.withLock { if $0.count > 5_000 { $0.removeAll() }; $0[dir] = found }
        return found
    }
}

enum AgentChanges {
    /// How each file stands now. Reads the disk and runs git: off the main thread only.
    static func resolve(_ writes: [AgentWrite], project: String, since: Date, git: GitReader? = GitReader()) -> [AgentChange] {
        var byRepo: [String: [AgentWrite]] = [:], loose: [AgentWrite] = []
        var known: [String: String?] = [:]
        for w in writes {
            if let repo = repository(of: w.path, known: &known) { byRepo[repo, default: []].append(w) } else { loose.append(w) }
        }
        let outside = { (path: String) in !project.isEmpty && project != AppPaths.userHome && !AccessRules.covers(project, path) }
        var out: [AgentChange] = []
        for (repo, list) in byRepo {
            let base = git?.commit(before: since, in: repo)
            let names = list.map { String($0.path.dropFirst(repo.count + 1)) }
            let ignored = git?.ignored(names, in: repo) ?? []
            let blobs = base.flatMap { git?.blobs(names, at: $0, in: repo) } ?? [:]
            for (w, name) in zip(list, names) {
                var c = AgentChange(write: w, state: .edited, outside: outside(w.path), repo: repo, base: base)
                let exists = FileManager.default.fileExists(atPath: w.path)
                if let blob = blobs[name] {
                    c.state = !exists ? .deleted : blob == blobID(w.path) ? .same : .edited
                } else if ignored.contains(name) {
                    c.state = .ignored
                } else {
                    c.state = !exists ? .same : git == nil ? looseState(w, since: since) : .created   // made and gone again
                }
                out.append(c)
            }
        }
        for w in loose {
            out.append(AgentChange(write: w, state: looseState(w, since: since), outside: outside(w.path)))
        }
        return ordered(out)
    }

    /// Every counted file's lines added and removed, together.
    static func total(_ list: [AgentChange]) -> (added: Int, removed: Int) {
        list.reduce((0, 0)) { ($0.0 + ($1.added ?? 0), $0.1 + ($1.removed ?? 0)) }
    }

    /// Outside the project first, then the latest.
    static func ordered(_ list: [AgentChange]) -> [AgentChange] {
        list.sorted { a, b in
            a.outside != b.outside ? a.outside : a.write.last != b.write.last ? a.write.last > b.write.last : a.path < b.path
        }
    }

    /// Without git, only whether it is new or gone can be told.
    private static func looseState(_ w: AgentWrite, since: Date) -> AgentChange.State {
        guard let a = try? FileManager.default.attributesOfItem(atPath: w.path) else { return .deleted }
        return (a[.creationDate] as? Date).map { $0 >= since } == true ? .created : .edited
    }

    /// The folder with `.git` above a file.
    private static func repository(of path: String, known: inout [String: String?]) -> String? {
        var dir = (path as NSString).deletingLastPathComponent, walked: [String] = []
        var found: String?
        while dir.count > 1 {
            if let k = known[dir] { found = k; break }
            walked.append(dir)
            if FileManager.default.fileExists(atPath: dir + "/.git") { found = dir; break }
            dir = (dir as NSString).deletingLastPathComponent
        }
        for d in walked { known[d] = .some(found) }
        return found
    }

    /// Git's name for the file's contents as they are now, to compare without a difference.
    static func blobID(_ path: String) -> String? {
        guard let data = contents(path) else { return nil }
        var sha = Insecure.SHA1()                          // what git calls a file's contents, not a security check
        sha.update(data: Data("blob \(data.count)\0".utf8))
        sha.update(data: data)
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static let sizeLimit = 2_000_000

    /// A plain file's bytes: never a pipe or a device (opening one could wait for ever), nothing huge.
    static func contents(_ path: String) -> Data? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: path), a[.type] as? FileAttributeType == .typeRegular,
              (a[.size] as? NSNumber)?.intValue ?? 0 <= sizeLimit else { return nil }
        return try? Data(contentsOf: URL(fileURLWithPath: path))
    }
}

// MARK: - The difference

struct LineDiff: Equatable, Sendable {
    struct Line: Equatable, Sendable, Identifiable {
        enum Kind: Sendable { case same, added, removed, gap }
        var id: Int
        var kind: Kind
        var text: String
        /// Its number in the new file (in the old one for a removed line).
        var number: Int
        /// The words that changed in it, and its code's colours: ranges in its UTF-8.
        var marks: [Range<Int>] = []
        var ink: [CodeInk.Span] = []
    }

    var lines: [Line] = []
    var added = 0
    var removed = 0

    /// Lines around a change that are shown with it.
    static let context = 3
    static let lineLimit = 12_000

    /// Nil for a file that isn't text or is too long to compare. `name` picks the colours.
    static func make(old: Data, new: Data, name: String = "") -> LineDiff? {
        guard let a = lines(old), let b = lines(new), a.count <= lineLimit, b.count <= lineLimit else { return nil }
        let (gone, fresh) = changed(a, b)
        var all: [Line] = []
        var i = 0, j = 0
        while i < a.count || j < b.count {
            if i < a.count, gone.contains(i) { all.append(Line(id: all.count, kind: .removed, text: a[i], number: i + 1)); i += 1 }
            else if j < b.count, fresh.contains(j) { all.append(Line(id: all.count, kind: .added, text: b[j], number: j + 1)); j += 1 }
            else { all.append(Line(id: all.count, kind: .same, text: j < b.count ? b[j] : "", number: j + 1)); i += 1; j += 1 }
        }
        WordDiff.mark(&all)
        ink(&all, CodeInk.language(of: name))
        var out = LineDiff(added: fresh.count, removed: gone.count)
        // Only what changed, with a few lines around it.
        var near = [Bool](repeating: false, count: all.count)
        for (n, l) in all.enumerated() where l.kind != .same {
            for k in max(0, n - context)...min(all.count - 1, n + context) { near[k] = true }
        }
        var skipped = 0
        for (n, l) in all.enumerated() {
            if near[n] {
                if skipped > 0 { out.lines.append(Line(id: -n - 1, kind: .gap, text: "\(skipped) unchanged line\(skipped == 1 ? "" : "s")", number: 0)); skipped = 0 }
                out.lines.append(l)
            } else { skipped += 1 }
        }
        if skipped > 0, !out.lines.isEmpty {
            out.lines.append(Line(id: -all.count - 1, kind: .gap, text: "\(skipped) unchanged line\(skipped == 1 ? "" : "s")", number: 0))
        }
        return out
    }

    /// Lines added and removed, and nothing else: what the files list shows for every file, counted again as it
    /// changes. Nil as for `make`.
    static func count(old: Data, new: Data) -> (added: Int, removed: Int)? {
        guard let a = lines(old), let b = lines(new), a.count <= lineLimit, b.count <= lineLimit else { return nil }
        let (gone, fresh) = changed(a, b)
        return (fresh.count, gone.count)
    }

    /// The old file's lines that went and the new file's that came.
    private static func changed(_ a: [String], _ b: [String]) -> (gone: Set<Int>, fresh: Set<Int>) {
        // What is the same at both ends needs no comparing: most changes are small.
        var head = 0
        while head < min(a.count, b.count), a[head] == b[head] { head += 1 }
        var tail = 0
        while tail < min(a.count, b.count) - head, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }
        let change = Array(b[head..<(b.count - tail)]).difference(from: Array(a[head..<(a.count - tail)]))
        var gone: Set<Int> = [], fresh: Set<Int> = []
        for c in change {
            switch c {
            case .remove(let offset, _, _): gone.insert(offset + head)
            case .insert(let offset, _, _): fresh.insert(offset + head)
            }
        }
        return (gone, fresh)
    }

    /// Colours every line, shown or not: a comment may open far above. The old file and the new one each keep their own
    /// place, as a line in both is in either.
    private static func ink(_ all: inout [Line], _ lang: CodeInk.Language?) {
        guard let lang else { return }
        var old = CodeInk.State(), new = CodeInk.State()
        for i in all.indices {
            switch all[i].kind {
            case .removed: all[i].ink = CodeInk.spans(all[i].text, lang, state: &old)
            case .added: all[i].ink = CodeInk.spans(all[i].text, lang, state: &new)
            case .same:
                let same = old == new
                all[i].ink = CodeInk.spans(all[i].text, lang, state: &new)
                if same { old = new } else { _ = CodeInk.spans(all[i].text, lang, state: &old) }
            case .gap: break
            }
        }
    }

    private static func lines(_ data: Data) -> [String]? {
        guard !data.prefix(8_000).contains(0), let text = String(data: data, encoding: .utf8) else { return nil }
        if text.isEmpty { return [] }
        // Secrets stay masked on screen, as in every other view.
        var list = Secrets.mask(text, marker: AgentTranscript.masked).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if list.last == "" { list.removeLast() }
        return list
    }
}

// MARK: - Git, reading only

/// Asks git for stored contents, and for nothing that runs a program the repository names: an agent can write a
/// repository's settings, and git's own diff starts the filters, the pager and the monitor they name.
struct GitReader: Sendable {
    let path: String

    /// Apple's git by its own path: root owns it, and unlike /usr/bin/git it never asks to install the tools.
    static let places = ["/Library/Developer/CommandLineTools/usr/bin/git", "/Applications/Xcode.app/Contents/Developer/usr/bin/git"]

    init?(path: String? = GitReader.places.first { FileManager.default.isExecutableFile(atPath: $0) }) {
        guard let path else { return nil }
        self.path = path
    }

    static let environment = [
        "PATH": "/usr/bin:/bin", "HOME": AppPaths.userHome, "LC_ALL": "C",
        "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0",
        // A repository can say that missing contents are fetched, with a command it names: never.
        "GIT_NO_LAZY_FETCH": "1", "GIT_ALLOW_PROTOCOL": "none", "GIT_PAGER": "cat",
    ]
    static let settings = ["--no-pager", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-c", "core.sshCommand=false"]

    /// The last commit before the session started.
    func commit(before: Date, in repo: String) -> String? {
        let out = run(["rev-list", "-1", "--before=\(Int(before.timeIntervalSince1970))", "HEAD", "--"], in: repo)
        let id = out.map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        return id.isEmpty ? nil : id
    }

    /// The files git leaves out, of these.
    func ignored(_ names: [String], in repo: String) -> Set<String> {
        let out = run(["check-ignore", "-z", "--stdin"], in: repo, input: Data(names.map { $0 + "\0" }.joined().utf8), okay: [0, 1])
        return Set((out ?? Data()).split(separator: 0).map { String(decoding: $0, as: UTF8.self) })
    }

    /// The name of each file's contents in a commit. A file that wasn't there is left out.
    func blobs(_ names: [String], at commit: String, in repo: String) -> [String: String] {
        let asked = names.filter { !$0.contains("\n") }
        guard let out = run(["cat-file", "--batch-check=%(objecttype) %(objectname)"], in: repo,
                            input: Data(asked.map { "\(commit):\($0)\n" }.joined().utf8)) else { return [:] }
        var found: [String: String] = [:]
        for (name, line) in zip(asked, String(decoding: out, as: UTF8.self).split(separator: "\n")) where line.hasPrefix("blob ") {
            found[name] = String(line.dropFirst(5))
        }
        return found
    }

    func contents(_ name: String, at commit: String, in repo: String) -> Data? { run(["cat-file", "blob", "\(commit):\(name)"], in: repo) }

    private func run(_ args: [String], in repo: String, input: Data = Data(), okay: Set<Int32> = [0]) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["-C", repo] + Self.settings + args
        p.environment = Self.environment
        let into = Pipe(), from = Pipe()
        p.standardInput = into
        p.standardOutput = from
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let stop = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 15, execute: stop)
        // Written aside: a long list fills the pipe while git's answer fills the other.
        let writer = into.fileHandleForWriting
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        DispatchQueue.global(qos: .utility).async { try? writer.write(contentsOf: input); try? writer.close() }
        let out = (try? from.fileHandleForReading.readToEnd()) ?? Data()
        p.waitUntilExit()
        stop.cancel()
        return okay.contains(p.terminationStatus) ? out : nil
    }
}
