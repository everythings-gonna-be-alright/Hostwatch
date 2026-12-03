import Darwin

/// The collector's open-file limit. launchd starts it with a soft limit of 256, and the firewall's relay holds two
/// descriptors per connection (UDP flows linger 60 s): a burst of UDP ran it out, the relay's web check failed and
/// the firewall turned itself off.
enum FileLimit {
    static let wanted: rlim_t = 8192

    /// The soft limit to ask for: `wanted`, never above the hard limit or the kernel's per-process maximum (above
    /// that setrlimit fails), never lower than what it already is. Nil: nothing to raise.
    static func target(current: rlim_t, hard: rlim_t, perProcess: rlim_t) -> rlim_t? {
        let ceiling = min(wanted, hard, perProcess)
        return ceiling > current ? ceiling : nil
    }

    /// Raises the soft limit and returns a line for the log.
    static func raise() -> String {
        var rl = rlimit()
        guard getrlimit(RLIMIT_NOFILE, &rl) == 0 else { return "open files: limit unknown" }
        var perProcess: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let kernMax = sysctlbyname("kern.maxfilesperproc", &perProcess, &size, nil, 0) == 0 && perProcess > 0
            ? rlim_t(perProcess) : rl.rlim_max
        guard let to = target(current: rl.rlim_cur, hard: rl.rlim_max, perProcess: kernMax) else {
            return "open files: limit \(rl.rlim_cur)"
        }
        let from = rl.rlim_cur
        rl.rlim_cur = to
        guard setrlimit(RLIMIT_NOFILE, &rl) == 0 else {
            return "open files: limit \(from), raising to \(to) failed: \(String(cString: strerror(errno)))"
        }
        return "open files: limit \(from) → \(to)"
    }
}
