import AppKit

/// Forgetting Found entries from the chat: the app's side. The same list and the same Forget as Protection ▸ Found.
extension AppDelegate {
    func wireForget() {
        assistant.forgetting.entries = { [weak self] in
            guard let self else { return [] }
            // Only what nobody decided yet, as Found shows it.
            let files = self.protection.toReview.map { f in
                Assistant.Forget.Entry(id: f.id, connection: false, program: f.program,
                                       name: f.name.isEmpty ? (f.program as NSString).lastPathComponent : f.name,
                                       blocks: f.verdict == .block, lastSeen: f.lastSeen)
            }
            let net = self.firewall.list(status: { self.signatures.status(forKey: $0) }, byYou: { self.signatures.decidedByYou($0) })
                .filter { !$0.1.byYou }
                .map { e, d in
                    Assistant.Forget.Entry(id: e.id, connection: true, program: e.facts.program, name: e.name,
                                           blocks: d.verdict == .block, lastSeen: e.lastSeen)
                }
            return files + net
        }
        assistant.forgetting.isItYou = { await AppDelegate.isItYou($0) }
        assistant.forgetting.forget = { [weak self] findings, connections in
            if !findings.isEmpty { self?.protection.forget(findings) }
            if !connections.isEmpty { self?.firewall.dismiss(connections) }
        }
    }
}
