import AppKit
import SwiftUI

// Protection's questions (a launch or a protected file, held until you answer), in the shared question window
// (QuestionInbox): a burst is a deck of cards. They used to come one after another, each window rebuilt.

typealias ProtectionQuestionsPanel = QuestionInboxPanel<ProtectionAsk, ProtectionQuestions>

/// The launches and file accesses waiting for an answer, for the question window.
@MainActor final class ProtectionQuestions: QuestionInbox<ProtectionAsk> {
    let protection: ProtectionMonitor
    /// Who started a program, worked out once per question (it reads the history).
    let chain: (ActivityEvent) -> LaunchChainReport
    /// Paused the Ctrl+Z way from your shell: the card says how to bring it back after Allow.
    var shellPaused: (ProtectionAsk) -> Bool = { _ in false }
    private var chains: [Int: LaunchChainReport] = [:]
    private var expiry: Timer?

    init(protection: ProtectionMonitor, chain: @escaping (ActivityEvent) -> LaunchChainReport) {
        self.protection = protection
        self.chain = chain
    }

    /// Oldest first. What the AI is still checking isn't a question yet: it shows as a notice.
    override var waiting: [ProtectionAsk] { protection.prompts.filter { !$0.checking } }

    override func program(_ item: ProtectionAsk) -> String { item.event.proc }
    override func who(_ item: ProtectionAsk) -> String { item.event.name }
    override func title(_ item: ProtectionAsk) -> String {
        ProtectionPromptView.title(item, place: item.group.flatMap { protection.placeTitle(group: $0) })
    }
    override func answerOnce(_ ids: [Int], allow: Bool) { answer(ids, allow ? .allowOnce : .blockOnce) }

    /// Three or more waiting questions about files in one folder: one answer for them all, Allow letting each program
    /// into that folder (ADR 0049). Else a program's questions together, as for every question.
    override func batch(for item: ProtectionAsk, in waiting: [ProtectionAsk]) -> Batch? {
        guard let (folder, asks) = Self.burst(of: item, in: waiting, folders: protection.folderChoices(item),
                                              together: { protection.developerTool($0.event.proc) }) else {
            return super.batch(for: item, in: waiting)
        }
        let n = asks.count, programs = Set(asks.map(\.event.proc)).count
        let name = (folder as NSString).lastPathComponent, shown = AccessRules.display(folder, home: NSHomeDirectory())
        return Batch(ids: asks.map(\.id),
                     words: programs == 1 ? "\(n) files in \(name)" : "\(programs) programs in \(name)",
                     block: "Block All \(n) Once", allow: "Allow All in Folder",
                     allowHelp: "Let each of these programs read and change every file in \(shown) from now on",
                     folder: folder)
    }

    /// The narrowest of the question's folders that three or more waiting file questions fall in. A secret, and a
    /// program that shouldn't get a folder along with others (a shell, an interpreter, a download), keep their own
    /// question.
    static func burst(of item: ProtectionAsk, in waiting: [ProtectionAsk], folders: [String],
                      together: (ProtectionAsk) -> Bool = { _ in true }) -> (String, [ProtectionAsk])? {
        func joins(_ ask: ProtectionAsk) -> Bool {
            ask.area == .files && ask.op == .open && !ask.escapes && !ProtectionMonitor.isSecret(ask.event) && together(ask)
        }
        guard joins(item) else { return nil }
        for folder in folders {
            let inside = waiting.filter { joins($0) && AccessRules.covers(folder, $0.event.target) }
            if inside.count >= 3 { return (folder, inside) }
        }
        return nil
    }

    override func answerBatch(_ batch: Batch, allow: Bool) {
        guard let folder = batch.folder else { super.answerBatch(batch, allow: allow); return }
        answer(batch.ids, allow ? .allowFolder(folder) : .blockOnce)
    }

    override func card(_ item: ProtectionAsk) -> AnyView {
        AnyView(ProtectionPromptView(ask: item, chain: launchChain(item),
                                     place: item.group.flatMap { protection.placeTitle(group: $0) },
                                     fgHint: shellPaused(item), folders: protection.folderChoices(item),
                                     waits: { [weak protection] now in protection?.waitsForYou(item, now: now) ?? false },
                                     tools: item.projectsHere == nil ? protection.toolsOffer(item) : nil,
                                     allowTools: { [weak self] folder in self?.protection.allowTools(in: folder); self?.tidy() },
                                     projects: item.projectsHere.flatMap { id in protection.customPlaces.first { $0.id == id }?.name },
                                     trustProjects: { [weak self] in
                                         if let id = item.projectsHere { self?.protection.trustProjects(in: id) }
                                         self?.tidy()
                                     })
                                     { [weak self] choice in self?.answer([item.id], choice) })
    }

    func launchChain(_ ask: ProtectionAsk) -> LaunchChainReport {
        if let known = chains[ask.id] { return known }
        let report = chain(ask.event)
        chains[ask.id] = report
        return report
    }

    /// Answers each one still waiting: an Always answer may already have settled others of the same pattern.
    /// Several allowed together ask for Touch ID once, not once each.
    func answer(_ ids: [Int], _ choice: ProtectionMonitor.PromptAnswer) {
        let run: @MainActor (Bool) -> Void = { [weak self] confirmed in
            guard let self else { return }
            for id in ids where protection.prompts.contains(where: { $0.id == id }) {
                protection.respond(id, choice, confirmed: confirmed)
            }
            tidy()
        }
        guard choice.allows, ids.count > 1 else { run(false); return }
        protection.presence.then("let \(ids.count) programs go on") { run(true) }
    }

    override func tidy() {
        super.tidy()
        let live = Set(protection.prompts.map(\.id))
        chains = chains.filter { live.contains($0.key) }
    }

    /// Each question waits until its deadline (macOS gives Endpoint Security a few seconds), in front or behind it,
    /// or while you're answering the others (ADR 0049). One timer, for the next one due.
    func scheduleExpiry() {
        expiry?.invalidate()
        expiry = nil
        guard let next = protection.nextDue() else { return }
        let timer = Timer(timeInterval: max(0.05, next.timeIntervalSinceNow), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.expireDue() }
        }
        RunLoop.main.add(timer, forMode: .common)               // also while an alert or a menu is open
        expiry = timer
    }

    func expireDue(now: Date = Date()) {
        protection.tick(now: now)                              // a change calls back: the window and the timer follow
        scheduleExpiry()
    }
}
