import AppKit
import LocalAuthentication
import SwiftUI

/// Pattern Composer's side of the app: a workload's patterns are found here, refused here by facts, marked here, and only after you proved it is you.
/// source: docs/adr/0037-workload-approval.md
extension AppDelegate {
    func wireWorkload() {
        composer.hooks = .init(
            find: { [weak self] in await self?.findWorkload($0, terms: $1) ?? WorkloadProposal(purpose: $0) },
            counts: { [weak self] in
                guard let new = self?.undecided() else { return [:] }
                return await Task.detached(priority: .userInitiated) { WorkKind.counts(new) }.value
            },
            isItYou: { await AppDelegate.isItYou("mark \($0) \($0 == 1 ? "pattern" : "patterns") Safe") },
            refusals: { [weak self] keys in
                guard let self else { return [:] }
                let entries = keys.compactMap { self.signatures.entry($0) }
                var out = await self.workloadRefusals(entries, contexts: await self.workloadContexts(entries), strict: true)
                // Gone, or decided meanwhile by you or a rule.
                for key in keys where self.signatures.entry(key) == nil || self.signatures.status(forKey: key) != .unclassified { out[key] = "it was decided meanwhile" }
                return out
            },
            mark: { [weak self] in self?.markWorkload($0, .safe, note: $1) ?? {} },
            decide: { [weak self] key, status, note in
                guard let self, self.signatures.entry(key) != nil, self.signatures.status(forKey: key) == .unclassified else { return nil }
                return self.markWorkload([key], status, note: note)
            },
            show: { [weak self] in _ = self?.highlight(.patternKeys($0)) },
            open: { [weak self] in self?.openComposer() })
    }

    /// Patterns ▸ Pattern Composer… (⇧⌘P), the assistant's card, Selection in the menu bar. One window, kept with what is in it.
    @objc func openComposer() {
        composer.settle(assistant.settings)
        if composer.stage == .describe { composer.count() }
        let window = composerWindow ?? SecondaryWindow.make(title: "Pattern Composer", size: NSSize(width: 880, height: 700),
                                                            minSize: NSSize(width: 720, height: 560)) { close in
            PatternComposerView(composer: composer, close: close)
        }
        if composerWindow == nil {
            composerWindow = window
            // Closed while it works: nothing is marked behind your back.
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.composer.stop() }
            }
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func undecided() -> [SignatureEntry] { signatures.allEntries.filter { signatures.status(forKey: $0.id) == .unclassified } }

    private func findWorkload(_ purpose: String, terms: [String]) async -> WorkloadProposal {
        let new = undecided()
        let found = await Task.detached(priority: .userInitiated) {
            new.filter { WorkloadRules.matches($0, terms) }.sorted { ($0.count, $0.id) > ($1.count, $1.id) }
        }.value
        let looked = Array(found.prefix(WorkloadRules.most * 3))
        var refused = await workloadRefusals(looked, contexts: [:])
        var out = WorkloadProposal(purpose: purpose)
        let fine = looked.filter { refused[$0.id] == nil }
        let shown = Array(fine.prefix(WorkloadRules.most))
        // What started it and its command line can still speak against one.
        let contexts = await workloadContexts(shown)
        refused.merge(await workloadRefusals(shown, contexts: contexts)) { $1 }
        // Your own history speaks first: what you stopped or went back on is yours to decide again, one by one.
        let precedents = WorkloadRules.precedents(signatures.allEntries.filter(Decision.isYours))
        let history = DecisionHistory(decisions.decisions)
        var notes: [String: String] = [:]
        for e in shown where refused[e.id] == nil {
            let said = WorkloadRules.history(e, precedents, history)
            if let left = said.left { refused[e.id] = left } else if let note = said.note { notes[e.id] = note }
        }
        out.items = shown.filter { refused[$0.id] == nil }.map { e in
            let path = SignatureStore.subjectPath(e)
            // The second check reads your precedent too: it can say a list goes against what you decided.
            let facts = TriagePrompt.pattern(e, context: contexts[e.id]) + (notes[e.id].map { "\nThe person's own decisions: \($0)." } ?? "")
            return .init(id: e.id, kind: e.kind, program: displayProcessName(e.process), pattern: e.pattern, does: RuleText.does(kind: e.kind, pattern: e.pattern),
                         signer: SignatureBuilder.isSealedSystem(path) ? "Apple" : SigningCache.shared.identity(path)?.label ?? "",
                         count: e.count, facts: facts, path: path, precedent: notes[e.id])
        }
        // Backed by your own decisions first: the ones you are surest to approve lead the list.
        out.items.sort { ($0.precedent != nil ? 1 : 0, $0.count) > ($1.precedent != nil ? 1 : 0, $1.count) }
        out.left = looked.compactMap { e in
            refused[e.id].map { .init(id: e.id, program: displayProcessName(e.process), pattern: e.pattern, why: $0) }
        }
        out.more = fine.count - shown.count + found.count - looked.count
        return out
    }

    /// Each one searches the recorded launches, so the window gets its turn in between.
    private func workloadContexts(_ entries: [SignatureEntry]) async -> [String: TriageContext] {
        var out: [String: TriageContext] = [:]
        for e in entries {
            out[e.id] = triageContext(for: e)
            await Task.yield()
        }
        return out
    }

    /// Signatures are read from the disk, away from the main thread: one look can take a while for a large program.
    /// `strict` checks each whole program against its signature now, instead of trusting the last check.
    private func workloadRefusals(_ entries: [SignatureEntry], contexts: [String: TriageContext], strict: Bool = false) async -> [String: String] {
        let stories = signatures.inUse()
        let work = entries.map { ($0, contexts[$0.id], stories.contains($0.id)) }
        return await Task.detached(priority: .userInitiated) {
            var out: [String: String] = [:], known: [String: CodeOrigin] = [:]
            func code(_ path: String) -> CodeOrigin {
                if let k = known[path] { return k }
                // Not `CodeOrigin.onDisk`: that may answer from before the file changed.
                var id = SigningCache.shared.identity(path)
                if strict, id?.signed == true, !SignatureBuilder.isSealedSystem(path) { id?.valid = SigningCache.validateNow(path) ?? false }
                let origin = CodeOrigin.origin(path, identity: id)
                known[path] = origin
                return origin
            }
            for (e, context, inStory) in work {
                let path = SignatureStore.subjectPath(e), subject = code(path), starter = e.kind == .exec ? code(e.exampleParent) : nil
                let facts = WorkloadRules.Facts(code: subject, starter: starter,
                                                replaced: SigningCache.shared.swapReason(path) ?? (e.kind == .exec ? SigningCache.shared.swapReason(e.exampleParent) : nil),
                                                inStory: inStory,
                                                warnings: TriagePrompt.warningSigns(e, context: context))
                out[e.id] = WorkloadRules.refusal(e, facts)
            }
            return out
        }.value
    }

    /// Recorded as yours, each in the decision log. The way back gives each what it had, unless it was decided again.
    private func markWorkload(_ keys: [String], _ status: SignatureStatus, note: String) -> () -> Void {
        let was = keys.compactMap { signatures.entry($0) }.filter { signatures.status(forKey: $0.id) == .unclassified }
        signatures.set(status, keys: was.map(\.id), note: note)
        return { [weak self] in for e in was { self?.signatures.takeBack(to: e, from: status, note: "taken back in Pattern Composer") } }
    }

    /// Touch ID, Apple Watch or your password, asked by macOS in its own window. No answer, or no way to ask, is no.
    static func isItYou(_ reason: String) async -> Bool {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return false }
        return await withCheckedContinuation { c in
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in c.resume(returning: ok) }
        }
    }

    static var hasTouchID: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }
}
