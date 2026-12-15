import Foundation

// What a Claude Code session said it did, from its transcript (~/.claude/projects/…/<session>.jsonl): your prompts,
// its reasoning, its replies and every tool call with its result. Read on this Mac only, shown in Events ▸ Agents
// beside what the collector saw, secrets masked. Never stored and never sent anywhere by itself.

struct TranscriptEntry: Identifiable, Equatable {
    enum Kind: Equatable { case prompt, thinking, said, tool }

    var id: String
    var kind: Kind
    var ts: Double
    /// The prompt, the reasoning, the reply. For a tool: what it was asked to do (a Bash call's description).
    var text = ""
    // A tool call only.
    var tool = ""
    /// What the call acts on, in one line: the command, the path, the pattern, the address.
    var target = ""
    /// The whole command when it runs over more lines than `target` shows (a script), masked. Empty otherwise.
    var full = ""
    var end: Double?
    var failed = false
    var result = ""
    /// A subagent's call, made inside another tool call (Task).
    var sidechain = false
    /// The model reply it is part of: one reply holds reasoning, text and calls, and is billed once.
    var message = ""
    /// That reply's tokens, the same on each of its parts (count it once per `message`).
    var usage: TokenUsage?
    /// The reply ended the turn (`end_turn`), or you stopped the agent there: it is waiting for you.
    var endsTurn = false
    /// You stopped it (Esc): nothing was finished.
    var interrupted = false
}

/// What one model reply cost: what it read (new, written to the cache, read from it) and what it wrote.
struct TokenUsage: Equatable {
    var input = 0
    var cacheWrite = 0
    var cacheRead = 0
    var output = 0

    /// Everything the model read for it: the conversation so far.
    var context: Int { input + cacheWrite + cacheRead }
    var total: Int { context + output }
    var isEmpty: Bool { total == 0 }

    static func + (a: TokenUsage, b: TokenUsage) -> TokenUsage {
        TokenUsage(input: a.input + b.input, cacheWrite: a.cacheWrite + b.cacheWrite, cacheRead: a.cacheRead + b.cacheRead,
                   output: a.output + b.output)
    }

    init(input: Int = 0, cacheWrite: Int = 0, cacheRead: Int = 0, output: Int = 0) {
        self.input = input; self.cacheWrite = cacheWrite; self.cacheRead = cacheRead; self.output = output
    }

    /// From a reply's `usage` object, nil when it has none.
    init?(_ obj: Any?) {
        guard let u = obj as? [String: Any] else { return nil }
        func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
        self.init(input: n("input_tokens"), cacheWrite: n("cache_creation_input_tokens"),
                  cacheRead: n("cache_read_input_tokens"), output: n("output_tokens"))
        if isEmpty { return nil }
    }

    /// "940", "12.4k", "1.2M".
    static func short(_ n: Int) -> String {
        switch n {
        case ..<1_000: "\(n)"
        case ..<10_000: String(format: "%.1fk", Double(n) / 1_000)
        case ..<1_000_000: "\(n / 1_000)k"
        default: String(format: "%.1fM", Double(n) / 1_000_000)
        }
    }
}

enum AgentTranscript {
    /// Longest text kept per entry: reasoning and replies read whole, a tool's result as a preview.
    static let textLimit = 6_000
    static let resultLimit = 600
    static let maskedLength = 2_500

    /// The entries of whole lines, oldest first. Tool results fill in the call they answer.
    static func parse(_ data: Data) -> [TranscriptEntry] {
        var out: [TranscriptEntry] = []
        apply(data, to: &out)
        return out
    }

    /// Adds the entries of `data` (whole lines) to `entries`: the reader feeds it what was appended since last time.
    static func apply(_ data: Data, to entries: inout [TranscriptEntry]) {
        // About a megabyte of whole lines at a time, each in its own autorelease pool: JSONSerialization's strings live
        // until a pool drains, and a 16 MB trace kept all of them.
        var start = data.startIndex
        while start < data.endIndex {
            var end = data.index(start, offsetBy: min(1_048_576, data.distance(from: start, to: data.endIndex)))
            if end < data.endIndex { end = data[end...].firstIndex(of: 0x0A).map { data.index(after: $0) } ?? data.endIndex }
            let piece = data[start..<end]
            autoreleasepool { applyLines(piece, to: &entries) }
            start = end
        }
    }

    private static func applyLines(_ data: Data, to entries: inout [TranscriptEntry]) {
        var toolAt: [String: Int] = [:]
        for (i, e) in entries.enumerated() where e.kind == .tool { toolAt[e.id] = i }
        let user = Data(#""type":"user""#.utf8), assistant = Data(#""type":"assistant""#.utf8)
        for line in data.split(separator: 0x0A) {
            // Most lines are request records and attachments: skip them without parsing.
            guard line.range(of: user) != nil || line.range(of: assistant) != nil,
                  let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let type = obj["type"] as? String, type == "user" || type == "assistant",
                  let message = obj["message"] as? [String: Any] else { continue }
            let ts = (obj["timestamp"] as? String).flatMap(date) ?? 0
            let uuid = obj["uuid"] as? String ?? UUID().uuidString
            let side = obj["isSidechain"] as? Bool ?? false
            let reply = message["id"] as? String ?? ""
            let usage = type == "assistant" ? TokenUsage(message["usage"]) : nil
            let ends = message["stop_reason"] as? String == "end_turn"
            let before = entries.count
            let parts: [[String: Any]]
            if let s = message["content"] as? String { parts = [["type": "text", "text": s]] } else {
                parts = message["content"] as? [[String: Any]] ?? []
            }
            for (n, p) in parts.enumerated() {
                let id = "\(uuid)#\(n)"
                switch (type, p["type"] as? String) {
                case ("user", "text"):
                    guard obj["isMeta"] as? Bool != true, obj["isCompactSummary"] as? Bool != true, !side,
                          let t = clean(p["text"] as? String), !t.hasPrefix("<") else { continue }
                    // Esc leaves this line in your name: the end of a turn, not a prompt.
                    if t.hasPrefix(interrupted) {
                        if let i = entries.lastIndex(where: { !$0.sidechain }) {
                            entries[i].endsTurn = true
                            entries[i].interrupted = true
                            if entries[i].kind == .tool, entries[i].end == nil { entries[i].end = ts }
                        }
                        continue
                    }
                    out(&entries, TranscriptEntry(id: id, kind: .prompt, ts: ts, text: t))
                case ("user", "tool_result"):
                    guard let use = p["tool_use_id"] as? String, let i = toolAt[use] else { continue }
                    entries[i].end = ts
                    entries[i].failed = p["is_error"] as? Bool ?? false
                    entries[i].result = preview(resultText(p["content"]))
                case ("assistant", "thinking"):
                    guard let t = clean(p["thinking"] as? String) else { continue }
                    out(&entries, TranscriptEntry(id: id, kind: .thinking, ts: ts, text: t, sidechain: side))
                case ("assistant", "text"):
                    guard let t = clean(p["text"] as? String) else { continue }
                    out(&entries, TranscriptEntry(id: id, kind: .said, ts: ts, text: t, sidechain: side))
                case ("assistant", "tool_use"):
                    let name = p["name"] as? String ?? "Tool"
                    let input = p["input"] as? [String: Any] ?? [:]
                    var e = TranscriptEntry(id: p["id"] as? String ?? id, kind: .tool, ts: ts, sidechain: side)
                    e.tool = name
                    (e.target, e.text) = describe(name, input)
                    e.target = Secrets.mask(e.target, marker: masked)
                    e.text = Secrets.mask(e.text, marker: masked)
                    if name == "Bash", let command = (input["command"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                       command.contains("\n") {
                        e.full = Secrets.mask(String(command.prefix(fullLimit)), marker: masked)
                    }
                    toolAt[e.id] = entries.count
                    entries.append(e)
                default: continue
                }
            }
            // Every part of a reply carries its tokens and whether it ended the turn.
            if type == "assistant", entries.count > before {
                for i in before..<entries.count {
                    entries[i].message = reply; entries[i].usage = usage; entries[i].endsTurn = ends
                }
            }
        }
    }

    /// The tokens of these entries, each reply once: the session's, or a turn's.
    static func usage<S: Sequence>(_ entries: S) -> TokenUsage where S.Element == TranscriptEntry {
        var seen: Set<String> = []
        var sum = TokenUsage()
        for e in entries {
            guard let u = e.usage, !e.message.isEmpty, seen.insert(e.message).inserted else { continue }
            sum = sum + u
        }
        return sum
    }

    static let masked = "[secret]"
    /// A script longer than this is cut: the box shows what it ran, not a file.
    static let fullLimit = 20_000
    static let interrupted = "[Request interrupted by user"

    private static func out(_ entries: inout [TranscriptEntry], _ e: TranscriptEntry) {
        var e = e
        e.text = Secrets.mask(e.text, marker: masked)
        entries.append(e)
    }

    /// The start of a tool's result, masked. Only a piece a little longer than what is kept: masking whole results, up
    /// to hundreds of kilobytes each, took most of the seconds a long session needed to open.
    static func preview(_ text: String) -> String {
        guard text.utf8.count > maskedLength else { return String(Secrets.mask(text, marker: masked).prefix(resultLimit)) }
        var piece = text.prefix(maskedLength)
        // Cut between words: half a token at the end would not read as one.
        if let space = piece.lastIndex(where: \.isWhitespace) { piece = piece[..<space] }
        var out = Secrets.mask(String(piece), marker: masked)
        // A key that goes on past the cut has no end line to be known by.
        if let key = out.range(of: "-----BEGIN [A-Z ]*PRIVATE KEY-----", options: .regularExpression) { out = out[..<key.lowerBound] + masked }
        return String(out.prefix(resultLimit))
    }

    private static func clean(_ text: String?) -> String? {
        guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return String(t.prefix(textLimit))
    }

    private static func resultText(_ content: Any?) -> String {
        if let s = content as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        let parts = content as? [[String: Any]] ?? []
        return parts.compactMap { $0["text"] as? String }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A tool call in one line, and what it was for: Claude Code's own tools by name, any other (an MCP server's)
    /// by its first value.
    static func describe(_ tool: String, _ input: [String: Any]) -> (target: String, why: String) {
        func s(_ key: String) -> String { (input[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        func oneLine(_ t: String) -> String { t.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? "" }
        switch tool {
        case "Bash": return (oneLine(s("command")), s("description"))
        case "Read", "Write", "Edit", "MultiEdit", "NotebookEdit": return (s("file_path").isEmpty ? s("notebook_path") : s("file_path"), "")
        case "Grep": return (s("pattern") + (s("path").isEmpty ? "" : "  in " + s("path")), "")
        case "Glob": return (s("pattern") + (s("path").isEmpty ? "" : "  in " + s("path")), "")
        case "WebFetch": return (s("url"), oneLine(s("prompt")))
        case "WebSearch": return (s("query"), "")
        case "Task", "Agent": return (s("description"), oneLine(s("prompt")))
        case "Skill": return (s("skill"), s("args"))
        case "TodoWrite":
            let todos = input["todos"] as? [[String: Any]] ?? []
            return ("\(todos.count) item\(todos.count == 1 ? "" : "s")",
                    todos.compactMap { $0["content"] as? String }.prefix(3).joined(separator: " · "))
        default:
            let first = input.keys.sorted().compactMap { input[$0] as? String }.first ?? ""
            return (oneLine(first), "")
        }
    }

    /// What kind of thing a tool does, for its icon and its words.
    enum ToolKind { case shell, read, write, search, web, agent, plan, other }

    static func kind(_ tool: String) -> ToolKind {
        switch tool {
        case "Bash", "BashOutput", "KillShell": .shell
        case "Read", "NotebookRead": .read
        case "Write", "Edit", "MultiEdit", "NotebookEdit": .write
        case "Grep", "Glob", "LS": .search
        case "WebFetch", "WebSearch": .web
        case "Task", "Agent": .agent
        case "TodoWrite", "ExitPlanMode", "EnterPlanMode", "Skill": .plan
        default: .other
        }
    }

    nonisolated(unsafe) private static let iso: ISO8601DateFormatter = {   // immutable once made, only read
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func date(_ s: String) -> Double? { iso.date(from: s)?.timeIntervalSince1970 }
}

// MARK: - Reader

/// One session's transcript, as far as it is read.
struct SessionTranscript {
    /// `waiting`: not asked for yet. `none`: the agent keeps none Hostwatch can read.
    enum State { case waiting, none, reading, read }
    var state = State.waiting
    var entries: [TranscriptEntry] = []
    var skipped = false
    var revision = -1
    var opened = -1
    var found: Bool { state == .reading || state == .read }
}

/// Follows one transcript: reads what was appended since last time, in the background, every two seconds while the
/// session runs. Only the session on screen is read.
@MainActor
final class TranscriptReader: ObservableObject {
    /// Whose transcript this is. A view draws before the reader is told about a switch, so it asks with its session.
    @Published private(set) var session = 0
    /// Moved when another transcript is opened and as its parts arrive, never when a line is added.
    @Published private(set) var opened = 0
    /// Read as far as it goes, not only its latest steps.
    @Published private(set) var whole = false
    @Published private(set) var entries: [TranscriptEntry] = []
    @Published private(set) var path: String?
    /// Grows with each read, for the views' memos.
    @Published private(set) var revision = 0
    /// Whether the file's start was left out: it was longer than `window`.
    @Published private(set) var skipped = false

    /// How much of a transcript's end is read when it is opened. A session running for days writes hundreds of
    /// megabytes (758 MB seen), all of it read into memory and parsed to show its last prompts.
    nonisolated static let window: UInt64 = 16 << 20

    /// Read first, so the latest steps show at once, before the rest of `window` is parsed.
    nonisolated static let first: UInt64 = 1 << 20

    private var offset: UInt64 = 0
    private var pending = Data()
    private var timer: Timer?
    private var reading = false
    /// The sessions looked at lately: going back to one shows it at once, and reads only what was added.
    private var kept: [Kept] = []
    private struct Kept { var path: String; var entries: [TranscriptEntry]; var offset: UInt64; var pending: Data; var skipped: Bool }
    private static let keeps = 6

    /// Starts following `path` (nil: no transcript, Codex and the like), or keeps following it.
    func follow(_ path: String?, live: Bool, of session: Int = 0) {
        if self.session != session { self.session = session }
        if path != self.path {
            keep()
            self.path = path
            let old = kept.first { $0.path == path }
            entries = old?.entries ?? []; offset = old?.offset ?? 0; pending = old?.pending ?? Data(); skipped = old?.skipped ?? false
            whole = old != nil
            revision += 1
            opened += 1
            reading = false                                 // a read of the other file comes back to nothing
            read()
        }
        timer?.invalidate()
        timer = nil
        guard live, path != nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.read() }
        }
    }

    func stop() { timer?.invalidate(); timer = nil }

    /// The transcript as this session may show it: nothing while the reader still holds another's.
    func of(_ session: Int) -> SessionTranscript {
        guard session == self.session else { return SessionTranscript() }
        return SessionTranscript(state: path == nil ? .none : whole ? .read : .reading, entries: path == nil ? [] : entries,
                                 skipped: skipped, revision: revision, opened: opened)
    }

    private func keep() {
        guard let path, offset > 0 else { return }          // opened and left before it was read: nothing to keep
        kept.removeAll { $0.path == path }
        kept.insert(Kept(path: path, entries: entries, offset: offset, pending: pending, skipped: skipped), at: 0)
        if kept.count > Self.keeps { kept.removeLast() }
    }

    /// Which read is the current one: switching away and back must not let an older one finish into a newer.
    private var turn = 0

    private func read() {
        guard let path, !reading else { return }
        reading = true
        turn += 1
        let mine = turn, from = offset, carry = pending, old = entries
        Task.detached(priority: .userInitiated) {
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.uint64Value ?? 0
            // A glimpse of the end while the whole is read.
            if from == 0, size > Self.first * 2 {
                let glimpse = Self.piece(path, from: 0, window: Self.first, carry: Data(), old: [])
                await MainActor.run {
                    guard self.turn == mine, self.path == path, !glimpse.list.isEmpty else { return }
                    self.entries = glimpse.list; self.skipped = true; self.revision += 1; self.opened += 1
                }
            }
            // Shorter than what was read: written anew, so it is read anew.
            let anew = size < from
            let got = Self.piece(path, from: anew ? 0 : from, window: Self.window, carry: anew ? Data() : carry, old: anew ? [] : old)
            await MainActor.run {
                guard self.turn == mine, self.path == path else { return }
                self.reading = false
                self.offset = got.end
                self.pending = got.rest
                if from == 0 || anew { if self.skipped != got.late { self.skipped = got.late } }
                if got.changed || anew { self.entries = got.list; self.revision += 1 }
                if !self.whole { self.whole = true; self.opened += 1 }
            }
        }
    }

    /// The entries of a file from `from`, or of its last `window` bytes when it is opened, after those known.
    nonisolated private static func piece(_ path: String, from: UInt64, window: UInt64, carry: Data, old: [TranscriptEntry])
        -> (list: [TranscriptEntry], end: UInt64, rest: Data, late: Bool, changed: Bool) {
        var data = carry, end = from, late = false
        if let h = FileHandle(forReadingAtPath: path) {
            var start = from
            // Opened: only its end. The first line there is cut, so it starts after the first newline.
            if from == 0, let size = try? h.seekToEnd(), size > window { start = size - window; late = true }
            try? h.seek(toOffset: start)
            if var more = try? h.readToEnd() {
                end = start + UInt64(more.count)
                if late { more = more.firstIndex(of: 0x0A).map { Data(more[more.index(after: $0)...]) } ?? Data() }
                data.append(more)
            }
            try? h.close()
        }
        // Only whole lines: the last one may still be being written.
        let cut = data.lastIndex(of: 0x0A).map { data.index(after: $0) } ?? data.startIndex
        let whole = data[data.startIndex..<cut], rest = Data(data[cut...])
        var list = old
        if !whole.isEmpty { AgentTranscript.apply(Data(whole), to: &list) }
        return (list, end, rest, late, !whole.isEmpty)
    }
}
