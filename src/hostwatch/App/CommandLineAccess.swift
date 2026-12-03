import Darwin
import Foundation
import LocalAuthentication

/// The command-line modes that print or send what Hostwatch keeps sealed (history, patterns, stories) ask you first,
/// with Touch ID or your password. The binary opens the data with the key, and any program running as you can start
/// it: without this, `Hostwatch --export-history` reads the whole history for that program, which is exactly what the
/// encryption is there to stop. The MCP server has its own gate (a token). Each use is logged.
enum CommandLineAccess {
    static func logFile(in directory: URL = AppPaths.support) -> URL { directory.appendingPathComponent("cli-access.log") }

    /// Returns when you allowed it; otherwise says why on stderr and exits.
    static func requireYou(_ mode: String, purpose: String) {
        guard !Vault.isTestProcess else { return }
        let allowed = askYou("Hostwatch \(mode) wants to \(purpose).")
        log(mode, allowed: allowed)
        guard allowed else {
            FileHandle.standardError.write(Data("Hostwatch: \(mode) needs your permission (Touch ID or your password).\n".utf8))
            exit(1)
        }
    }

    private static func askYou(_ reason: String) -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var ok = false               // set in the callback, read after done.wait(): the wait orders it
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, _ in
            ok = success
            done.signal()
        }
        done.wait()
        return ok
    }

    /// "time allowed|refused mode program" (the program that started this run).
    private static func log(_ mode: String, allowed: Bool) {
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let n = proc_pidpath(getppid(), &buf, UInt32(buf.count))
        let parent = n > 0 ? String(cBuffer: buf) : "pid \(getppid())"
        let line = "\(Date().ISO8601Format()) \(allowed ? "allowed" : "refused") \(mode) \(parent)"
        Vault.shared.appendLine(Data(line.utf8), to: logFile())
    }
}
