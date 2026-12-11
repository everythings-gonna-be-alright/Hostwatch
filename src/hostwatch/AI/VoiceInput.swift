import Foundation

/// What Hostwatch Voice writes, a line at a time (voice/README.md).
enum VoiceEvent: Equatable, Sendable {
    case listening, turn
    case level(Double)
    case text(String)
    case final(String)
    case failed(String)

    static let most = 2_000

    init?(_ line: String) {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], let event = o["event"] as? String else { return nil }
        func words(_ key: String) -> String { AssistantTools.plain(o[key] as? String ?? "", Self.most) }
        switch event {
        case "listening": self = .listening
        case "turn": self = .turn
        case "level": self = .level(min(max((o["value"] as? NSNumber)?.doubleValue ?? 0, 0), 1))
        case "text": self = .text([words("done"), words("open")].filter { !$0.isEmpty }.joined(separator: " "))
        case "final": self = .final(words("text"))
        case "failed": self = .failed(words("why"))
        default: return nil
        }
    }
}

/// The running helper, as the assistant holds it.
struct VoiceHelper: Sendable {
    /// Finish with what was said.
    var stop: @Sendable () -> Void
    /// Forget it.
    var kill: @Sendable () -> Void
}

/// Speaking to the assistant: the words land in the question field while you talk, and go when you finish. Hostwatch
/// itself never touches the microphone. A program of its own does (Hostwatch Voice), which can't reach the network.
/// source: docs/adr/0038-voice.md
@MainActor final class VoiceInput: ObservableObject {
    enum State: Equatable { case off, starting, listening, finishing }

    @Published private(set) var state = State.off
    /// How loud it is, 0 to 1.
    @Published private(set) var level = 0.0
    @Published private(set) var problem: String?
    /// macOS said no to the microphone: the way out is System Settings.
    @Published private(set) var denied = false

    /// This build has the helper.
    var available = VoiceInput.helper() != nil
    var launch: (@escaping @Sendable (String) -> Void, @escaping @Sendable () -> Void) -> VoiceHelper? = { VoiceInput.start(line: $0, ended: $1) }
    /// The words so far, then all of them. `send`: you finished speaking, so they go.
    var heard: (String) -> Void = { _ in }
    var finished: (_ text: String, _ send: Bool) -> Void = { _, _ in }
    /// Silence after a finished sentence before it goes: long enough to add another.
    var pause: Duration = .milliseconds(1_200)

    private var running: VoiceHelper?
    /// Lines of a helper that was let go are nobody's.
    private var run = 0
    private var send = false
    private var waiting: Task<Void, Never>?

    var on: Bool { state != .off }

    func start() {
        guard available, state == .off else { return }
        run += 1
        let mine = run
        (problem, denied, send, level, state) = (nil, false, false, 0, .starting)
        // The main queue keeps the lines in order.
        running = launch({ [weak self] line in
            guard let event = VoiceEvent(line) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.take(event, mine) } }
        }, { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.ended(mine) } }
        })
        if running == nil { fail("Hostwatch Voice didn't start.") }
    }

    /// Enough said: the words stay in the field, yours to change and send.
    func stop() {
        guard state == .starting || state == .listening else { return }
        waiting?.cancel()
        state = .finishing
        running?.stop()
    }

    func cancel() {
        guard on else { return }
        running?.kill()
        off()
    }

    func dismiss() { (problem, denied) = (nil, false) }

    private func take(_ event: VoiceEvent, _ from: Int) {
        guard from == run, on else { return }
        switch event {
        case .listening: if state == .starting { state = .listening }
        case .level(let v): level = v
        case .text(let words):
            waiting?.cancel()
            heard(words)
        case .turn:
            waiting?.cancel()
            waiting = Task { [weak self, pause] in
                try? await Task.sleep(for: pause)
                guard !Task.isCancelled, let self, self.state == .listening else { return }
                self.send = true
                self.stop()
            }
        case .final(let words):
            let go = send
            off()
            finished(words, go && !words.isEmpty)
        case .failed(let why):
            denied = why == "denied"
            fail(denied ? "macOS doesn't let Hostwatch Voice use the microphone."
                 : why == "microphone" ? "No microphone was found." : "Hostwatch Voice couldn't start listening.")
        }
    }

    private func ended(_ from: Int) {
        guard from == run, on else { return }
        fail("Hostwatch Voice stopped.")
    }

    private func fail(_ why: String) { off(); problem = why }

    private func off() {
        waiting?.cancel()
        (running, waiting, level, state) = (nil, nil, 0, .off)
        run += 1
    }
}

// MARK: - The helper

extension VoiceInput {
    nonisolated static let languages = "en,uk,ru"

    nonisolated static func helper(in app: URL = AppPaths.outerApp) -> String? {
        let path = app.appendingPathComponent("Contents/Library/Helpers/Hostwatch Voice.app/Contents/MacOS/Hostwatch Voice").path
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    nonisolated static func start(line: @escaping @Sendable (String) -> Void, ended: @escaping @Sendable () -> Void) -> VoiceHelper? {
        guard let path = helper(), let p = try? Spawned.start(path, ["--langs", languages], stdin: .pipe, ownPrivacy: true),
              let out = p.stdout, let input = p.stdin else { return nil }
        _ = fcntl(input, F_SETNOSIGPIPE, 1)                  // it may be gone before it is told to stop
        // One queue for the pipe and the pid: neither is used after it was given back.
        let life = DispatchQueue(label: "hostwatch.voice")
        nonisolated(unsafe) var alive = true                 // only touched on `life`
        Thread.detachNewThread {
            var rest = Data(), buffer = [UInt8](repeating: 0, count: 4_096)
            while true {
                let n = read(out, &buffer, buffer.count)
                if n < 0, errno == EINTR { continue }
                guard n > 0, rest.count < 1 << 20 else { break }
                rest += buffer[..<n]
                while let end = rest.firstIndex(of: 0x0A) {
                    line(String(decoding: rest[rest.startIndex..<end], as: UTF8.self))
                    rest = Data(rest[rest.index(after: end)...])
                }
            }
            life.sync { alive = false; p.terminate(); p.wait() }
            ended()
        }
        return VoiceHelper(stop: { life.async { if alive { _ = "stop\n".withCString { write(input, $0, 5) } } } },
                           kill: { life.async { if alive { p.terminate() } } })
    }
}
