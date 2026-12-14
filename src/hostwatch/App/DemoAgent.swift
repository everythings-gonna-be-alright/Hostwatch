#if DEMO
import Foundation

/// A made-up Claude Code session for screenshots: two prompts in a web project, the commands they ran and a transcript
/// to match. All of it in the last ten minutes, so the timeline's default span shows it whole.
enum DemoAgent {
    static let pid = 7100
    static let cwd = Demo.home + "/Documents/shop-app"
    static let sessionID = "5f0c2a8e-3b1d-4c7a-9e21-6d4b8f0a7c13"

    /// The transcript, where a session in `cwd` with this id looks for it.
    static func writeTranscript(projects: URL, now: Date = Date()) {
        let folder = projects.appendingPathComponent(cwd.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ".", with: "-"))
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? transcript(now: now).write(to: folder.appendingPathComponent(sessionID + ".jsonl"))
    }

    static func transcript(now: Date) -> Data {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var n = 0
        func line(_ ago: TimeInterval, _ type: String, _ content: Any) -> String {
            n += 1
            let o: [String: Any] = ["type": type, "uuid": "d\(n)", "timestamp": f.string(from: now.addingTimeInterval(-ago)),
                                    "cwd": cwd, "gitBranch": "login-page", "message": ["role": type, "content": content]]
            return String(data: (try? JSONSerialization.data(withJSONObject: o)) ?? Data(), encoding: .utf8) ?? ""
        }
        func prompt(_ ago: TimeInterval, _ text: String) -> String { line(ago, "user", [["type": "text", "text": text]]) }
        func call(_ ago: TimeInterval, _ id: String, _ name: String, _ input: [String: Any], thinking: String? = nil, text: String? = nil) -> String {
            var blocks: [[String: Any]] = []
            if let thinking { blocks.append(["type": "thinking", "thinking": thinking]) }
            if let text { blocks.append(["type": "text", "text": text]) }
            blocks.append(["type": "tool_use", "id": id, "name": name, "input": input])
            return line(ago, "assistant", blocks)
        }
        func result(_ ago: TimeInterval, _ id: String, _ text: String) -> String {
            line(ago, "user", [["type": "tool_result", "tool_use_id": id, "content": text]])
        }
        // The reply that ends a turn: the agent waits for you.
        func say(_ ago: TimeInterval, _ text: String) -> String {
            line(ago, "assistant", [["type": "text", "text": text]]).replacingOccurrences(of: #""role":"assistant""#, with: #""role":"assistant","stop_reason":"end_turn""#)
        }
        let src = cwd + "/src/"
        let lines = [
            #"{"type":"custom-title","customTitle":"Login page"}"#,
            prompt(560, "Add a login page with email and password, and a test for it"),
            call(554, "t1", "Read", ["file_path": src + "App.tsx"],
                 thinking: "I'll look at how the app routes pages first, then add the form.", text: "Let me look at the routes."),
            result(553, "t1", "export default function App() { … }"),
            call(540, "t2", "Bash", ["command": "npm install react-hook-form", "description": "Add the form library"],
                 text: "I'll use react-hook-form for the fields."),
            result(512, "t2", "added 1 package in 26s"),
            call(505, "t3", "Write", ["file_path": src + "Login.tsx", "content": "…"], text: "Writing the login page."),
            result(504, "t3", "File created"),
            call(480, "t4", "Edit", ["file_path": src + "App.tsx", "old_string": "…", "new_string": "…"]),
            result(479, "t4", "File updated"),
            call(470, "t5", "Write", ["file_path": src + "Login.test.tsx", "content": "…"], text: "And a test."),
            result(469, "t5", "File created"),
            call(462, "t6", "Bash", ["command": "npm test -- Login", "description": "Run the new test"]),
            result(410, "t6", "Tests  3 passed (3)"),
            say(405, "The login page is in src/Login.tsx, linked from the app's routes. Its three tests pass."),
            prompt(250, "Commit it"),
            call(244, "t7", "Bash", ["command": "git status --short", "description": "See what changed"],
                 thinking: "Three files, all mine. One commit."),
            result(243, "t7", " M src/App.tsx\n?? src/Login.tsx\n?? src/Login.test.tsx"),
            call(236, "t8", "Bash", ["command": "git add -A && git commit -m \"Add a login page\"", "description": "Commit the login page"]),
            result(233, "t8", "[login-page 4e1a9c2] Add a login page"),
            say(230, "Committed as 4e1a9c2 on login-page."),
        ]
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    /// What the collector saw the session do, in Demo.lines' shape.
    static func lines(now: Date = Date()) -> [Data] {
        var out: [(Date, [String: Any])] = []
        let claude = Demo.home + "/.local/share/claude/versions/2.1.3", npm = "/opt/homebrew/bin/npm",
            node = "/opt/homebrew/bin/node", git = "/usr/bin/git", src = cwd + "/src/"
        func exec(_ pid: Int, _ ppid: Int, _ path: String, _ args: String, parent: String, at ago: TimeInterval) {
            out.append((now.addingTimeInterval(-ago), ["kind": "exec", "pid": pid, "ppid": ppid, "name": (path as NSString).lastPathComponent,
                "proc": path, "target": path, "extra": "", "parent": parent, "args": args,
                "pstart": (now.timeIntervalSince1970 - ago).rounded()]))
        }
        func file(_ pid: Int, _ ppid: Int, _ path: String, _ mode: String, _ target: String, at ago: TimeInterval) {
            out.append((now.addingTimeInterval(-ago), ["kind": "file", "pid": pid, "ppid": ppid, "name": (path as NSString).lastPathComponent,
                "proc": path, "target": target, "extra": mode, "parent": ""]))
        }
        func net(_ pid: Int, _ ppid: Int, _ path: String, _ target: String, host: String, at ago: TimeInterval) {
            out.append((now.addingTimeInterval(-ago), ["kind": "net", "pid": pid, "ppid": ppid, "name": (path as NSString).lastPathComponent,
                "proc": path, "target": target, "extra": "TCP", "parent": "", "host": host, "host_src": "dns"]))
        }
        exec(pid, 3306, claude, "claude --session-id \(sessionID)", parent: "/bin/zsh", at: 600)
        for ago in stride(from: 590.0, through: 230, by: 40) { net(pid, 3306, claude, "160.79.104.10:443", host: "api.anthropic.com", at: ago) }
        file(pid, 3306, claude, "r", src + "App.tsx", at: 553)
        // npm install: npm, then node fetching from the registry and writing node_modules.
        exec(7201, pid, npm, "npm install react-hook-form", parent: claude, at: 540)
        exec(7202, 7201, node, "node /opt/homebrew/lib/node_modules/npm/bin/npm-cli.js install react-hook-form", parent: npm, at: 539)
        for (i, ago) in [536.0, 528, 521].enumerated() {
            net(7202, 7201, node, "104.16.\(24 + i).34:443", host: "registry.npmjs.org", at: ago)
        }
        for (i, ago) in stride(from: 525.0, through: 514, by: 2).enumerated() {
            file(7202, 7201, node, "w", cwd + "/node_modules/react-hook-form/dist/file\(i).js", at: ago)
        }
        file(7202, 7201, node, "w", cwd + "/package.json", at: 513)
        file(pid, 3306, claude, "w", src + "Login.tsx", at: 504)
        file(pid, 3306, claude, "w", src + "App.tsx", at: 479)
        file(pid, 3306, claude, "w", src + "Login.test.tsx", at: 469)
        // npm test: vitest in node, reading the sources.
        exec(7210, pid, npm, "npm test -- Login", parent: claude, at: 462)
        exec(7211, 7210, node, "node node_modules/.bin/vitest run Login", parent: npm, at: 460)
        for (i, f) in ["Login.tsx", "Login.test.tsx", "App.tsx"].enumerated() { file(7211, 7210, node, "r", src + f, at: 455 - Double(i) * 4) }
        exec(7220, pid, git, "git status --short", parent: claude, at: 244)
        exec(7221, pid, git, "git add -A", parent: claude, at: 236)
        exec(7222, pid, git, "git commit -m Add a login page", parent: claude, at: 235)
        file(7222, pid, git, "w", cwd + "/.git/index", at: 234)

        let f = DateFormatter(), iso = ISO8601DateFormatter()
        f.dateFormat = "HH:mm:ss"
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        // `ts` too: the timeline places events by it, the clock time alone leaves them out.
        return out.sorted { $0.0 < $1.0 }.compactMap { date, obj in
            var o = obj
            o["time"] = f.string(from: date)
            o["ts"] = iso.string(from: date)
            return (try? JSONSerialization.data(withJSONObject: o)).map { $0 + Data("\n".utf8) }
        }
    }
}
#endif
