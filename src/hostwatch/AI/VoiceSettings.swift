import Foundation

/// A language Hostwatch Voice can listen for. The model also knows Russian: Hostwatch never asks it for that.
enum VoiceLanguage: String, CaseIterable, Identifiable, Sendable {
    case en, uk
    var id: String { rawValue }
    var title: String {
        switch self {
        case .en: "English"
        case .uk: "Ukrainian"
        }
    }
}

/// Speaking to the assistant, as you set it in Settings ▸ AI ▸ Voice.
@MainActor final class VoiceSettings: ObservableObject {
    static let shared = VoiceSettings()
    static let enabledKey = "voiceEnabled", languagesKey = "voiceLanguages", autoSendKey = "voiceSendAfterPause", pauseKey = "voicePause"
    /// How long a silence may be, in seconds, before what you said goes.
    static let pauses: [Double] = [0.8, 1.2, 2, 3]
    private let defaults: UserDefaults

    /// Off takes the microphone out of the app: no button, menu item or shortcut.
    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: Self.enabledKey) } }
    /// Never empty: the last one can't be taken away.
    @Published private(set) var languages: [VoiceLanguage] { didSet { defaults.set(languages.map(\.rawValue), forKey: Self.languagesKey) } }
    /// A pause after a sentence stops listening and sends. Off, it listens until you stop it.
    @Published var sendAfterPause: Bool { didSet { defaults.set(sendAfterPause, forKey: Self.autoSendKey) } }
    @Published var pause: Double { didSet { defaults.set(pause, forKey: Self.pauseKey) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        languages = Self.read(defaults.stringArray(forKey: Self.languagesKey))
        sendAfterPause = defaults.object(forKey: Self.autoSendKey) as? Bool ?? true
        let saved = defaults.double(forKey: Self.pauseKey)
        pause = Self.pauses.contains(saved) ? saved : 1.2
    }

    /// Saved codes in the order of `allCases`, unknown ones dropped (a saved "ru" too), all of them when none is left.
    nonisolated static func read(_ codes: [String]?) -> [VoiceLanguage] {
        let chosen = Set((codes ?? []).compactMap(VoiceLanguage.init))
        let list = VoiceLanguage.allCases.filter(chosen.contains)
        return list.isEmpty ? VoiceLanguage.allCases : list
    }

    func listens(for language: VoiceLanguage) -> Bool { languages.contains(language) }

    func set(_ language: VoiceLanguage, _ on: Bool) {
        let next = VoiceLanguage.allCases.filter { $0 == language ? on : listens(for: $0) }
        if !next.isEmpty { languages = next }
    }

    /// What the helper is given: `--langs en,uk`.
    var argument: String { languages.map(\.rawValue).joined(separator: ",") }

    /// "English or Ukrainian", for help text.
    var spoken: String {
        let names = languages.map(\.title)
        return names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " or " + names.last!
    }
}
