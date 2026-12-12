import AppKit

/// Quieting protection's questions from the chat: the app's side. source: docs/adr/0040-quiet-the-noise.md
extension AppDelegate {
    func wireNoise() {
        assistant.noising.plan = { [weak self] since, program in
            guard let self else { return NoisePlan() }
            return NoisePlan.make(Array(self.protection.findings.values), decisions: self.decisions.decisions, since: since, program: program,
                                  places: self.protection.customPlaces, pattern: { self.signatures.entry($0) },
                                  name: { displayProcessName($0) })
        }
        assistant.noising.isItYou = { await AppDelegate.isItYou($0) }
        assistant.noising.allow = { [weak self] items in self?.protection.allowInFolders(items) ?? {} }
        assistant.noising.allowLaunches = { [weak self] launches in self?.markSafe(launches.map(\.key)) ?? {} }
    }

    /// Your Always Allow for each exact command, and the way back: each goes back to what it was unless it changed since.
    /// Everything the press changed goes back, the same pattern from your other tools too (ADR 0041), so it compares all.
    private func markSafe(_ keys: [String]) -> () -> Void {
        let was = signatures.entriesByKey.mapValues(\.status)
        signatures.set(.safe, keys: keys, note: "Quieted from the chat")
        let changed = signatures.entriesByKey.filter { was[$0.key] != $0.value.status }.map(\.key)
        let before = Dictionary(uniqueKeysWithValues: changed.map { ($0, was[$0] ?? .unclassified) })
        return { [weak self] in
            guard let self else { return }
            for (status, keys) in Dictionary(grouping: changed, by: { before[$0] ?? .unclassified }) {
                let still = keys.filter { self.signatures.entry($0)?.status == .safe && self.signatures.entry($0)?.source == "you" }
                if !still.isEmpty { self.signatures.set(status, keys: still) }
            }
        }
    }
}
