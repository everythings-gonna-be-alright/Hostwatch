import Darwin
import Foundation

/// Whether launches and file opens are watched, as the collector says it in one line. Without Full Disk Access
/// Endpoint Security refuses the collector, only network events arrive, and before this the app could tell only by
/// scraping the service's log.
struct SensorStatus: Equatable, Sendable {
    enum Why: String, Sendable {
        case fullDiskAccess = "full_disk_access"
        /// The source ended at once for another reason (eslogger missing or crashing).
        case sourceEnded = "source_ended"
    }

    var watching: Bool
    var why: Why?

    static let on = SensorStatus(watching: true, why: nil)
    static func off(_ why: Why) -> SensorStatus { SensorStatus(watching: false, why: why) }

    static let kind = "sensor"
    /// The line's start: the collector writes the kind first, so an event's text can't put it there.
    static let marker = Data(#"{"kind":"sensor""#.utf8)

    var fields: [(String, JValue)] {
        [("kind", .str(Self.kind)), ("files_and_launches", .str(watching ? "on" : "off"))]
            + (why.map { [("why", .str($0.rawValue))] } ?? [])
    }

    /// The app's side. An unknown reason still reads as off: a newer collector's reason is no reason to look away.
    static func parse(_ obj: [String: Any]) -> SensorStatus? {
        guard obj["kind"] as? String == kind, let state = obj["files_and_launches"] as? String else { return nil }
        switch state {
        case "on": return .on
        case "off": return .off((obj["why"] as? String).flatMap(Why.init(rawValue:)) ?? .sourceEnded)
        default: return nil
        }
    }
}

/// The collector's word, just before it exits so launchd starts the new version after an update: the app doesn't
/// call the second it takes an outage (`OutageClock.restartGrace`). Only the collector writes it, at the start of a
/// line on its own socket, so an event's text can't say it.
enum PlannedRestart {
    static let kind = "restarting"
    static let marker = Data(#"{"kind":"restarting""#.utf8)
    static var fields: [(String, JValue)] { [("kind", .str(kind)), ("why", .str("update"))] }
}

/// When the collector tries its event source again after it failed to start, and when that's news. Before this a
/// missing Full Disk Access restarted eslogger in a tight loop (10,450 refusals in minutes) and said nothing. Pure,
/// so the rule is tested without a clock or a kernel.
struct SensorBackoff: Equatable, Sendable {
    enum Outcome: Equatable, Sendable {
        /// The source started and delivered (or kept running).
        case ran
        /// It ended at once with nothing delivered.
        case failedFast(SensorStatus.Why)
        /// Stopped on purpose (shutdown, idle without a client): says nothing about the sensor.
        case interrupted
    }

    struct Step: Equatable, Sendable {
        /// Seconds to wait before the next try.
        var delay: TimeInterval
        /// Set when the state changed: log it once and tell the clients.
        var report: SensorStatus?
    }

    /// A source that ends sooner than this without a line never started.
    static let quickExit: TimeInterval = 5
    static let firstDelay: TimeInterval = 10
    static let laterDelay: TimeInterval = 60

    private(set) var failures = 0
    private(set) var reported: SensorStatus?

    var isOff: Bool { reported.map { !$0.watching } ?? false }

    /// What one run of the source amounted to. `notPermitted`: Endpoint Security refused us, or root can't read
    /// a file only Full Disk Access opens.
    static func outcome(ranFor: TimeInterval, lines: Int, interrupted: Bool, notPermitted: Bool) -> Outcome {
        if interrupted { return .interrupted }
        if lines > 0 || ranFor >= quickExit { return .ran }
        return .failedFast(notPermitted ? .fullDiskAccess : .sourceEnded)
    }

    mutating func record(_ outcome: Outcome) -> Step {
        switch outcome {
        case .interrupted:
            return Step(delay: 0, report: nil)
        case .ran:
            failures = 0
            return Step(delay: 0, report: change(to: .on))
        case .failedFast(let why):
            failures += 1
            return Step(delay: failures == 1 ? Self.firstDelay : Self.laterDelay, report: change(to: .off(why)))
        }
    }

    private mutating func change(to status: SensorStatus) -> SensorStatus? {
        guard status != reported else { return nil }
        reported = status
        return status
    }
}

/// The collector's last word on the sensor, kept for clients that connect later, and a client's request to try
/// again now (Full Disk Access was just granted).
final class SensorReporter: @unchecked Sendable {   // both fields only touched under `lock`
    private let lock = NSLock()
    private var last: SensorStatus?
    private var retry = false

    var current: SensorStatus? { lock.lock(); defer { lock.unlock() }; return last }
    func set(_ status: SensorStatus) { lock.lock(); last = status; lock.unlock() }
    func requestRetry() { lock.lock(); retry = true; lock.unlock() }
    func takeRetry() -> Bool { lock.lock(); defer { retry = false; lock.unlock() }; return retry }

    /// Without Full Disk Access even root can't open this file.
    static func rootHasFullDiskAccess() -> Bool {
        let fd = open("/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
        if fd < 0 { return !(errno == EPERM || errno == EACCES) }
        close(fd)
        return true
    }
}

extension Agent {
    /// A change in what's watched: logged once, and told to every client now and to each that connects later.
    func reportSensor(_ status: SensorStatus) {
        sensor.set(status)
        Agent.log(status.watching ? "launches and file opens are watched again"
                  : "launches and file opens aren't watched (\(status.why?.rawValue ?? "?")): trying again in a while")
        sendToAll(AgentEvent(status.fields))
    }

    /// Waits out a backoff: ends early on shutdown, idle, a client arriving or leaving, or a client asking to retry.
    func waitBeforeRetry(_ seconds: TimeInterval) {
        let clients = clientCount
        var left = seconds
        while left > 0, !isStopped, !idle, clientCount == clients, !sensor.takeRetry() {
            _ = wait(min(1, left))
            left -= 1
        }
    }
}
