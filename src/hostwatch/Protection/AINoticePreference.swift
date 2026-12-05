import Foundation

/// How the notices of AI checks show at the top right (`AICheckNotices`): a card for each check, one small line for all
/// of them, or none, and for which kinds. Only what you see changes: the checks still run, and what the AI let go on
/// is still in the Decision Log.
struct AINoticePreference: Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable { case launch, file, connection }

    enum Style: String, CaseIterable, Sendable {
        case cards, compact, off

        var title: String {
            switch self {
            case .cards: "Cards"
            case .compact: "One line"
            case .off: "Off"
            }
        }
    }

    static let styleKey = "aiNoticeStyle"
    static func key(_ kind: Kind) -> String { "aiNotice." + kind.rawValue }

    var style: Style = .cards
    var kinds: Set<Kind> = Set(Kind.allCases)

    func shows(_ kind: Kind) -> Bool { style != .off && kinds.contains(kind) }

    static func load(_ defaults: UserDefaults = .standard) -> AINoticePreference {
        AINoticePreference(style: defaults.string(forKey: styleKey).flatMap(Style.init(rawValue:)) ?? .cards,
                           kinds: Set(Kind.allCases.filter { defaults.object(forKey: key($0)) as? Bool ?? true }))
    }
}
