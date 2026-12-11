// Hostwatch Voice: speech to text on this Mac. Copyright 2026 everythings-gonna-be-alright.
// SPDX-License-Identifier: GPL-3.0-or-later
import AVFoundation

/// One JSON object a line, whole lines only: the reader takes them apart by line.
enum Out {
    static func send(_ event: String, _ more: [String: Any] = [:]) {
        guard var line = try? JSONSerialization.data(withJSONObject: more.merging(["event": event]) { a, _ in a }, options: [.sortedKeys]) else { return }
        line.append(0x0A)
        FileHandle.standardOutput.write(line)
    }
    static func fail(_ why: String) -> Never { send("failed", ["why": why]); exit(1) }
}

/// The recognizer. Everything on one queue: tinyasr's objects aren't thread-safe.
final class Recognizer {
    static let rate = 16_000.0
    private let queue = DispatchQueue(label: "voice.recognizer", qos: .userInitiated)
    private let session: OpaquePointer
    private var done: [String] = [], open: [String] = []
    private var heard = 0, ended = false

    init?(langs: String) {
        func file(_ name: String) -> Data? { Bundle.main.url(forResource: name, withExtension: nil).flatMap { try? Data(contentsOf: $0, options: .alwaysMapped) } }
        guard let asr = file("speech.tzf"), let vad = file("silero_vad.onnx") else { return nil }
        var why = [CChar](repeating: 0, count: 256)
        let models = asr.withUnsafeBytes { a in
            vad.withUnsafeBytes { v in tinyasr_load(a.bindMemory(to: UInt8.self).baseAddress, a.count, v.bindMemory(to: UInt8.self).baseAddress, v.count, &why, why.count) }
        }
        guard let models else { return nil }
        var cores: Int32 = 1, size = MemoryLayout<Int32>.size
        sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, nil, 0)
        tinyasr_set_threads(models, UInt32(min(max(cores, 1), 4)))
        guard let s = tinyasr_session_new(models, langs, nil, nil, 0, 0) else { return nil }
        session = s                                  // both live until the process ends
    }

    func add(_ samples: [Float]) {
        queue.async { [self] in
            guard !ended else { return }
            heard += samples.count
            read(samples.withUnsafeBufferPointer { tinyasr_session_push(session, $0.baseAddress, $0.count) })
            if Double(heard) / Self.rate > 120 { finish() }
        }
    }

    func stop() { queue.async { self.finish() } }

    private func finish() {
        guard !ended else { return }
        ended = true
        read(tinyasr_session_finish(session))
        Out.send("final", ["text": (done + open).joined(separator: " ")])
        exit(0)
    }

    private func read(_ json: UnsafePointer<CChar>?) {
        guard let json, let events = (try? JSONSerialization.jsonObject(with: Data(String(cString: json).utf8))) as? [[String: Any]], !events.isEmpty else { return }
        func words(_ e: [String: Any], _ key: String) -> [String] {
            (e[key] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        let before = (done, open)
        var turn = false
        for e in events {
            switch e["type"] as? String {
            case "commit": done += words(e, "words"); open = []
            case "replace": done = words(e, "words"); open = []
            case "partial": open = words(e, "open") + words(e, "tail")
            case "eou": turn = (e["p"] as? Double ?? 0) > 0.5
            default: break
            }
        }
        if before != (done, open) { Out.send("text", ["done": done.joined(separator: " "), "open": open.joined(separator: " ")]) }
        if turn, !ended { Out.send("turn") }
    }
}

/// The microphone, as the recognizer wants it.
final class Microphone {
    private let engine = AVAudioEngine()
    private var told = Date.distantPast

    func start(_ body: @escaping ([Float]) -> Void, lost: @escaping () -> Void) -> Bool {
        let input = engine.inputNode, from = input.outputFormat(forBus: 0)
        guard from.sampleRate > 0, from.channelCount > 0,
              let to = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Recognizer.rate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: from, to: to) else { return false }
        input.installTap(onBus: 0, bufferSize: 2_048, format: from) { [weak self] buffer, _ in
            let room = AVAudioFrameCount(Double(buffer.frameLength) * to.sampleRate / from.sampleRate) + 64
            guard let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: room) else { return }
            var given = false
            converter.convert(to: out, error: nil) { _, status in
                status.pointee = given ? .noDataNow : .haveData
                defer { given = true }
                return given ? nil : buffer
            }
            guard out.frameLength > 0, let p = out.floatChannelData?[0] else { return }
            let samples = Array(UnsafeBufferPointer(start: p, count: Int(out.frameLength)))
            self?.level(samples)
            body(samples)
        }
        engine.prepare()
        do { try engine.start() } catch { return false }
        // Headphones plugged in or out stop the engine: end with what was said rather than listen to nothing.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { _ in lost() }
        return true
    }

    private func level(_ s: [Float]) {
        guard Date().timeIntervalSince(told) > 0.08 else { return }
        told = Date()
        let rms = (s.reduce(0) { $0 + $1 * $1 } / Float(s.count)).squareRoot()
        let loud = (20 * log10(max(rms, 1e-6)) + 55) / 45                  // a quiet room is 0, speech close by is 1
        Out.send("level", ["value": (Double(min(max(loud, 0), 1)) * 100).rounded() / 100])
    }
}

signal(SIGPIPE, SIG_DFL)                                                  // Hostwatch is gone: so is this
let arguments = CommandLine.arguments
let langs = arguments.firstIndex(of: "--langs").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? ""
guard let recognizer = Recognizer(langs: langs) else { Out.fail("model") }
let microphone = Microphone()

if arguments.contains("--samples") {
    var rest = Data()
    while let data = try? FileHandle.standardInput.read(upToCount: 6_400), !data.isEmpty {
        rest += data
        let whole = rest.count / 4 * 4
        recognizer.add(rest.prefix(whole).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) })
        rest = Data(rest.dropFirst(whole))
    }
    recognizer.stop()
} else {
    // "stop", or Hostwatch closing its end. Before the question about the microphone: you can take it back.
    Thread.detachNewThread {
        while let line = readLine(), line != "stop" {}
        recognizer.stop()
    }
    AVCaptureDevice.requestAccess(for: .audio) { allowed in
        DispatchQueue.main.async {
            guard allowed else { Out.fail("denied") }
            guard microphone.start(recognizer.add, lost: recognizer.stop) else { Out.fail("microphone") }
            Out.send("listening")
        }
    }
}
RunLoop.main.run()
