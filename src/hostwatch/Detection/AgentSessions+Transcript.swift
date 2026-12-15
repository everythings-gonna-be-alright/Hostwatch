import Darwin
import Foundation

// What a session's files say about it: Claude Code's transcript (title, first and last prompt, branch), the git
// checkout it works in, and a live process's working directory.

extension AgentSessions {
    // MARK: What Claude Code knows about a session (its transcript)

    struct TranscriptFacts: Equatable {
        var title: String?
        var firstPrompt: String?
        var branch: String?
        /// What you asked last (Claude Code's "last-prompt" line): what the session is about now.
        var lastPrompt: String?
        /// The latest turn: when you asked, and when the agent was done.
        var turn: AgentBrief.Turn?
    }

    /// How much of a transcript's end is read for its latest title and prompt. A long session's file runs to megabytes
    /// and Claude Code appends both as it goes.
    nonisolated static let tailBytes = 262_144

    /// The title you gave it ("custom-title", the latest) or else the one Claude Code made ("ai-title", the latest),
    /// the first prompt, the git branch and the last prompt: from the file's first lines and its end. A title set
    /// later (`/rename`, a fork) is deep in the file: the first lines alone named a long session after its first task.
    nonisolated static func facts(inTranscript path: String) -> TranscriptFacts? {
        // Its own autorelease pool: JSONSerialization's strings live until a pool drains, and the scan of every
        // transcript at launch kept all of them, about a gigabyte for 558 sessions.
        autoreleasepool { factsUnpooled(inTranscript: path) }
    }

    private nonisolated static func factsUnpooled(inTranscript path: String) -> TranscriptFacts? {
        guard let handle = FileHandle(forReadingAtPath: path), let head = try? handle.read(upToCount: 65_536) else { return nil }
        defer { try? handle.close() }
        var scan = Scan()
        scan.read(head, from: .head)
        scan.turn = turn(in: head)
        if let size = try? handle.seekToEnd(), size > UInt64(head.count) {
            let from = max(UInt64(head.count), size > UInt64(tailBytes) ? size - UInt64(tailBytes) : 0)
            try? handle.seek(toOffset: from)
            if let tail = try? handle.readToEnd() {
                scan.read(tail, from: .tail)
                if var late = turn(in: tail) {
                    // Asked before the end that is read, in a short file: the start of the file has it.
                    if late.start == nil, from == UInt64(head.count) { late.start = scan.turn?.start }
                    scan.turn = late
                }
            }
        }
        return scan.facts
    }

    nonisolated static func facts(inTranscriptHead head: Data) -> TranscriptFacts? {
        autoreleasepool {
            var scan = Scan()
            scan.read(head, from: .head)
            return scan.facts
        }
    }

    /// One pass over transcript lines. Only the lines that can name the session are parsed: the rest (tool results,
    /// file snapshots) are skipped by a byte search, as a transcript's end is mostly those.
    private struct Scan {
        enum Part { case head, tail }
        var custom: String?
        var ai: String?
        var first: String?
        var branch: String?
        var last: String?
        var turn: AgentBrief.Turn?

        private static let names = ["\"custom-title\"", "\"ai-title\"", "\"last-prompt\""].map { Data($0.utf8) }
        private static let user = Data("\"type\":\"user\"".utf8)

        mutating func read(_ data: Data, from part: Part) {
            // The first prompt is in the head: at the end, a user line is a tool result, often large, not worth parsing.
            let marks = part == .head && first == nil ? Self.names + [Self.user] : Self.names
            for line in data.split(separator: 0x0A) {
                guard marks.contains(where: { line.range(of: $0) != nil }),
                      let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let type = obj["type"] as? String
                else { continue }
                switch type {
                case "custom-title": if let t = obj["customTitle"] as? String, !t.isEmpty { custom = t }
                case "ai-title": if let t = obj["aiTitle"] as? String, !t.isEmpty { ai = t }
                case "last-prompt": if let t = AgentSessions.oneLine(obj["lastPrompt"] as? String) { last = t }
                case "user" where part == .head && first == nil:
                    guard obj["isMeta"] as? Bool != true, obj["isCompactSummary"] as? Bool != true,
                          let message = obj["message"] as? [String: Any] else { continue }
                    var text = message["content"] as? String
                    if text == nil, let parts = message["content"] as? [[String: Any]] {
                        text = parts.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.first
                    }
                    if let t = AgentSessions.oneLine(text) {
                        first = t
                        if let b = obj["gitBranch"] as? String, !b.isEmpty { branch = b }
                    }
                default: continue
                }
            }
        }

        var facts: TranscriptFacts? {
            let out = TranscriptFacts(title: custom ?? ai, firstPrompt: first, branch: branch, lastPrompt: last, turn: turn)
            return out == TranscriptFacts() ? nil : out
        }
    }

    /// A prompt as one short line: its first line, secrets masked, none for markup Claude Code adds ("<command-name>").
    nonisolated static func oneLine(_ text: String?) -> String? {
        guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, !t.hasPrefix("<") else { return nil }
        let line = String(t.split(separator: "\n").first ?? "").trimmingCharacters(in: .whitespaces)
        return line.isEmpty ? nil : String(Secrets.mask(String(line.prefix(120)), marker: "[secret]").prefix(120))
    }

    // MARK: What the command line says

    /// Claude Code's session id when the command line names it: `--resume <id>`, `-r <id>`, `--session-id <id>`.
    /// Orca and other front ends start a new `claude` with `--resume` for the same conversation: the id is what makes
    /// it the same session. Not with `--fork-session`: that one gets a new id.
    nonisolated static func sessionID(inArgs args: String) -> String? {
        let words = args.split(separator: " ").map(String.init)
        guard !words.contains("--fork-session") else { return nil }
        for (i, w) in words.enumerated() {
            for flag in ["--resume", "-r", "--session-id"] {
                let value: String? = w == flag ? (i + 1 < words.count ? words[i + 1] : nil)
                    : w.hasPrefix(flag + "=") ? String(w.dropFirst(flag.count + 1)) : nil
                if let value, UUID(uuidString: value) != nil { return value.lowercased() }
            }
        }
        return nil
    }

    /// A one-off run (`claude -p "…"`): a front end naming a chat or writing a commit message. It is a session only
    /// once it runs something.
    nonisolated static func isOneShot(args: String) -> Bool {
        let words = args.split(separator: " ")
        return words.contains("-p") || words.contains("--print")
    }

    // MARK: The git checkout

    struct Checkout: Equatable { var repo: String?; var branch: String?; var root: String? }

    /// The repository a folder is in and its branch, from `.git` (a folder, or a file pointing into the main
    /// repository for a worktree). A worktree named "brant" of ProcessHUD reads as ProcessHUD.
    nonisolated static func checkout(of cwd: String) -> Checkout? {
        guard !cwd.isEmpty, cwd != AppPaths.userHome else { return nil }
        var dir = cwd
        for _ in 0..<12 {
            let dotGit = (dir as NSString).appendingPathComponent(".git")
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: dotGit, isDirectory: &isDir) {
                var gitDir = dotGit, root = dir
                if !isDir.boolValue {
                    guard let text = try? String(contentsOfFile: dotGit, encoding: .utf8),
                          let line = text.split(separator: "\n").first(where: { $0.hasPrefix("gitdir:") }) else { return nil }
                    let path = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
                    gitDir = path.hasPrefix("/") ? path : (dir as NSString).appendingPathComponent(path)
                    if let r = gitDir.range(of: "/.git/worktrees/") { root = String(gitDir[..<r.lowerBound]) }
                }
                let head = (try? String(contentsOfFile: (gitDir as NSString).appendingPathComponent("HEAD"), encoding: .utf8)) ?? ""
                let ref = head.trimmingCharacters(in: .whitespacesAndNewlines)
                let branch = ref.hasPrefix("ref: refs/heads/") ? String(ref.dropFirst("ref: refs/heads/".count)) : nil
                return Checkout(repo: (root as NSString).lastPathComponent, branch: branch, root: root)
            }
            let up = (dir as NSString).deletingLastPathComponent
            if up == dir || up == AppPaths.userHome || up.isEmpty { return nil }
            dir = up
        }
        return nil
    }

    /// Claude Code keeps a session's transcript under `~/.claude/projects/<working directory, "/" and "." as "-">/`,
    /// named after its session id. With the id known (the guard hook) that file is the answer. Without it, the file
    /// created within 3 minutes of the start (the closest), else the newest written since: never one in `taken`,
    /// which other sessions hold. `projectsRoot` is for tests.
    nonisolated(unsafe) static var projectsRoot = URL(fileURLWithPath: AppPaths.userHome).appendingPathComponent(".claude/projects")   // test seam

    nonisolated static func transcriptPath(cwd: String, started: Date, sessionID: String = "", taken: Set<String> = []) -> String? {
        guard !cwd.isEmpty else { return nil }
        let folder = projectsRoot.appendingPathComponent(cwd.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ".", with: "-"))
        if !sessionID.isEmpty {
            let own = folder.appendingPathComponent("\(sessionID).jsonl").path
            if FileManager.default.fileExists(atPath: own) { return own }
        }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
        var closest: (path: String, gap: TimeInterval)?
        var newest: (path: String, modified: Date)?
        for name in names where name.hasSuffix(".jsonl") {
            let path = folder.appendingPathComponent(name).path
            guard !taken.contains(path), let attrs = try? FileManager.default.attributesOfItem(atPath: path),
                  let created = attrs[.creationDate] as? Date, let modified = attrs[.modificationDate] as? Date else { continue }
            let gap = abs(created.timeIntervalSince(started))
            if gap < 180 {
                if closest == nil || gap < closest!.gap { closest = (path, gap) }
            } else if modified >= started, newest == nil || modified > newest!.modified {
                newest = (path, modified)
            }
        }
        return closest?.path ?? newest?.path
    }

    /// Whether `path` is the transcript named after this session id (certain, not a guess).
    nonisolated static func isOwn(_ path: String, sessionID: String) -> Bool {
        !sessionID.isEmpty && (path as NSString).lastPathComponent == "\(sessionID).jsonl"
    }

    nonisolated static func transcriptFacts(cwd: String, started: Date) -> TranscriptFacts? {
        transcriptPath(cwd: cwd, started: started).flatMap(facts(inTranscript:))
    }

    /// The title alone (tests and the chip).
    nonisolated static func title(inTranscriptHead head: Data) -> String? { facts(inTranscriptHead: head)?.title }

    // MARK: The working directory of a live process

    /// The process's current directory, readable for your own processes (libproc).
    nonisolated static func cwd(of pid: Int) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid_t(pid), PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafePointer(to: &info.pvi_cdir.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
    }

    /// The nearest ancestor of `pid` that is a coding agent (the hook runs this in its own process, a shell or two
    /// below the agent), or 0.
    nonisolated static func agentAncestor(of pid: Int) -> Int {
        var p = pid
        for _ in 0..<16 {
            var info = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.size
            var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, Int32(p)]
            guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return 0 }
            let parent = Int(info.kp_eproc.e_ppid)
            guard parent > 1 else { return 0 }
            var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            if proc_pidpath(pid_t(parent), &buffer, UInt32(buffer.count)) > 0, CodingAgent.of(String(cBuffer: buffer)) != nil {
                return parent
            }
            p = parent
        }
        return 0
    }
}
