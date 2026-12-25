import AppKit
import Foundation

// Coding agent guard: a hook before each tool call (`Hostwatch --claude-hook [--agent codex|gemini]`) hands every
// shell command, file write, read and web fetch to Hostwatch before it happens. Dangerous → blocked; risky → you're
// asked (in Claude Code, or in a Hostwatch panel when the agent won't or can't ask); everything else → the agent's
// normal permissions. Hostwatch never answers "allow", so it can only make an agent stricter.

/// The app's answer to the hook.
struct GuardReply: Codable, Equatable, Sendable {
    enum Decision: String, Codable, Sendable { case none, ask, deny }
    var decision: Decision
    var reason: String = ""

    static let none = GuardReply(decision: .none)

    /// What Claude Code's hook prints: nothing (normal permissions) or its PreToolUse decision.
    var hookOutput: Data? { AgentIntegration.claudeCode.hookOutput(self) }
}

/// One tool call, as the hook receives it.
struct GuardRequest: Sendable {
    var tool: String
    var input: [String: any Sendable]
    var cwd: String
    var mode: String
    var session: String
    /// The agent process the hook runs under (found by the hook itself): the app's session for this call.
    var agentPid: Int
    /// Claude Code's transcript file for the session (its first lines carry the session's title).
    var transcript: String
    /// Which agent made the call (told by the hook, which knows from its flag).
    var agent: AgentIntegration

    init?(json: Data) {
        guard let obj = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
              let tool = obj["tool_name"] as? String else { return nil }
        self.tool = CommandGuard.canonical(tool)
        agent = (obj[Self.agentKey] as? String).flatMap(AgentIntegration.init(rawValue:)) ?? .claudeCode
        input = (obj["tool_input"] as? [String: Any] ?? [:]).compactMapValues { Self.sendable($0) }
        cwd = obj["cwd"] as? String ?? ""
        mode = obj["permission_mode"] as? String ?? "default"
        session = obj["session_id"] as? String ?? ""
        agentPid = (obj[Self.agentPidKey] as? NSNumber)?.intValue ?? 0
        transcript = obj["transcript_path"] as? String ?? ""
    }

    /// Added by the hook before it asks the app: the agent process's pid, and which agent it is.
    static let agentPidKey = "hostwatch_agent_pid"
    static let agentKey = "hostwatch_agent"

    /// The hook's input with the agent pid added (the app can't see the hook's lineage, the hook can).
    static func withAgentPid(_ json: Data, pid: Int, agent: AgentIntegration = .claudeCode) -> Data {
        guard var obj = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { return json }
        if pid > 0 { obj[agentPidKey] = pid }
        if agent != .claudeCode { obj[agentKey] = agent.rawValue }
        return (try? JSONSerialization.data(withJSONObject: obj)) ?? json
    }

    private static func sendable(_ v: Any) -> (any Sendable)? {
        switch v {
        case let s as String: s
        case let n as NSNumber: n.doubleValue
        case let a as [[String: Any]]: a.map { $0.compactMapValues { $0 as? String } }
        default: nil
        }
    }

    /// What the call is about, for the panel and the log: the command, the file or the URL.
    var subject: String {
        for key in ["command", "file_path", "absolute_path", "notebook_path", "url", "path", "prompt"] {
            if let s = input[key] as? String, !s.isEmpty { return s }
        }
        return tool
    }

    /// The agent won't show its own prompt: Claude Code in these modes, Codex and Gemini never. "Ask" would mean
    /// "run", so Hostwatch asks in its panel.
    var agentWontAsk: Bool { !agent.canAsk || ["bypassPermissions", "dontAsk"].contains(mode) }
}

enum ClaudeHook {
    static let flag = "--claude-hook"
    /// Followed by `codex` or `gemini`: whose dialect the hook reads and answers in.
    static let agentFlag = "--agent"
    /// Seconds the hook may take (Claude Code cancels it after this, set in the hook's settings).
    static let timeout = 90
    /// How long Hostwatch's panel waits for you before it blocks the call.
    static let confirmSeconds: TimeInterval = 60

    static var socketPath: String { AppPaths.support.appendingPathComponent("guard/claude.sock").path }

    /// The decision for a verdict. `confirm` asks you in Hostwatch (nil when Hostwatch isn't running).
    static func reply(_ v: GuardVerdict, request: GuardRequest, confirm: ((String) -> Bool?)?) -> GuardReply {
        switch v.level {
        case .ok:
            return .none
        case .deny:
            return GuardReply(decision: .deny, reason: "Hostwatch blocked this: it \(v.summary). If it's really needed, "
                              + "ask the user to run it themselves.")
        case .ask:
            guard request.agentWontAsk else { return GuardReply(decision: .ask, reason: "Hostwatch: this \(v.summary).") }
            switch confirm?(v.summary) {
            case true?: return .none
            case false?: return GuardReply(decision: .deny, reason: "The user declined this in Hostwatch: it \(v.summary).")
            case nil:
                return GuardReply(decision: .deny, reason: "Hostwatch couldn't ask the user (\(request.agent.title) isn't asking "
                                  + "and Hostwatch didn't get an answer): it \(v.summary). Ask the user to run it themselves.")
            }
        }
    }

    /// `Hostwatch --claude-hook`: reads the call from stdin, asks the running app (or judges it here with the
    /// built-in rules when the app isn't running), prints the decision. Always exits 0: a broken hook mustn't
    /// break Claude Code, and blocking is said in JSON.
    static func run() -> Never {
        let args = CommandLine.arguments
        let agent = args.firstIndex(of: agentFlag).flatMap { args.indices.contains($0 + 1) ? AgentIntegration(rawValue: args[$0 + 1]) : nil }
            ?? .claudeCode
        let input = FileHandle.standardInput.readDataToEndOfFile()
        let tagged = GuardRequest.withAgentPid(input, pid: AgentSessions.agentAncestor(of: Int(getpid())), agent: agent)
        guard let request = GuardRequest(json: tagged) else { exit(0) }
        let reply = askApp(tagged) ?? Self.reply(CommandGuard().assess(tool: request.tool, input: request.input, cwd: request.cwd),
                                               request: request, confirm: nil)
        if let out = agent.hookOutput(reply) { FileHandle.standardOutput.write(out) }
        exit(0)
    }

    /// The running app's reply over its socket; nil if it isn't running or doesn't answer in time.
    static func askApp(_ input: Data, path: String = socketPath) -> GuardReply? {
        guard let fd = UnixSocket.connect(path) else { return nil }
        defer { close(fd) }
        var timeout = timeval(tv_sec: Int(confirmSeconds) + 20, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var line = input.filter { $0 != 0x0A }
        line.append(0x0A)
        guard UnixSocket.send(fd, line), let answer = UnixSocket.readLine(fd, limit: 64_000) else { return nil }
        return try? JSONDecoder().decode(GuardReply.self, from: answer)
    }
}

enum UnixSocket {
    static func connect(_ path: String) -> Int32? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { close(fd); return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in raw.copyBytes(from: bytes); raw[bytes.count] = 0 }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0 else { close(fd); return nil }
        return fd
    }

    static func send(_ fd: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { raw in
            var sent = 0
            while sent < raw.count {
                let n = Darwin.send(fd, raw.baseAddress! + sent, raw.count - sent, 0)
                if n <= 0 { if n < 0 && errno == EINTR { continue }; return false }
                sent += n
            }
            return true
        }
    }

    /// One line (without the newline), or nil on timeout, close or overflow.
    static func readLine(_ fd: Int32, limit: Int) -> Data? {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 16_384)
        while buffer.count <= limit {
            let n = recv(fd, &chunk, chunk.count, 0)
            if n < 0 && errno == EINTR { continue }
            if n <= 0 { return nil }
            buffer.append(contentsOf: chunk[0..<n])
            if let nl = buffer.firstIndex(of: 0x0A) { return buffer[buffer.startIndex..<nl] }
        }
        return nil
    }
}

// MARK: - Claude Code's settings file

/// Adds and removes Hostwatch's hook in an agent's user settings (~/.claude/settings.json, ~/.codex/hooks.json,
/// ~/.gemini/settings.json), leaving everything else as it is.
enum ClaudeSettingsFile {
    static var defaultURL: URL { url(.claudeCode) }
    static func url(_ agent: AgentIntegration) -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(agent.settingsPath)
    }

    static func command(executable: String, agent: AgentIntegration = .claudeCode) -> String {
        "'" + executable.replacingOccurrences(of: "'", with: "'\\''") + "' " + ClaudeHook.flag
            + (agent == .claudeCode ? "" : " \(ClaudeHook.agentFlag) \(agent.rawValue)")
    }

    enum Problem: Error, Equatable { case unreadable(String) }

    static func read(_ url: URL) throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        guard let data = FileManager.default.contents(atPath: url.path),
              let obj = (data.isEmpty ? [:] : try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Problem.unreadable("\(url.path) isn't valid JSON, so Hostwatch won't change it")
        }
        return obj
    }

    /// Our hook's command line, if installed.
    static func installedCommand(in json: [String: Any], agent: AgentIntegration = .claudeCode) -> String? {
        let groups = (json["hooks"] as? [String: Any])?[agent.hookEvent] as? [[String: Any]] ?? []
        for group in groups {
            for hook in group["hooks"] as? [[String: Any]] ?? [] {
                if let c = hook["command"] as? String, c.contains(ClaudeHook.flag) { return c }
            }
        }
        return nil
    }

    /// Claude Code's switch for every hook. Codex keeps its switch in config.toml, Gemini in a session command.
    static func hooksDisabled(in json: [String: Any], agent: AgentIntegration = .claudeCode) -> Bool {
        agent == .claudeCode && json["disableAllHooks"] as? Bool == true
    }

    static func adding(_ command: String, to json: [String: Any], agent: AgentIntegration = .claudeCode) -> [String: Any] {
        var json = removing(from: json, agent: agent)
        var hooks = json["hooks"] as? [String: Any] ?? [:]
        var groups = hooks[agent.hookEvent] as? [[String: Any]] ?? []
        groups.append(["matcher": agent.matcher, "hooks": [agent.hookEntry(command)]])
        hooks[agent.hookEvent] = groups
        json["hooks"] = hooks
        return json
    }

    static func removing(from json: [String: Any], agent: AgentIntegration = .claudeCode) -> [String: Any] {
        var json = json
        let event = agent.hookEvent
        guard var hooks = json["hooks"] as? [String: Any], let groups = hooks[event] as? [[String: Any]] else { return json }
        let kept: [[String: Any]] = groups.compactMap { group in
            var group = group
            let list = (group["hooks"] as? [[String: Any]] ?? []).filter { !(($0["command"] as? String ?? "").contains(ClaudeHook.flag)) }
            if list.isEmpty, group["hooks"] != nil { return nil }
            group["hooks"] = list
            return group
        }
        if kept.isEmpty { hooks.removeValue(forKey: event) } else { hooks[event] = kept }
        if hooks.isEmpty { json.removeValue(forKey: "hooks") } else { json["hooks"] = hooks }
        return json
    }

    /// Writes atomically; the first time, keeps the original next to it (settings.json.before-hostwatch).
    static func write(_ json: [String: Any], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let backup = url.appendingPathExtension("before-hostwatch")
        if FileManager.default.fileExists(atPath: url.path), !FileManager.default.fileExists(atPath: backup.path) {
            try? FileManager.default.copyItem(at: url, to: backup)
        }
        var data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(0x0A)
        try data.write(to: url, options: .atomic)
    }
}

// MARK: - The app's side

/// A call Hostwatch is asking you about (the agent won't ask itself).
struct GuardPrompt: Identifiable {
    let id = UUID()
    var agent: AgentIntegration = .claudeCode
    let tool: String
    let subject: String
    let reason: String
    let cwd: String
    let deadline: Date
    let answer: (Bool?) -> Void
}

struct GuardLogEntry: Codable, Identifiable, Equatable {
    enum Outcome: String, Codable { case blocked, asked, allowedHere, declinedHere, noAnswer }
    var id = UUID()
    var date: Date
    var tool: String
    var subject: String
    var reason: String
    var cwd: String
    var outcome: Outcome
    /// Nil in entries from before other agents were guarded: Claude Code.
    var agent: AgentIntegration?
}

@MainActor
final class ClaudeGuard: ObservableObject {
    /// Touch ID before Allow, when you turned it on (ADR 0047).
    var presence = PresenceGate.live
    enum Status: Equatable {
        case off, active, missing, hooksDisabled, failed(String)
    }

    /// The agents whose hook is on.
    @Published private(set) var agents: Set<AgentIntegration>
    @Published private(set) var statuses: [AgentIntegration: Status] = [:]
    /// Claude Code's switch and state, the ones the menus and the welcome guide show.
    var enabled: Bool { agents.contains(.claudeCode) }
    var status: Status { status(.claudeCode) }
    func isOn(_ agent: AgentIntegration) -> Bool { agents.contains(agent) }
    func status(_ agent: AgentIntegration) -> Status { statuses[agent] ?? .off }
    @Published private(set) var log: [GuardLogEntry] = []
    @Published private(set) var checked = 0
    @Published private(set) var prompts: [GuardPrompt] = []

    /// Host or IP → why it's known-bad (the threat lists).
    var listed: (String) -> String? = { _ in nil }
    /// A package → the malicious-package record that lists it.
    var listedPackage: (PackageRef) -> String? = { _ in nil }
    var lookalikePackage: (PackageRef) -> String? = { _ in nil }
    /// The packages among these first published in the last week (the opt-in age check); nil when it's off.
    var newPackages: (([PackageRef]) async -> [(PackageRef, Date)])?
    /// Called when prompts appear or go (the app shows or hides the panel).
    var onPromptsChange: (() -> Void)?
    /// You answered a question (allow): the decision log.
    var onAnswered: ((GuardPrompt, Bool) -> Void)?

    let settingsURL: URL
    /// Each agent's hooks file. Beside `settingsURL` when that isn't the real one (tests never touch ~/.codex).
    let settingsURLs: [AgentIntegration: URL]
    let executable: String
    let socketPath: String
    private let defaults: UserDefaults
    private let logURL: URL
    private var server: Int32 = -1
    private var timer: Timer?
    static let maxLog = 300

    init(settingsURL: URL = ClaudeSettingsFile.defaultURL, executable: String = Bundle.main.executablePath ?? CommandLine.arguments[0],
         defaults: UserDefaults = .sealed, logURL: URL = AppPaths.support.appendingPathComponent("claude-guard.json"),
         socketPath: String = ClaudeHook.socketPath) {
        self.settingsURL = settingsURL
        let real = settingsURL == ClaudeSettingsFile.defaultURL
        settingsURLs = Dictionary(uniqueKeysWithValues: AgentIntegration.allCases.map { agent in
            (agent, agent == .claudeCode ? settingsURL
                : real ? ClaudeSettingsFile.url(agent)
                : settingsURL.deletingLastPathComponent().appendingPathComponent("\(agent.rawValue)-hooks.json"))
        })
        self.socketPath = socketPath
        self.executable = executable
        self.defaults = defaults
        self.logURL = logURL
        agents = Set(AgentIntegration.allCases.filter { defaults.bool(forKey: $0.guardKey) })
        if let data = Vault.shared.read(logURL), let saved = try? JSONDecoder.iso.decode(Saved.self, from: data) {
            log = saved.log; checked = saved.checked
        }
    }

    private struct Saved: Codable { var log: [GuardLogEntry]; var checked: Int }

    private var commandGuard: CommandGuard {
        var g = CommandGuard(listed: listed)
        g.listedPackage = listedPackage
        g.lookalikePackage = lookalikePackage
        return g
    }

    /// `Hostwatch --guard-report`: what the guard stopped, by reason, with how you answered and a few examples. Read
    /// only, for tuning its rules against real use (the log is sealed, so only the signed app can read it).
    func report(examples: Int = 4) -> String {
        var out = ["Checked \(checked) tool calls. Logged \(log.count) (the last \(Self.maxLog))."]
        let groups = Dictionary(grouping: log, by: \.reason).sorted { $0.value.count > $1.value.count }
        for (reason, entries) in groups {
            let outcomes = Dictionary(grouping: entries, by: \.outcome.rawValue).map { "\($0.key) \($0.value.count)" }.sorted()
            out.append("")
            out.append("\(entries.count)× \(reason)  [\(outcomes.joined(separator: ", "))]")
            for e in entries.prefix(examples) {
                out.append("    \(e.tool): \(e.subject.replacingOccurrences(of: "\n", with: " ").prefix(220))")
            }
        }
        // The same commands through today's rules: what would still be stopped.
        let checker = commandGuard
        let shells = log.filter { $0.tool == "Bash" }
        let still = shells.filter { checker.assess(tool: "Bash", input: ["command": $0.subject], cwd: $0.cwd).level != .ok }
        out.append("")
        out.append("Today's rules on the \(shells.count) logged commands: \(still.count) would still be stopped.")
        for e in still {
            let v = checker.assess(tool: "Bash", input: ["command": e.subject], cwd: e.cwd)
            out.append("    \(v.summary)  ←  \(e.subject.replacingOccurrences(of: "\n", with: " ").prefix(140))")
        }
        return out.joined(separator: "\n")
    }

    var hookCommand: String { hookCommand(.claudeCode) }
    func hookCommand(_ agent: AgentIntegration) -> String { ClaudeSettingsFile.command(executable: executable, agent: agent) }

    /// The hook as a settings fragment, to paste into another settings file of the agent (a project's, a managed one).
    var configFragment: String { configFragment(.claudeCode) }
    func configFragment(_ agent: AgentIntegration) -> String {
        let json = ClaudeSettingsFile.adding(hookCommand(agent), to: [:], agent: agent)
        guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Installing

    func setEnabled(_ on: Bool) { setEnabled(on, for: .claudeCode) }

    /// Turning a guard off waits for Touch ID when you turned it on (ADR 0047).
    func setEnabled(_ on: Bool, for agent: AgentIntegration, confirmed: Bool = false) {
        if !on, presence.waits("stop guarding \(agent.title)", confirmed: confirmed,
                               then: { [weak self] in self?.setEnabled(false, for: agent, confirmed: true) }) { return }
        let url = settingsURLs[agent] ?? ClaudeSettingsFile.url(agent)
        do {
            let json = try ClaudeSettingsFile.read(url)
            let updated = on ? ClaudeSettingsFile.adding(hookCommand(agent), to: json, agent: agent)
                : ClaudeSettingsFile.removing(from: json, agent: agent)
            try ClaudeSettingsFile.write(updated, to: url)
            if on { agents.insert(agent) } else { agents.remove(agent) }
            defaults.set(on, forKey: agent.guardKey)
            refreshStatus()
        } catch {
            statuses[agent] = .failed((error as? ClaudeSettingsFile.Problem).map { if case .unreadable(let s) = $0 { s } else { "" } }
                                      ?? error.localizedDescription)
        }
    }

    /// Whether each hook is still in its agent's settings; keeps its path current if the app moved.
    func refreshStatus() {
        for agent in AgentIntegration.allCases { statuses[agent] = currentStatus(agent) }
    }

    private func currentStatus(_ agent: AgentIntegration) -> Status {
        guard agents.contains(agent) else { return .off }
        let url = settingsURLs[agent] ?? ClaudeSettingsFile.url(agent)
        guard let json = try? ClaudeSettingsFile.read(url) else { return .failed("\(url.path) isn't valid JSON") }
        guard let installed = ClaudeSettingsFile.installedCommand(in: json, agent: agent) else { return .missing }
        if installed != hookCommand(agent), FileManager.default.isExecutableFile(atPath: executable) {
            try? ClaudeSettingsFile.write(ClaudeSettingsFile.adding(hookCommand(agent), to: json, agent: agent), to: url)
        }
        return ClaudeSettingsFile.hooksDisabled(in: json, agent: agent) ? .hooksDisabled : .active
    }

    // MARK: Serving the hook

    func start() {
        refreshStatus()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshStatus() }
        }
        do {
            server = try AgentSocket.create(path: socketPath, clientUID: nil)
        } catch {
            NSLog("Hostwatch: Claude guard socket: \(error)")
            return
        }
        let fd = server
        Thread.detachNewThread { [weak self] in self?.accept(fd) }
    }

    nonisolated private func accept(_ server: Int32) {
        while true {
            let fd = Darwin.accept(server, nil, nil)
            if fd < 0 { if errno == EINTR || errno == EAGAIN { continue }; return }
            // Only this user's processes (the socket is 0600 in our folder; checked again here).
            guard let peer = AgentSocket.peer(fd), peer.uid == getuid() else { close(fd); continue }
            var timeout = timeval(tv_sec: 5, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            var on: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            Thread.detachNewThread { [weak self] in self?.serve(fd) }
        }
    }

    nonisolated private func serve(_ fd: Int32) {
        defer { close(fd) }
        guard let line = UnixSocket.readLine(fd, limit: 4_000_000), let request = GuardRequest(json: line) else { return }
        let done = DispatchSemaphore(value: 0)
        let box = ReplyBox()
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { done.signal(); return }
                self.handle(request) { reply in box.reply = reply; done.signal() }
            }
        }
        _ = done.wait(timeout: .now() + ClaudeHook.confirmSeconds + 10)
        let reply = box.reply ?? GuardReply(decision: .deny, reason: "Hostwatch didn't answer in time.")
        guard var data = try? JSONEncoder().encode(reply) else { return }
        data.append(0x0A)
        _ = UnixSocket.send(fd, data)
    }

    private final class ReplyBox: @unchecked Sendable { var reply: GuardReply? }   // written once, read after a wait

    /// Every call the hook reports, before it's judged (the app ties it to an agent session).
    var onRequest: ((GuardRequest) -> Void)?

    /// Why the project's limits for agents refuse this call (ADR 0032), nil when they don't. Set by the app.
    var agentLimit: ((GuardRequest) -> String?)?

    /// Judges a call and answers through `reply` (at once, or after you answer the panel).
    func handle(_ request: GuardRequest, reply: @escaping (GuardReply) -> Void) {
        onRequest?(request)
        if let why = agentLimit?(request) {
            checked += 1
            record(request, GuardVerdict(level: .deny, reasons: [why]), .blocked)
            reply(GuardReply(decision: .deny, reason: "Hostwatch blocked this: \(why). The user set this limit for the project. Don't look for a way around it, ask the user."))
            return
        }
        let verdict = commandGuard.assess(tool: request.tool, input: request.input, cwd: request.cwd)
        checked += 1
        // A package installed by name may be days old (a name an AI made up, registered by someone): asked first.
        if verdict.level == .ok, request.tool == "Bash", let newPackages {
            let refs = CommandGuard.namedInstalls(in: request.input["command"] as? String ?? "")
            if !refs.isEmpty {
                Task { @MainActor [weak self] in
                    let young = await newPackages(refs)
                    let v = young.isEmpty ? verdict : GuardVerdict(level: .ask, reasons: young.map { ref, date in
                        "installs \(ref.name), first published \(date.formatted(.relative(presentation: .named)))"
                    })
                    self?.finish(request, v, reply: reply)
                }
                return
            }
        }
        finish(request, verdict, reply: reply)
    }

    private func finish(_ request: GuardRequest, _ verdict: GuardVerdict, reply: @escaping (GuardReply) -> Void) {
        switch verdict.level {
        case .ok:
            reply(.none)
            if checked % 25 == 0 { save() }
        case .deny:
            record(request, verdict, .blocked)
            reply(ClaudeHook.reply(verdict, request: request, confirm: nil))
        case .ask where !request.agentWontAsk:
            record(request, verdict, .asked)
            reply(ClaudeHook.reply(verdict, request: request, confirm: nil))
        case .ask:
            let prompt = GuardPrompt(agent: request.agent, tool: request.tool, subject: request.subject, reason: verdict.summary, cwd: request.cwd,
                                     deadline: Date().addingTimeInterval(ClaudeHook.confirmSeconds)) { [weak self] answer in
                guard let self else { return }
                self.record(request, verdict, answer == true ? .allowedHere : answer == false ? .declinedHere : .noAnswer)
                reply(ClaudeHook.reply(verdict, request: request, confirm: { _ in answer }))
            }
            prompts.append(prompt)
            onPromptsChange?()
            DispatchQueue.main.asyncAfter(deadline: .now() + ClaudeHook.confirmSeconds) { [weak self] in
                self?.answer(prompt.id, nil)
            }
        }
    }

    /// Your answer in the panel (nil: no answer in time). Allow waits for Touch ID when you turned it on (ADR 0047).
    func answer(_ id: UUID, _ allow: Bool?, confirmed: Bool = false) {
        guard let i = prompts.firstIndex(where: { $0.id == id }) else { return }
        if allow == true, presence.waits("let \(prompts[i].agent.title) use \(prompts[i].tool)", confirmed: confirmed,
                                         then: { [weak self] in self?.answer(id, true, confirmed: true) }) { return }
        let prompt = prompts.remove(at: i)
        if let allow { onAnswered?(prompt, allow) }
        prompt.answer(allow)
        onPromptsChange?()
    }

    private func record(_ request: GuardRequest, _ verdict: GuardVerdict, _ outcome: GuardLogEntry.Outcome) {
        let entry = GuardLogEntry(date: Date(), tool: request.tool,
                                  subject: String(Secrets.mask(request.subject, marker: Secrets.historyMarker).prefix(2_000)),
                                  reason: verdict.summary, cwd: request.cwd, outcome: outcome,
                                  agent: request.agent == .claudeCode ? nil : request.agent)
        log.insert(entry, at: 0)
        if log.count > Self.maxLog { log.removeLast(log.count - Self.maxLog) }
        save()
    }

    func clearLog() { log = []; checked = 0; save() }

    /// Blocked or asked in the last 24 hours.
    var recentCount: Int { log.filter { $0.date > Date().addingTimeInterval(-86400) }.count }
    var recentBlocked: Int { log.filter { $0.date > Date().addingTimeInterval(-86400) && $0.outcome == .blocked }.count }

    private func save() {
        guard let data = try? JSONEncoder.iso.encode(Saved(log: log, checked: checked)) else { return }
        try? FileManager.default.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Vault.shared.write(data, to: logURL)
        chmod(logURL.path, 0o600)
    }
}

private extension JSONDecoder {
    static let iso: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}

private extension JSONEncoder {
    static let iso: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
}
