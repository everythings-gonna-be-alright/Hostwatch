import Foundation

/// Looks for an urgent notice (ADR 0027): NOTICE.txt in the public repository, read through api.github.com like the
/// update check, shortly after launch and every 3 hours. Nothing about this Mac is sent. A notice you read is not
/// shown again. A missing file means no notice (how one is withdrawn).
@MainActor
final class NoticeChecker: ObservableObject {
    nonisolated static let url = URL(string: "https://api.github.com/repos/\(UpdateChecker.repository)/contents/NOTICE.txt")!
    private static let interval: TimeInterval = 3 * 3600
    private static let seenKey = "urgentNoticesRead"

    @Published var enabled: Bool {
        didSet { defaults.set(enabled, forKey: "urgentNotices"); schedule() }
    }
    /// The notice in effect for this version, read or not.
    @Published private(set) var current: UrgentNotice?
    /// Why the last check found nothing to show, when it wasn't simply "no notice" (for the log and tests).
    private(set) var lastProblem: String?

    /// A notice you haven't read arrived: show it now.
    var onNew: ((UrgentNotice) -> Void)?
    /// Seams for tests.
    var fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }
    var publicKey = NoticeFormat.publicKey
    let version: String
    private let defaults: UserDefaults
    private var timer: Timer?
    private var checking = false
    /// Shown this run and put off ("Remind Me Later"): again at the next check, not at every one in between.
    private var shownAt: [String: Date] = [:]

    init(version: String = Version.current, defaults: UserDefaults = .standard) {
        self.version = version
        self.defaults = defaults
        enabled = defaults.object(forKey: "urgentNotices") as? Bool ?? true
    }

    func isRead(_ id: String) -> Bool { (defaults.stringArray(forKey: Self.seenKey) ?? []).contains(id) }

    func markRead(_ id: String) {
        var seen = defaults.stringArray(forKey: Self.seenKey) ?? []
        guard !seen.contains(id) else { return }
        seen.append(id)
        defaults.set(Array(seen.suffix(50)), forKey: Self.seenKey)
    }

    func schedule() {
        timer?.invalidate()
        timer = nil
        guard enabled else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.check(); self.scheduleNext() }
            }
        }
    }

    private func scheduleNext() {
        guard enabled else { return }
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.check(); self.scheduleNext() }
            }
        }
    }

    /// Reads the file, and shows a notice you haven't read. Returns the notice in effect.
    @discardableResult
    func check(now: Date = Date()) async -> UrgentNotice? {
        guard !checking else { return current }
        checking = true
        defer { checking = false }
        var request = URLRequest(url: Self.url, timeoutInterval: 15)
        request.setValue("application/vnd.github.raw", forHTTPHeaderField: "Accept")
        request.setValue("Hostwatch/\(version)", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await fetch(request) else { lastProblem = "offline"; return current }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        if status == 404 { current = nil; lastProblem = nil; return nil }          // no notice, or withdrawn
        guard status == 200 else { lastProblem = "GitHub answered \(status)"; return current }
        do {
            let notice = try NoticeFormat.verify(data, key: publicKey)
            lastProblem = nil
            guard notice.applies(version: version, now: now) else { current = nil; return nil }
            current = notice
            if !isRead(notice.id), shownAt[notice.id].map({ now.timeIntervalSince($0) >= Self.interval - 60 }) ?? true {
                shownAt[notice.id] = now
                onNew?(notice)
            }
            return notice
        } catch {
            // Never shown: a notice that isn't plain text or isn't the developer's is not a notice.
            lastProblem = "\(error)"
            NSLog("Hostwatch: NOTICE.txt ignored: \(error)")
            current = nil
            return nil
        }
    }
}
