import Darwin
import Foundation
import Security

// What protection checks before it pauses a process: which processes are never paused, which binaries are genuinely
// signed, and the watchdog that resumes a paused process if Hostwatch dies.

/// What the kernel says about a live process right now.
struct ProcessFacts: Equatable {
    var uid: uid_t
    var path: String

    static func live(_ pid: Int32) -> ProcessFacts? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let n = proc_pidpath(pid, &buf, UInt32(buf.count))
        return ProcessFacts(uid: info.pbi_uid, path: n > 0 ? String(cBuffer: buf) : "")
    }
}

enum ProcessSafety {
    /// A paused process is never kept stopped longer than its deadline plus this, whatever happens to the app.
    static let watchdogGrace: TimeInterval = 5

    /// Processes that are never paused: the system UI, terminals and editors you type into,
    /// and Hostwatch itself.
    static func isProtected(_ path: String, isGenuine: (String) -> Bool = isGenuinelySigned) -> Bool {
        path.isEmpty
            || path.hasPrefix("/System/Library/CoreServices/") || path.hasPrefix("/System/Applications/")
            || path == "/sbin/launchd" || StoryEngine.isOwn(path)
            || (path.contains(".app/Contents/MacOS/") && SignatureBuilder.shellHosts.contains { path.contains($0) }
                && !SignatureBuilder.isLolbin(path) && isGenuine(path))       // an Apple shell copied into a bundle is genuine
    }

    /// Signed by Apple, or for distribution (Developer ID, Mac App Store), and unmodified. A name in the path is
    /// something any program can choose (`~/x/JetBrains.app/Contents/MacOS/x`); a genuine signature is not. Your
    /// account is an administrator, so /Applications itself is writable without a prompt: the location proves nothing.
    static func isGenuinelySigned(_ path: String) -> Bool {
        let stamp = FileStamp(path)
        genuineLock.lock()
        if let hit = genuineCache[path], hit.stamp == stamp { genuineLock.unlock(); return hit.genuine }
        genuineLock.unlock()
        var code: SecStaticCode?, requirement: SecRequirement?
        let genuine = SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess
            && SecRequirementCreateWithString(distributionRequirement as CFString, [], &requirement) == errSecSuccess
            && code.map { SecStaticCodeCheckValidity($0, SecCSFlags(rawValue: kSecCSDoNotValidateResources), requirement) }
                == errSecSuccess
        genuineLock.lock(); genuineCache[path] = (stamp, genuine); genuineLock.unlock()
        return genuine
    }

    /// Apple's own code, a Mac App Store app, or a Developer ID application (Apple's published certificate markers).
    static let distributionRequirement = "anchor apple or anchor apple generic and (certificate leaf[field.1.2.840.113635.100.6.1.9] "
        + "or certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13])"
    nonisolated(unsafe) private static var genuineCache: [String: (stamp: FileStamp, genuine: Bool)] = [:]   // under `genuineLock`
    private static let genuineLock = NSLock()

    /// A detached `sh` that resumes the process after `delay`, so it can't stay frozen if
    /// Hostwatch dies. SIGCONT to a running (or reused) pid does nothing.
    static func watchdog(pid: Int32, after delay: TimeInterval) -> Process? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep \(Int(delay.rounded(.up))); kill -CONT \(pid) 2>/dev/null"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        return p
    }
}
