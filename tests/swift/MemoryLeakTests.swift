import Foundation
import Testing
import SwiftUI
import AppKit
@testable import Hostwatch

/// The collector runs for days as root: its caches must stay bounded by what they hold, never grow with traffic.
@Suite(.serialized) struct CollectorMemory {
    /// Rewriting keys already present (a PID's next connection, the next DNS answer for an IP) must not grow
    /// the map's bookkeeping. This grew by one entry per write: 300 MB → 2 GB over a few days.
    @Test func rewritingTheSameKeysStaysBounded() {
        var map = BoundedMap<String, Int>(limit: 8192)
        for i in 0..<1_000_000 { map["10.0.0.\(i % 200)"] = i }
        #expect(map.count == 200)
        #expect(map.storage <= 2 * 1024 + 1)
        #expect(map["10.0.0.7"] == 999_807)
    }

    @Test func stillForgetsTheOldestPastItsLimit() {
        var map = BoundedMap<Int, Int>(limit: 100)
        for round in 0..<50 { for k in 0..<90 { map[k] = round } }      // compacts many times
        for k in 1000..<1020 { map[k] = 1 }                               // 110 keys: the 10 written longest ago go
        #expect(map.count == 100)
        #expect(map[0] == nil && map[9] == nil && map[10] == 49 && map[1019] == 1)
        #expect(map.storage <= 2 * 1024 + 1)
    }

    /// A long stretch of collector-like churn (connections from the same programs, repeated DNS answers, file opens)
    /// through the collector's caches.
    @Test func collectorCachesDoNotLeakUnderChurn() {
        var netPids = BoundedMap<Int, TimeInterval>(limit: 8192)
        var dnsNames = BoundedMap<String, String>(limit: 50_000)
        var dnsByName = BoundedMap<String, ([String], TimeInterval)>(limit: 5000)
        let opens = RecentSet<PidKey>(ttl: 120, limit: 50_000)
        func churn(_ n: Int, from start: Int) {
            for i in start..<(start + n) {
                let pid = 400 + i % 300
                netPids[pid] = Double(i)
                let ip = "142.250.\(i % 50).\(i % 251)"
                dnsNames[ip] = "host\(i % 700).example.com"
                dnsByName["host\(i % 700).example.com"] = ([ip], Double(i))
                _ = opens.seen(PidKey(pid: pid, text: "/Users/alex/Library/Caches/app/file\(i % 5000)"), now: Double(i))
            }
        }
        churn(1_100_000, from: 0)
        // The caches' own bookkeeping, not the process's footprint (other tests run alongside): with the leak these
        // held one entry per write, 1.1 million each.
        #expect(netPids.storage <= 2 * 1024 + 1 && dnsNames.storage <= 2 * 12_550 + 1)
        #expect(dnsByName.storage <= 2 * 1024 + 1)
    }
}

/// Foundation hands out autoreleased objects for every parsed line; the collector's loops never run a run loop,
/// so only an explicit pool per line returns that memory.
@Suite(.serialized) struct CollectorLineLoops {
    /// A file-open event as eslogger writes it (trimmed, same shape and size class).
    static func esloggerLine(_ i: Int) -> Data {
        let process: [String: Any] = [
            "audit_token": ["pid": 400 + i % 300, "euid": 501, "ruid": 501, "pidversion": i],
            "ppid": 1, "original_ppid": 1, "group_id": 400, "session_id": 400, "is_platform_binary": false,
            "executable": ["path": "/Applications/Some App.app/Contents/MacOS/Some App \(i % 50)", "path_truncated": false,
                           "stat": ["st_size": 123_456, "st_mode": 33261, "st_ino": 9_876_543 + i]],
            "signing_id": "com.example.someapp", "team_id": "ABCDE12345", "cdhash": String(repeating: "ab", count: 20),
            "start_time": "2026-11-05T21:00:00.000000Z",
        ]
        let event: [String: Any] = ["open": ["fflag": 1, "file": ["path": "/Users/alex/Library/Caches/com.example/file\(i).db",
                                                                  "path_truncated": false]]]
        let raw: [String: Any] = ["process": process, "event": event, "event_type": 10, "version": 8, "seq_num": i,
                                  "time": "2026-11-05T21:00:00.123456789Z", "mach_time": 123_456_789 + i]
        var data = try! JSONSerialization.data(withJSONObject: raw)
        data.append(0x0A)
        return data
    }

    /// Feeds `count` lines through a pipe to a LineReader on a thread with no run loop (like the collector's) and
    /// returns how much this process's footprint grew while it parsed them like the collector does.
    func growth(lines count: Int, pooled: Bool) throws -> Int64 {
        var fds: [Int32] = [-1, -1]
        #expect(pipe(&fds) == 0)
        let (readEnd, writeEnd) = (fds[0], fds[1])          // constants for the two threads
        let writer = Thread {
            for i in 0..<count { let d = Self.esloggerLine(i); d.withUnsafeBytes { _ = write(writeEnd, $0.baseAddress, d.count) } }
            close(writeEnd)
        }
        let done = DispatchSemaphore(value: 0)
        let grown = WrittenOnce<Int64>()                   // set by the reader, read after done.wait()
        let before = MemoryFootprint.current()
        Thread.detachNewThread {
            let reader = LineReader(fd: readEnd)
            func handle(_ line: Data) {
                guard let raw = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return }
                let process = raw["process"] as? [String: Any] ?? [:]
                let exe = (process["executable"] as? [String: Any])?["path"] as? String ?? ""
                _ = (exe as NSString).lastPathComponent
            }
            if pooled {
                reader.forEach { handle($0); return true }
            } else {
                while let line = reader.next() { handle(line) }
            }
            grown.value = Int64(MemoryFootprint.current()) - Int64(before)
            close(readEnd)
            done.signal()
        }
        writer.start()
        done.wait()
        return grown.value ?? 0
    }

    @Test func eachLineDrainsItsAutoreleasePool() throws {
        // The measurement can see the leak: without pools these lines keep hundreds of MB (365 MB measured).
        let leaked = try growth(lines: 60_000, pooled: false)
        #expect(leaked > 100_000_000, "without pools only \(leaked / 1_000_000) MB: the test can't see a leak")
        let grown = try growth(lines: 60_000, pooled: true)
        #expect(grown < 30_000_000, "parsing 60,000 lines kept \(grown / 1_000_000) MB")
    }
}

/// The line reader under the collector's busiest stream: its buffer must stay the size of the unread part.
@Suite(.serialized) struct LineReaderMemory {
    @Test func readingHundredsOfMegabytesKeepsNoneOfThem() throws {
        var fds: [Int32] = [-1, -1]
        #expect(pipe(&fds) == 0)
        let (readEnd, writeEnd) = (fds[0], fds[1])
        let line = Data((String(repeating: "x", count: 1999) + "\n").utf8)
        let block = Data((0..<64).map { _ in line }.joined())            // 128 KB of whole lines
        let writer = Thread {
            for _ in 0..<2400 { block.withUnsafeBytes { _ = write(writeEnd, $0.baseAddress, block.count) } }   // 300 MB
            close(writeEnd)
        }
        let reader = LineReader(fd: readEnd)
        var count = 0
        var most = 0
        writer.start()
        reader.forEach { _ in count += 1; most = max(most, reader.retainedBytes); return true }
        close(readEnd)
        #expect(count == 2400 * 64)
        // The storage, not the process's footprint (other tests run alongside): the bug kept all 300 MB here.
        #expect(most < 2_000_000, "the reader's buffer held \(most / 1_000_000) MB")
    }
}

/// Running Now's table keeps its rows' state as long as it lives, and with it whatever their closures captured. Those
/// captured the view, which held the whole history: every row made after an event arrived kept its own copy of all of
/// them (0.30.0 reached 4 GB within the hour). Views are not part of the performance budget, so this test hosts one.
@MainActor @Suite(.serialized) struct RunningNowMemory {
    func info(_ pid: Int) -> RunningProcessInfo {
        RunningProcessInfo(pid: pid, ppid: 1, start: 1_800_000_000, uid: 501, user: "alex", name: "proc\(pid)", path: "/usr/bin/proc\(pid)",
                           args: "proc\(pid) --serve", cpu: Double(pid % 30), cpuTime: 1, mem: 1_000_000, threads: 4)
    }

    static let net = ActivityEvent(kind: .net, time: "10:00:00", pid: 9999, ppid: 1, name: "node", proc: "/opt/homebrew/bin/node",
                                   target: "registry.npmjs.org:443", extra: "TCP", parent: "")
    /// One block of events with shared strings, so freeing it gives its memory back (a footprint can't tell a leak from
    /// the allocator keeping the pages of many small freed strings), and a few launches of listed processes.
    func history(_ n: Int) -> [ActivityEvent] {
        var h = Array(repeating: Self.net, count: n)
        for i in 0..<20 { h[i * 50] = ActivityEvent(kind: .exec, time: "10:00:00", pid: i, ppid: 1, name: "proc\(i)", proc: "/usr/bin/proc\(i)",
                                                    target: "/usr/bin/proc\(i)", extra: "", parent: "") }
        return h
    }

    @Test func rowsKeepNoCopyOfTheHistory() throws {
        let running = RunningProcesses()
        running.showing = true
        defer { running.showing = false }
        running.receive((0..<300).map(info))
        let signatures = SignatureStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("running-mem-\(UUID().uuidString)"))
        let actions = HUDActions(openFullScreen: {}, openExclusions: {}, toggleCollector: {}, quit: {}, askAI: { _ in })
        func view(_ events: [ActivityEvent]) -> some View {
            RunningProcessesView(running: running, signatures: signatures, search: "", launches: LaunchIndex(events, pids: Set(running.rows.map(\.pid))),
                                 showSpawn: { _ in }, actions: actions).frame(width: 1200, height: 900)
        }
        let host = NSHostingView(rootView: AnyView(view(history(60_000))))
        host.frame = NSRect(x: 0, y: 0, width: 1200, height: 900)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        func settle() { host.layoutSubtreeIfNeeded(); host.display(); RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        settle()
        let before = ResourceCost.sample().footprint
        // Each new history is a new array, as when events arrive; the list refreshes with it.
        for _ in 1...12 {
            host.rootView = AnyView(view(history(60_000)))
            running.receive((0..<300).map(info))
            settle()
        }
        let grew = ResourceCost.sample().footprint - before
        // With the leak this grew 58 MB, without it 1 MB: kept copies of the history, not noise.
        #expect(grew < 20_000_000, "Running Now grew \(grew / 1_000_000) MB over 12 histories: its rows keep copies of them")
        window.contentView = nil
    }
}

/// Claude Code transcripts run to hundreds of megabytes. JSONSerialization's strings are autoreleased: parsed with no
/// pool of their own, every one lived until the whole scan ended (about a gigabyte at launch for 558 sessions).
@Suite(.serialized) struct TranscriptMemory {
    /// About `megabytes` of transcript lines as Claude Code writes them: replies with text and token counts.
    static func transcript(megabytes: Int) -> Data {
        let text = String(repeating: "word ", count: 120)
        var out = Data()
        var i = 0
        while out.count < megabytes * 1_048_576 {
            let line = #"{"type":"assistant","uuid":"u\#(i)","timestamp":"2026-12-14T10:00:00.000Z","isSidechain":false,"#
                + #""message":{"id":"m\#(i)","role":"assistant","content":[{"type":"text","text":"\#(text)"}],"#
                + #""usage":{"input_tokens":12,"output_tokens":34}}}"# + "\n"
            out.append(Data(line.utf8))
            i += 1
        }
        return out
    }

    @Test func aLongTraceDrainsAsItGoes() {
        let data = Self.transcript(megabytes: 16)
        let (cost, entries) = ResourceCost.measure { AgentTranscript.parse(data) }
        #expect(!entries.isEmpty)
        // Unpooled this peaked at 792 MB, pooled at 51.
        #expect(cost.peak < 120_000_000, "parsing 16 MB of transcript peaked \(cost.peak / 1_000_000) MB: its strings waited for one pool")
    }

    @Test func scanningManySessionsDrainsPerFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("transcripts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        // Each one a megabyte: its first 64 KB and last 256 KB are read, as at launch.
        // Claude Code notes the latest prompt and title as it goes: those are the lines the scan parses.
        var one = Data()
        let prompt = String(repeating: "please check the build ", count: 20)
        while one.count < 1_048_576 {
            one.append(Data((#"{"type":"last-prompt","lastPrompt":"\#(prompt)","sessionId":"s"}"# + "\n").utf8))
            one.append(Data((#"{"type":"ai-title","aiTitle":"Fix the build","sessionId":"s"}"# + "\n").utf8))
        }
        let paths = (0..<120).map { dir.appendingPathComponent("s\($0).jsonl").path }
        for p in paths { FileManager.default.createFile(atPath: p, contents: one) }
        let (cost, found) = ResourceCost.measure { paths.compactMap { AgentSessions.facts(inTranscript: $0) }.count }
        // Unpooled this peaked at 597 MB, pooled at 8.
        #expect(cost.peak < 60_000_000, "scanning 120 transcripts peaked \(cost.peak / 1_000_000) MB: their strings waited for one pool")
    }
}
