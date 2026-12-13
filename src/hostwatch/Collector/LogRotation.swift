import Foundation

/// Keeps the collector's log from growing forever. Past `limit` the log becomes `name.1`, older copies shift to `.2`
/// and `.3`, the oldest is dropped, and a fresh file takes its place. The collector rotates its own log because
/// launchd holds it open as stdout and stderr: rename, then reopen. Copy and truncate would lose lines written between.
enum LogRotation {
    static let limit: UInt64 = 5_000_000
    static let keep = 3

    /// Moves `path` to `path.1` and older copies one along, dropping the oldest. True when the log moved.
    @discardableResult
    static func shift(_ path: String, keep: Int = keep) -> Bool {
        guard FileManager.default.fileExists(atPath: path) else { return false }
        unlink("\(path).\(keep)")
        for n in stride(from: keep - 1, through: 1, by: -1) { _ = rename("\(path).\(n)", "\(path).\(n + 1)") }
        return rename(path, "\(path).1") == 0
    }

    /// Rotates the log stdout points at once it passed `limit`. A log deleted under the collector is recreated:
    /// launchd would otherwise keep writing into a file nobody can open.
    static func rotateStandardOutput(limit: UInt64 = limit, keep: Int = keep) {
        var open = stat()
        guard fstat(1, &open) == 0, open.st_mode & S_IFMT == S_IFREG, let path = path(of: 1) else { return }
        var onDisk = stat()
        let gone = stat(path, &onDisk) != 0 || onDisk.st_ino != open.st_ino
        guard gone || UInt64(open.st_size) > limit else { return }
        if !gone, !shift(path, keep: keep) { return }
        var err = stat()
        let sameStderr = fstat(2, &err) == 0 && err.st_ino == open.st_ino && err.st_dev == open.st_dev
        let fd = Darwin.open(path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        guard fd >= 0 else { return }
        // The app reads this log as you: the new file keeps the old one's owner.
        _ = fchown(fd, open.st_uid, open.st_gid)
        dup2(fd, 1)
        if sameStderr { dup2(fd, 2) }
        close(fd)
    }

    private static func path(of fd: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &buffer) != -1 else { return nil }
        let path = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return path.isEmpty ? nil : path
    }

    /// Text written to a log since `offset`. A log rotated since then is read from its start.
    static func text(of url: URL, since offset: UInt64) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size < offset ? 0 : offset)
        return String(decoding: handle.readDataToEndOfFile(), as: UTF8.self)
    }
}
