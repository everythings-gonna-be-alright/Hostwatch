import Foundation

/// What a new story's notification says, or nil when the story already has its own (a list that failed to update, a
/// listed package, a contained install script, anything from the network map): one thing that happened is one
/// notification.
enum StoryAlert {
    static let ownNotification: Set<StoryStage> = [.listUpdateFailed, .maliciousPackage, .installScript,
                                                   .portScan, .newDevice, .routerChanged, .largeUpload]

    static func text(_ story: Story) -> (title: String, body: String)? {
        guard !story.stages.contains(where: ownNotification.contains) else { return nil }
        // Signs that count first: they are why it fired.
        let counted = Set(story.steps.filter(StoryEvidence.counts).map(\.stage)).sorted()
        let signs = (counted.isEmpty ? story.stages : counted).map(\.title).joined(separator: " · ")
        return (story.severity == .dangerous ? "Dangerous story" : "Suspicious story", "\(story.title)\n\(signs)")
    }
}
