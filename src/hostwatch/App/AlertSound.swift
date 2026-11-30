import AppKit

/// The app's alert sounds, one per burst: an `npm install` asking about forty connections chimed forty times. The
/// first sound of a burst plays, the same sound again stays quiet until `gap` has passed since it last played.
/// Per sound, so a quiet chime never swallows a different alert (Funk for a story).
@MainActor
enum AlertSound {
    nonisolated static let gap: TimeInterval = 5
    private static var lastPlayed: [String: Date] = [:]

    static func play(_ name: String, now: Date = Date()) {
        guard shouldPlay(last: lastPlayed[name], now: now) else { return }
        lastPlayed[name] = now
        NSSound(named: name)?.play()
    }

    nonisolated static func shouldPlay(last: Date?, now: Date, gap: TimeInterval = AlertSound.gap) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) >= gap
    }
}
