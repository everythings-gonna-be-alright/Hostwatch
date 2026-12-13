import Foundation

/// Where a watched program's CPU and memory go, in plain words: the collector samples its threads' stacks
/// (`sample`) and reads its memory map (`vmmap --summary`) once while it records. The innermost frame of each busy
/// stack sample names a library, a library names a kind of work ("running JavaScript", "drawing its windows"), and
/// memory regions name what holds the memory ("graphics buffers", "its working data").
struct ProcessCost: Codable, Equatable, Sendable {
    struct Share: Codable, Equatable, Sendable, Identifiable {
        var title: String
        var why: String
        /// CPU: the share of busy samples, 0…1. Memory: bytes.
        var value: Double
        var id: String { title }
    }

    var cpu: [Share] = []
    /// How much of the time its threads were working rather than waiting, 0…1.
    var busy: Double = 0
    var memory: [Share] = []
    /// The processes looked inside, by name.
    var looked: [String] = []
    /// The ones macOS wouldn't let it look inside.
    var refused: [String] = []

    var isEmpty: Bool { cpu.isEmpty && memory.isEmpty }
    var memoryTotal: Double { memory.map(\.value).reduce(0, +) }

    // MARK: CPU, from `sample`

    /// "Sort by top of stack" lines: the innermost frame and how many samples ended there.
    static func leaves(fromSample text: String) -> [(symbol: String, library: String, count: Int)] {
        guard let start = text.range(of: "Sort by top of stack") else { return [] }
        var out: [(String, String, Int)] = []
        for line in text[start.upperBound...].split(separator: "\n").dropFirst() {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { break }
            guard let m = line.firstMatch(of: /^\s+(.+?)\s+\(in (.+?)\)\s+(\d+)\s*$/), let n = Int(m.3) else { continue }
            out.append((String(m.1), String(m.2), n))
        }
        return out
    }

    /// Waiting in the kernel for a message, a timer, a lock or work: a thread that is not using the CPU.
    static let waiting: Set<String> = [
        "mach_msg2_trap", "mach_msg_trap", "mach_msg_overwrite", "__workq_kernreturn", "__psynch_cvwait", "__psynch_mutexwait",
        "__psynch_rw_rdlock", "__psynch_rw_wrlock", "kevent", "kevent64", "kevent_id", "kevent_qos", "__select", "__pselect",
        "__semwait_signal", "semaphore_wait_trap", "semaphore_timedwait_trap", "__ulock_wait", "__ulock_wait2", "poll",
        "__sigsuspend", "__wait4", "__wait4_nocancel", "read", "__read_nocancel", "recvfrom", "__recvfrom", "recvmsg",
        "__recvmsg", "accept", "__accept", "__sleep", "nanosleep", "__nanosleep", "mach_wait_until", "__disable_threadsignal",
        "__open_nocancel", "thread_suspend", "__semwait_signal_nocancel", "___lldb_unnamed_symbol",
    ]

    /// A kind of work by library: the first rule whose name is part of the library's wins.
    static let work: [(match: [String], title: String, why: String)] = [
        (["JavaScriptCore"], "Running JavaScript", "web pages or scripts it runs"),
        (["Chromium Framework", "Chrome Framework", "Electron Framework", "libcef"], "Its browser engine", "Chromium: pages, scripts and its own work"),
        (["Metal", "AGX", "IOGPU", "GPUSupport", "libGPU", "AppleMetal"], "The graphics chip", "sending drawing work to the GPU"),
        (["QuartzCore"], "Animating its interface", "Core Animation layers and transitions"),
        (["CoreGraphics", "CoreText", "AppKit", "SwiftUI", "AttributeGraph", "UIKitCore", "libFontParser", "HIToolbox", "CoreUI"],
         "Drawing its windows and text", "laying out and painting what you see"),
        (["libsqlite3"], "Database work", "reading and writing SQLite databases"),
        (["libz.", "libcompression", "AppleArchive", "liblzma", "libbz2", "libbrotli", "libzstd"], "Compressing data", "packing or unpacking data"),
        (["boringssl", "corecrypto", "Security", "libcommonCrypto", "CryptoKit"], "Encryption", "secure connections, signatures and keychain"),
        (["CFNetwork", "libnetwork", "Network.framework", "libusrtcp", "nghttp"], "Network traffic", "sending and receiving data"),
        (["ImageIO", "CoreImage", "vImage", "libjpeg", "libpng", "AppleJPEG", "libwebp"], "Images", "decoding or processing pictures"),
        (["CoreMedia", "VideoToolbox", "AVF", "AudioToolbox", "CoreAudio", "MediaToolbox", "libAudio", "CoreVideo"],
         "Audio and video", "playing, recording or converting media"),
        (["libsystem_malloc"], "Managing memory", "asking for and giving back memory"),
        (["libsystem_platform", "libsystem_c", "libsystem_m"], "Copying and comparing data", "moving bytes around"),
        (["libpython", "Python", "node", "libnode", "libruby", "libperl", "libjvm", "libv8"], "A script interpreter", "running Python, Node, Ruby or Java code"),
        (["libsystem_kernel"], "System calls", "files, memory and other work the system does for it"),
        (["libobjc", "libswiftCore", "CoreFoundation", "Foundation", "libdispatch", "libsystem_pthread", "dyld", "libc++"],
         "System libraries", "the plumbing every Mac program runs on"),
    ]

    static func work(for library: String) -> (title: String, why: String) {
        for rule in work where rule.match.contains(where: { library.contains($0) }) { return (rule.title, rule.why) }
        return ("Its own code", library)
    }

    /// Busy samples by kind of work, and busy over all, from several `sample` reports (one per process).
    static func cpu(fromSamples reports: [String]) -> (shares: [Share], busy: Double) {
        var by: [String: (why: Set<String>, count: Int)] = [:]
        var busy = 0, all = 0
        for text in reports {
            for leaf in leaves(fromSample: text) {
                all += leaf.count
                if waiting.contains(leaf.symbol) || leaf.symbol.hasPrefix("__psynch") { continue }
                busy += leaf.count
                let w = work(for: leaf.library)
                by[w.title, default: ([], 0)].count += leaf.count
                by[w.title]?.why.insert(w.why)
            }
        }
        guard busy > 0 else { return ([], 0) }
        let shares = by.map { Share(title: $0.key, why: $0.value.why.sorted().prefix(2).joined(separator: ", "),
                                    value: Double($0.value.count) / Double(busy)) }
        return (top(shares, other: "Other work"), Double(busy) / Double(max(all, 1)))
    }

    // MARK: Memory, from `vmmap --summary`

    /// Region types and the memory they hold (dirty plus swapped or compressed: what counts against the Mac).
    static func regions(fromVmmap text: String) -> [(type: String, bytes: Double)] {
        var out: [(String, Double)] = []
        var inTable = false
        for line in text.split(separator: "\n") {
            if line.hasPrefix("REGION TYPE") { inTable = true; continue }
            guard inTable else { continue }
            if line.hasPrefix("TOTAL") { break }
            if line.hasPrefix("=") { continue }
            guard let m = line.firstMatch(of: /^(.+?)\s{2,}(\S+)\s+(\S+)\s+(\S+)\s+(\S+)/),
                  let dirty = bytes(String(m.4)), let swapped = bytes(String(m.5)) else { continue }
            out.append((String(m.1).trimmingCharacters(in: .whitespaces), dirty + swapped))
        }
        return out
    }

    /// "264.0M", "848K", "1.6G", "72" (bytes).
    static func bytes(_ s: String) -> Double? {
        let unit: Double
        var number = s
        switch s.last {
        case "K": unit = 1024; number.removeLast()
        case "M": unit = 1024 * 1024; number.removeLast()
        case "G": unit = 1024 * 1024 * 1024; number.removeLast()
        default: unit = 1
        }
        return Double(number).map { $0 * unit }
    }

    static let holders: [(match: [String], title: String, why: String)] = [
        (["JS ", "WebKit", "JavaScriptCore"], "JavaScript and web content", "pages, scripts and their data"),
        (["IOSurface", "IOAccelerator", "graphics", "IOKit", "CoreAnimation"], "Graphics", "windows, layers and buffers for the GPU"),
        (["CG Image", "CoreUI Image", "Image IO", "QuickLook", "CoreImage", "ImageIO"], "Images", "decoded pictures and icons"),
        (["Malloc", "MALLOC", "OS Alloc Once"], "Its working data", "everything it keeps while it runs"),
        (["VM_ALLOCATE", "Memory Tag", "App-Specific", "PartitionAlloc"], "Its own memory manager", "blocks it manages itself, as browsers do"),
        (["__", "Dyld", "dyld", "shlib", "Kernel Alloc Once"], "Program code and libraries", "its code and the system's"),
        (["mapped file"], "Files in memory", "files it keeps mapped"),
        (["Stack"], "Thread stacks", "one per thread"),
        (["shared memory"], "Shared memory", "shared with other processes"),
    ]

    /// Memory by what holds it, biggest first, from several `vmmap --summary` reports.
    static func memory(fromVmmap reports: [String]) -> [Share] {
        var by: [String: (why: String, bytes: Double)] = [:]
        for text in reports {
            for r in regions(fromVmmap: text) where !r.type.contains("reserved") && !r.type.hasPrefix("Guard") && r.bytes > 0 {
                let h = holders.first { $0.match.contains(where: r.type.contains) }
                let title = h?.title ?? "Other"
                by[title, default: (h?.why ?? "smaller kinds of memory", 0)].bytes += r.bytes
            }
        }
        let shares = by.filter { $0.value.bytes >= 1024 * 1024 }.map { Share(title: $0.key, why: $0.value.why, value: $0.value.bytes) }
        return top(shares, other: "Other")
    }

    /// The five biggest, the rest folded into one.
    static func top(_ shares: [Share], other: String, keep: Int = 5) -> [Share] {
        let sorted = shares.sorted { $0.value > $1.value }
        guard sorted.count > keep + 1 else { return sorted }
        let rest = sorted.dropFirst(keep).map(\.value).reduce(0, +)
        return Array(sorted.prefix(keep)) + [Share(title: other, why: "smaller kinds", value: rest)]
    }

    // MARK: In words

    /// "Most of its CPU went to running JavaScript (52%) and drawing its windows and text (21%)."
    var cpuSentence: String? {
        let main = cpu.filter { $0.value >= 0.1 && $0.title != "Other work" }.prefix(2)
        guard let first = main.first else { return nil }
        let parts = main.map { "\($0.title.lowercased()) (\(Int(($0.value * 100).rounded()))%)" }
        return (first.value >= 0.5 ? "Most of its CPU went to " : "Its CPU went mostly to ") + parts.joined(separator: " and ") + "."
    }

    /// "Its memory is mostly its working data (1.2 GB) and graphics (300 MB)."
    var memorySentence: String? {
        let main = memory.filter { $0.title != "Other" }.prefix(2)
        guard !main.isEmpty else { return nil }
        let parts = main.map { "\($0.title.lowercased()) (\(ProcessMap.bytes($0.value)))" }
        return "Its memory is mostly " + parts.joined(separator: " and ") + "."
    }
}
