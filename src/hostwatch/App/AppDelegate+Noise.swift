import AppKit

/// Quieting protection's questions from the chat: the app's side. source: docs/adr/0040-quiet-the-noise.md
extension AppDelegate {
    func wireNoise() {
        assistant.noising.plan = { [weak self] since, program in
            guard let self else { return NoisePlan() }
            return NoisePlan.make(Array(self.protection.findings.values), decisions: self.decisions.decisions, since: since, program: program,
                                  places: self.protection.customPlaces, name: { displayProcessName($0) })
        }
        assistant.noising.isItYou = { await AppDelegate.isItYou($0) }
        assistant.noising.allow = { [weak self] items in self?.protection.allowInFolders(items) ?? {} }
    }
}
