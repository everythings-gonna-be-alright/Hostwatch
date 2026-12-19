import Darwin
import Foundation
@preconcurrency import Security        // SecRequirement and friends are immutable once made; Security predates Sendable
import SystemConfiguration

// MARK: - Processes (libproc)

enum ProcessList {
    static func allPids() -> [Int] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return pids.prefix(max(0, Int(n))).filter { $0 > 0 }.map(Int.init)
    }

    static func path(_ pid: Int) -> String {
        var buf = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid_t(pid), &buf, UInt32(buf.count)) > 0 ? String(cBuffer: buf) : ""
    }

    private static func bsdInfo(_ pid: Int) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid_t(pid), PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
    }

    static func parent(_ pid: Int) -> Int { bsdInfo(pid).map { Int($0.pbi_ppid) } ?? 0 }

    /// When the process started (wall clock, seconds since 1970, 0.01 s precision): with the pid, one
    /// exact process even when a pid is reused. Tests set `startLookup` to keep output deterministic.
    nonisolated(unsafe) static var startLookup: (Int) -> Double? = realStart   // test seam, set once before any collector work
    static func realStart(_ pid: Int) -> Double? {
        bsdInfo(pid).map { (Double($0.pbi_start_tvsec) * 100 + Double($0.pbi_start_tvusec) / 10_000).rounded() / 100 }
    }
    static func start(_ pid: Int) -> Double? { startLookup(pid) }
    static func uid(_ pid: Int) -> uid_t? { bsdInfo(pid)?.pbi_uid }
}

// MARK: - Child processes

/// A helper program started with posix_spawn: its own session (eslogger ignores its own process
/// group, which would otherwise hide the Terminal it was started from), and no inherited files
/// besides the standard ones, so client sockets never leak into helpers.
struct Spawned {
    let pid: pid_t
    let stdout: Int32?          // read end, when captured
    let stdin: Int32?           // write end, when a pipe (kept open: see nettop)

    enum Input { case null, pipe }
    /// `log` sends each line to the collector's log with a timestamp, after `prefix`.
    enum Output { case capture, null, inherit, log(_ prefix: String) }

    static func start(_ path: String, _ args: [String], stdin: Input = .null, stdout: Output = .capture,
                      stderr: Output = .null, ownPrivacy: Bool = false) throws -> Spawned {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        // Default signal handling: the collector ignores SIGTERM/SIGINT (it handles them itself), and an ignored
        // signal is inherited, so without this a helper could never be stopped with terminate().
        var all = sigset_t(), none = sigset_t()
        sigfillset(&all); sigemptyset(&none)
        posix_spawnattr_setsigdefault(&attr, &all)
        posix_spawnattr_setsigmask(&attr, &none)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))

        // macOS asks about the microphone for the program that started the one using it. With this it asks for, and
        // remembers, the helper itself: the app is never granted what only the helper needs.
        if ownPrivacy {
            typealias Disclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
            guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_spawnattrs_setdisclaim"),
                  unsafeBitCast(f, to: Disclaim.self)(&attr, 1) == 0 else { throw POSIXError(.ENOSYS) }
        }

        var inPipe: [Int32] = [-1, -1], outPipe: [Int32] = [-1, -1], logPipe: [Int32] = [-1, -1]
        var logPrefix = ""
        switch stdin {
        case .null: posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        case .pipe:
            guard pipe(&inPipe) == 0 else { throw POSIXError(.EMFILE) }
            posix_spawn_file_actions_adddup2(&actions, inPipe[0], 0)
        }
        func route(_ output: Output, to fd: Int32) throws {
            switch output {
            case .null: posix_spawn_file_actions_addopen(&actions, fd, "/dev/null", O_WRONLY, 0)
            case .inherit: posix_spawn_file_actions_addinherit_np(&actions, fd)
            case .log(let prefix):
                guard pipe(&logPipe) == 0 else { throw POSIXError(.EMFILE) }
                logPrefix = prefix
                posix_spawn_file_actions_adddup2(&actions, logPipe[1], fd)
            case .capture:
                if outPipe[0] < 0 { guard pipe(&outPipe) == 0 else { throw POSIXError(.EMFILE) } }
                posix_spawn_file_actions_adddup2(&actions, outPipe[1], fd)
            }
        }
        try route(stdout, to: 1)
        try route(stderr, to: 2)

        let argv = ([path] + args).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var pid: pid_t = 0
        let rc = posix_spawn(&pid, path, &actions, &attr, argv, environ)
        if inPipe[0] >= 0 { close(inPipe[0]) }
        if outPipe[1] >= 0 { close(outPipe[1]) }
        if logPipe[1] >= 0 { close(logPipe[1]) }
        // Our ends never go to other children (Foundation's Process included): a watchdog waiting for the end
        // of its stdin must see it when this process exits, not when the last child holding a copy does.
        for fd in [inPipe[1], outPipe[0]] where fd >= 0 { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
        if logPipe[0] >= 0 {
            _ = fcntl(logPipe[0], F_SETFD, FD_CLOEXEC)
            if rc == 0 { relay(logPipe[0], prefix: logPrefix) } else { close(logPipe[0]) }
        }
        guard rc == 0 else {
            if inPipe[1] >= 0 { close(inPipe[1]) }
            if outPipe[0] >= 0 { close(outPipe[0]) }
            throw POSIXError(POSIXErrorCode(rawValue: rc) ?? .EINVAL)
        }
        return Spawned(pid: pid, stdout: outPipe[0] >= 0 ? outPipe[0] : nil, stdin: inPipe[1] >= 0 ? inPipe[1] : nil)
    }

    /// A helper's own messages, one stamped log line each, until it exits.
    private static func relay(_ fd: Int32, prefix: String) {
        Thread.detachNewThread {
            guard let file = fdopen(fd, "r") else { close(fd); return }
            var line: UnsafeMutablePointer<CChar>?, capacity = 0
            while getline(&line, &capacity, file) > 0, let line {
                let text = String(cString: line).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { Agent.log(prefix + text) }
            }
            free(line)
            fclose(file)
        }
    }

    func terminate() { kill(pid, SIGTERM) }

    /// Waits for exit; closes our pipe ends.
    func wait() {
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
        if let stdout { close(stdout) }
        if let stdin { close(stdin) }
    }

    /// Runs a program to completion with `input` on its stdin, its output and errors read apart: for pfctl, which
    /// must never get the collector's sockets (Foundation's Process doesn't promise that; this closes every file
    /// but the three it is given).
    static func runCapturing(_ path: String, _ args: [String], input: String? = nil) -> (status: Int32, out: String, err: String) {
        var outPipe: [Int32] = [-1, -1], errPipe: [Int32] = [-1, -1], inPipe: [Int32] = [-1, -1]
        guard pipe(&outPipe) == 0, pipe(&errPipe) == 0, input == nil || pipe(&inPipe) == 0 else {
            for fd in outPipe + errPipe + inPipe where fd >= 0 { close(fd) }
            return (-1, "", "no pipe")
        }
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        if input == nil { posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0) }
        else { posix_spawn_file_actions_adddup2(&actions, inPipe[0], 0) }
        posix_spawn_file_actions_adddup2(&actions, outPipe[1], 1)
        posix_spawn_file_actions_adddup2(&actions, errPipe[1], 2)
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        var all = sigset_t(), none = sigset_t()
        sigfillset(&all); sigemptyset(&none)
        posix_spawnattr_setsigdefault(&attr, &all)
        posix_spawnattr_setsigmask(&attr, &none)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
        let argv = ([path] + args).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var pid: pid_t = 0
        let rc = posix_spawn(&pid, path, &actions, &attr, argv, environ)
        for fd in [outPipe[1], errPipe[1], inPipe[0]] where fd >= 0 { close(fd) }
        for fd in [outPipe[0], errPipe[0], inPipe[1]] where fd >= 0 { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
        guard rc == 0 else {
            for fd in [outPipe[0], errPipe[0], inPipe[1]] where fd >= 0 { close(fd) }
            return (-1, "", String(cString: strerror(rc)))
        }
        if let input, inPipe[1] >= 0 {
            let data = Array(input.utf8)
            var at = 0
            while at < data.count {
                let n = data[at...].withUnsafeBytes { write(inPipe[1], $0.baseAddress, $0.count) }
                if n > 0 { at += n } else if n < 0 && errno == EINTR { continue } else { break }
            }
            close(inPipe[1])
        }
        // Both pipes drained at once (a full one would block pfctl): errors on another thread.
        let errText = WrittenOnce<Data>()
        let group = DispatchGroup()
        let errFD = errPipe[0]
        group.enter()
        DispatchQueue.global().async { errText.value = readAll(errFD); group.leave() }
        let out = readAll(outPipe[0])
        group.wait()
        close(outPipe[0]); close(errPipe[0])
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
        let code = status & 0x7f == 0 ? (status >> 8) & 0xff : -1          // WIFEXITED / WEXITSTATUS
        return (code, String(decoding: out, as: UTF8.self), String(decoding: errText.value ?? Data(), as: UTF8.self))
    }

    private static func readAll(_ fd: Int32) -> Data {
        var data = Data()
        var buf = [UInt8](repeating: 0, count: 65_536)
        while true {
            let n = read(fd, &buf, buf.count)
            if n > 0 { data.append(buf, count: n) } else if n < 0 && errno == EINTR { continue } else { break }
        }
        return data
    }

    /// Runs a program to completion and returns its stdout (used for lsof).
    static func run(_ path: String, _ args: [String]) throws -> Data {
        let child = try start(path, args)
        var data = Data()
        if let fd = child.stdout {
            var buf = [UInt8](repeating: 0, count: 65_536)
            while true {
                let n = read(fd, &buf, buf.count)
                if n > 0 { data.append(buf, count: n) } else if n < 0 && errno == EINTR { continue } else { break }
            }
        }
        child.wait()
        return data
    }
}

/// Lines from a file descriptor (without the line break).
final class LineReader {
    private let fd: Int32
    private var buffer = Data()
    private var start = 0
    private var chunk = [UInt8](repeating: 0, count: 65_536)

    init(fd: Int32) { self.fd = fd }

    func next() -> Data? {
        while true {
            if let nl = buffer[(buffer.startIndex + start)...].firstIndex(of: 0x0A) {
                let line = buffer[(buffer.startIndex + start)..<nl]
                start = nl - buffer.startIndex + 1
                // Read lines go into a fresh buffer: Data.removeFirst only moves the start of the same storage, so
                // the collector kept every byte eslogger ever printed (2.5 GB in one buffer after half an hour).
                if start > 1 << 20 { buffer = Data(buffer[(buffer.startIndex + start)...]); start = 0 }
                return Data(line)
            }
            let n = read(fd, &chunk, chunk.count)
            if n > 0 { buffer.append(chunk, count: n); continue }
            if n < 0 && errno == EINTR { continue }
            // End of input: a last line without a line break.
            guard buffer.count > start else { return nil }
            let rest = Data(buffer[(buffer.startIndex + start)...])
            start = buffer.count
            return rest
        }
    }

    func nextString() -> String? { next().map { String(decoding: $0, as: UTF8.self) } }

    /// Bytes the buffer's storage still holds, read or not (for tests: must stay near the unread part).
    var retainedBytes: Int { buffer.endIndex }

    /// Every line, each handled in its own autorelease pool; `body` returns false to stop. The collector's
    /// loops run on the main thread without a run loop or on detached threads, where nothing ever drains the
    /// pool: every JSON object and bridged string Foundation made per line was kept (~3 MB/s, GBs per hour).
    func forEach(_ body: (Data) -> Bool) {
        while true {
            let more: Bool = autoreleasepool {
                guard let line = next() else { return false }
                return body(line)
            }
            if !more { return }
        }
    }
}

// MARK: - The socket

enum AgentSocket {
    struct Failure: Error, CustomStringConvertible { let description: String }

    /// Launched by the app: only that process (and its user). Started by hand: only the sudo user. As a service:
    /// the user at the Mac (`clientUID` is re-read per connection).
    static func peerAllowed(pid: Int, uid: uid_t, ownerPid: Int, clientUID: uid_t?) -> Bool {
        if ownerPid > 0 { return pid == ownerPid && uid == clientUID }
        return uid == clientUID
    }

    /// The user logged in at the console (nil at the login window), for the service's socket and peer check.
    static func consoleUID() -> uid_t? {
        var uid: uid_t = 0
        guard SCDynamicStoreCopyConsoleUser(nil, &uid, nil) != nil, uid != 0 else { return nil }
        return uid
    }

    /// Binds `path` inside a folder only root (we) can write, so nobody else can create or replace
    /// the socket; the socket belongs to `clientUID` with mode 0600, so only that user can connect.
    static func create(path: String, clientUID: uid_t?) throws -> Int32 {
        let folder = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o755])
        var st = stat()
        guard lstat(folder, &st) == 0, st.st_mode & S_IFMT == S_IFDIR, st.st_uid == geteuid() else {
            throw Failure(description: "\(folder) is not a folder owned by us; refusing to use it")
        }
        chmod(folder, 0o755)                                 // no group/other write
        if lstat(path, &st) == 0 {
            guard st.st_mode & S_IFMT == S_IFSOCK else {
                throw Failure(description: "\(path) exists and is not a socket; refusing to replace it")
            }
            unlink(path)                                     // stale socket from a crashed collector
        }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure(description: "socket: \(String(cString: strerror(errno)))") }
        // Bound inside a private 0700 folder, narrowed to 0600, then moved into place: nobody can reach it
        // while it's wider, and without changing the process-wide umask (which would race other threads).
        let staging = (path as NSString).deletingLastPathComponent + "/.bind-\(getpid())-\(fd)"
        rmdir(staging)
        guard mkdir(staging, 0o700) == 0 else {
            let e = String(cString: strerror(errno)); close(fd); throw Failure(description: "staging folder: \(e)")
        }
        defer { rmdir(staging) }
        let temp = staging + "/s"
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(temp.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else {
            close(fd); throw Failure(description: "socket path too long: \(temp)")
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0 else {
            let e = String(cString: strerror(errno)); close(fd); throw Failure(description: "bind: \(e)")
        }
        chmod(temp, 0o600)
        if let clientUID, clientUID != geteuid() { chown(temp, clientUID, gid_t.max) }
        guard rename(temp, path) == 0 else {
            let e = String(cString: strerror(errno)); unlink(temp); close(fd); throw Failure(description: "rename: \(e)")
        }
        guard listen(fd, 8) == 0 else { close(fd); throw Failure(description: "listen failed") }
        return fd
    }

    /// The app's designated requirement: for a Developer ID build, the Team ID and bundle identifier; for an
    /// ad-hoc build, the exact binary. What a client must satisfy to be Hostwatch. The entitled collector runs from
    /// its own bundle inside the app (another identifier): it asks for the app's requirement, not its own.
    private static let ownRequirement: SecRequirement? = {
        var code: SecStaticCode?
        if Bundle.main.bundlePath.contains("/" + AppPaths.collectorHelper) {
            guard SecStaticCodeCreateWithPath(AppPaths.outerApp as CFURL, [], &code) == errSecSuccess else { return nil }
        } else {
            var me: SecCode?
            guard SecCodeCopySelf([], &me) == errSecSuccess, let me else { return nil }
            guard SecCodeCopyStaticCode(me, [], &code) == errSecSuccess else { return nil }
        }
        guard let code else { return nil }
        var requirement: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess else { return nil }
        return requirement
    }()
    private static let localPeerToken: Int32 = 0x006                   // LOCAL_PEERTOKEN (sys/un.h)

    /// Whether the app at `url` is whole and signed as Hostwatch: every file its signature seals there and unchanged,
    /// nested code included, and for a Developer ID build the same Team ID and identifier. What launchd checks before
    /// it starts the service: an app that fails here would be refused (exit 78).
    static func isIntactOwnApp(_ url: URL) -> Bool {
        // An ad-hoc build's requirement is its exact binary, which a new build never matches: the signature alone then.
        var requirement = ownRequirement
        var text: CFString?
        if let r = requirement, SecRequirementCopyString(r, [], &text) == errSecSuccess, (text as String?)?.contains("cdhash") == true {
            requirement = nil
        }
        return isIntactCopy(url, requirement: requirement)
    }

    /// The bundle's signature holds for every file it seals and all nested code, and it meets `requirement` if given.
    static func isIntactCopy(_ url: URL, requirement: SecRequirement? = nil) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckNestedCode | kSecCSStrictValidate | kSecCSCheckAllArchitectures)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    /// The process on the other end runs the same code as we do: its audit token (from the kernel, so a pid
    /// reused meanwhile can't fool it) names a code object that satisfies our own designated requirement. Being
    /// the right user isn't enough: any program of yours could otherwise read the stream, answer firewall
    /// questions or change exclusions.
    static func peerIsSameCode(_ fd: Int32) -> Bool {
        var token = audit_token_t()
        var length = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getsockopt(fd, SOL_LOCAL, localPeerToken, &token, &length) == 0, let requirement = ownRequirement else { return false }
        let data = withUnsafeBytes(of: &token) { Data($0) }
        var code: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit: data] as CFDictionary, [], &code) == errSecSuccess,
              let code else { return false }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

    /// (pid, uid) of the process on the other end, from the kernel.
    static func peer(_ fd: Int32) -> (pid: Int, uid: uid_t)? {
        var pid: pid_t = 0
        var len = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &len) == 0 else { return nil }
        var cred = xucred()
        var clen = socklen_t(MemoryLayout<xucred>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERCRED, &cred, &clen) == 0 else { return nil }
        return (Int(pid), cred.cr_uid)
    }
}

extension Agent {
    /// Accepts verified clients until shutdown; each gets a reader thread for its config lines.
    func acceptClients(_ server: Int32, ownerPid: Int, clientUID: uid_t?, socketPath: String = "") {
        var clientUID = clientUID
        while !isStopped {
            var pfd = pollfd(fd: server, events: Int16(POLLIN), revents: 0)
            let ready = poll(&pfd, 1, 1000)
            if ready <= 0 { if ready < 0 && errno != EINTR { break }; continue }
            // A service outlives logins: the socket follows the user at the Mac.
            if daemon, let now = AgentSocket.consoleUID(), now != clientUID {
                clientUID = now
                if !socketPath.isEmpty { chown(socketPath, now, gid_t.max) }
                Agent.log("console user changed: the socket now belongs to uid \(now)")
            }
            let fd = accept(server, nil, nil)
            guard fd >= 0 else { if errno == EINTR || errno == EAGAIN { continue }; break }
            guard let peer = AgentSocket.peer(fd) else { close(fd); continue }
            guard AgentSocket.peerAllowed(pid: peer.pid, uid: peer.uid, ownerPid: ownerPid, clientUID: clientUID) else {
                let path = pidPath(peer.pid)
                Agent.log("rejected connection from pid \(peer.pid) (uid \(peer.uid), \(path.isEmpty ? "?" : path))")
                close(fd)
                continue
            }
            // The real socket: only Hostwatch's own code (a development socket elsewhere skips this: the app and
            // the collector are then different builds).
            if socketPath == CollectorSocket.defaultPath, !AgentSocket.peerIsSameCode(fd) {
                let path = pidPath(peer.pid)
                Agent.log("rejected connection from pid \(peer.pid): not Hostwatch's own code (\(path.isEmpty ? "?" : path))")
                close(fd)
                continue
            }
            if daemon { addToOurTree(peer.pid) }               // the app that connected: Hostwatch's own activity
            var on: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            var timeout = timeval(tv_sec: 2, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            let client = AgentClient(fd: fd)
            client.uid = peer.uid
            client.pid = peer.pid
            addClient(client)
            sayHello(to: client)
            Thread.detachNewThread { [self] in readClient(client) }
        }
    }

    /// Config lines from a client; the shutdown command needs the token.
    func readClient(_ client: AgentClient) {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 65_536)
        while !isStopped {
            let n = recv(client.fd, &chunk, chunk.count, 0)
            if n < 0 { if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR { continue }; break }
            if n == 0 { break }
            buffer.append(chunk, count: n)
            while let nl = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<nl]
                buffer = Data(buffer[(nl + 1)...])
                autoreleasepool { handleConfigLine(line, from: client) }
            }
        }
        dropClient(client)
    }

    /// One config line from a client (in its own autorelease pool: this thread has no run loop).
    private func handleConfigLine(_ line: Data, from client: AgentClient) {
                guard let cfg = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return }
                if cfg["cmd"] as? String == "shutdown" {
                    if daemon { Agent.log("shutdown request ignored: running as a service (unregister it to stop)"); return }
                    if let token = shutdownToken, !token.isEmpty, cfg["token"] as? String == token {
                        Agent.log("shutdown requested by client")
                        requestShutdown()
                    }
                    return
                }
                if let fw = cfg["firewall"] as? [String: Any] { firewall.configure(fw, from: client) }
                if let answer = cfg["fw_answer"] as? [String: Any] { firewall.answer(answer) }
                if let b = cfg["block"] as? [String: Any] { blocks.set(b); return }
                if let h = cfg["hold"] as? [String: Any] { hold.hold(h, from: client); return }
                if let g = cfg["guard"] as? [String: Any] { guardian.configure(g, from: client); return }
                if cfg["guard_bye"] != nil { guardian.bye(from: client); return }
                if let p = cfg["packages"] as? [String: Any] { guardian.packages.configure(p); guardian.applyClients(); return }
                if let a = cfg["guard_answer"] as? [String: Any] { guardian.answer(a); return }
                if let w = cfg["guard_wait"] as? [String: Any] { guardian.wait(w); return }
                if let d = cfg["guard_defer"] as? [String: Any] { guardian.deferHold(d); return }
                if let r = cfg["release"] as? [String: Any] { hold.release(r, from: client); return }
                if let w = cfg["watch"] as? [String: Any] { watch.handle(w, from: client) }
                if cfg["processes"] as? Bool == true { sendProcessList(to: client); return }
                if cfg["cmd"] as? String == "sensor_retry" { sensor.requestRetry(); return }
                client.lock.lock()
                client.configure(cfg)
                client.lock.unlock()
    }

    /// Exits when the app that launched us goes away.
    func watchOwner(_ pid: Int) {
        while !wait(2) {
            if kill(pid_t(pid), 0) != 0 && errno == ESRCH {
                Agent.log("owner PID \(pid) exited; stopping")
                requestShutdown()
                return
            }
        }
    }
}

// MARK: - Busiest processes (CPU, memory, disk)

struct ProcessUsage: Equatable {
    var cpuNanos: Double
    var footprint: UInt64
    var read: UInt64
    var written: UInt64
}

/// A process instance: pid plus start time, so a reused pid isn't compared with its predecessor.
struct ProcessInstance: Hashable { let pid: Int; let start: UInt64 }

struct TopRow: Equatable {
    var pid: Int
    var cpu: Double              // % of one core
    var mem: UInt64
    var read: Double             // bytes/s
    var write: Double
    var cpuSeconds: Double = 0   // CPU time used since it started
}

enum TopSampler {
    static let tickNanos: Double = {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        return Double(tb.numer) / Double(tb.denom)
    }()

    static func snapshot() -> [ProcessInstance: ProcessUsage] {
        var out: [ProcessInstance: ProcessUsage] = [:]
        var info = rusage_info_v2()
        for pid in ProcessList.allPids() {
            let rc = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid_t(pid), RUSAGE_INFO_V2, $0) }
            }
            guard rc == 0 else { continue }
            out[ProcessInstance(pid: pid, start: info.ri_proc_start_abstime)] = ProcessUsage(
                cpuNanos: Double(info.ri_user_time + info.ri_system_time) * tickNanos,
                footprint: info.ri_phys_footprint, read: info.ri_diskio_bytesread, written: info.ri_diskio_byteswritten)
        }
        return out
    }

    /// The busiest processes between two snapshots (by CPU, plus the biggest by memory not already
    /// listed) and total disk read/write per second. Ten of each, for Running Now's charts by program: the app
    /// archives only the first five and three (`MetricsStore.archived`), so history doesn't grow.
    static func top(before: [ProcessInstance: ProcessUsage], after: [ProcessInstance: ProcessUsage],
                    seconds: Double, limit: Int = 10, memoryLimit: Int = 10) -> (rows: [TopRow], read: Double, write: Double) {
        var rows: [TopRow] = []
        var read = 0.0, write = 0.0
        for (key, now) in after {
            guard let prev = before[key] else { continue }   // started during the interval: no baseline
            let dcpu = max(0, now.cpuNanos - prev.cpuNanos)
            let drd = Double(now.read >= prev.read ? now.read - prev.read : 0)
            let dwr = Double(now.written >= prev.written ? now.written - prev.written : 0)
            read += drd
            write += dwr
            rows.append(TopRow(pid: key.pid, cpu: 100 * dcpu / (seconds * 1e9), mem: now.footprint,
                               read: drd / seconds, write: dwr / seconds, cpuSeconds: now.cpuNanos / 1e9))
        }
        let byCPU = Array(rows.sorted { ($0.cpu, $0.pid) > ($1.cpu, $1.pid) }.prefix(limit))
        let byMem = rows.sorted { ($0.mem, $0.pid) > ($1.mem, $1.pid) }.prefix(memoryLimit).filter { !byCPU.contains($0) }
        return (byCPU + byMem, read / seconds, write / seconds)
    }

    /// Floors for the "vitals" list: below both, a process isn't worth reporting.
    static let vitalsCPU = 5.0                       // % of one core
    static let vitalsMemory: UInt64 = 300_000_000
    static let vitalsLimit = 50

    /// Every process above a floor (by CPU, then memory), so the app can follow processes it saw start.
    static func vitals(before: [ProcessInstance: ProcessUsage], after: [ProcessInstance: ProcessUsage],
                       seconds: Double) -> [TopRow] {
        var rows: [TopRow] = []
        for (key, now) in after {
            guard let prev = before[key] else { continue }
            let cpu = 100 * max(0, now.cpuNanos - prev.cpuNanos) / (seconds * 1e9)
            guard cpu >= vitalsCPU || now.footprint >= vitalsMemory else { continue }
            rows.append(TopRow(pid: key.pid, cpu: cpu, mem: now.footprint, read: 0, write: 0, cpuSeconds: now.cpuNanos / 1e9))
        }
        return Array(rows.sorted { ($0.cpu, $0.mem, $0.pid) > ($1.cpu, $1.mem, $1.pid) }.prefix(vitalsLimit))
    }
}

extension Agent {
    /// Every `interval` s, while a client asked for it: the busiest processes.
    func runTopSampler(interval: TimeInterval = 5) {
        var before: [ProcessInstance: ProcessUsage]?
        var started = ProcessInfo.processInfo.systemUptime
        while !wait(interval) {
            guard anyClientWantsTop else { before = nil; continue }
          autoreleasepool {
            let now = ProcessInfo.processInfo.systemUptime
            let snap = TopSampler.snapshot()
            if let before {
                let result = TopSampler.top(before: before, after: snap, seconds: now - started)
                let procs: [JValue] = result.rows.map { r in
                    let path = pidPath(r.pid)
                    let name = Agent.base(path)
                    return .object([("pid", .int(r.pid)), ("name", .str(name.isEmpty ? String(r.pid) : name)),
                                    ("path", .str(path)), ("cpu", .double((r.cpu * 10).rounded() / 10)),
                                    ("mem", .int(Int(r.mem))), ("read", .int(Int(r.read.rounded()))),
                                    ("write", .int(Int(r.write.rounded())))])
                }
                let vitals: [JValue] = TopSampler.vitals(before: before, after: snap, seconds: now - started).map { r in
                    let path = pidPath(r.pid)
                    return .object([("pid", .int(r.pid)), ("start", .double(ProcessList.start(r.pid) ?? 0)),
                                    ("name", .str(Agent.base(path))), ("path", .str(path)),
                                    ("cpu", .double((r.cpu * 10).rounded() / 10)), ("mem", .int(Int(r.mem))),
                                    ("cpu_total", .double(r.cpuSeconds.rounded()))])
                }
                publish(AgentEvent([("kind", .str("top")), ("procs", .array(procs)),
                                    ("disk_read", .int(Int(result.read.rounded()))),
                                    ("disk_write", .int(Int(result.write.rounded()))),
                                    ("vitals", .array(vitals))]))
            }
            before = snap
            started = now
          }
        }
    }
}

extension Agent {
    /// Who this collector is, first thing on a new connection: its version, the app it belongs to, and whether it
    /// reads Endpoint Security. The app checks it's its own copy's collector (a service registered from another copy,
    /// an older one in Downloads, kept answering a newer app without Endpoint Security). Collectors before 0.19 send
    /// none, and the app reads that silence the same way.
    func sayHello(to client: AgentClient) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let ev = AgentEvent([("kind", .str("guard_hello")), ("version", .str(version)),
                             ("app", .str(AppPaths.outerApp.path)), ("es", .str(guardian.endpointSecurity))])
        client.lock.lock()
        _ = client.send(ev.jsonLine())
        if let status = sensor.current { _ = client.send(AgentEvent(status.fields).jsonLine()) }   // known only once a source ran
        client.lock.unlock()
    }
}
