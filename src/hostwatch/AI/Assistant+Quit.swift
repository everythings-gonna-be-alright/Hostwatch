import Foundation

/// "Close Chrome": the assistant puts a card in front of you with the processes as macOS describes them, and you quit
/// them with Touch ID. The model can't. source: docs/adr/0039-quit-from-chat.md
extension Assistant {
    struct Quit: Equatable {
        enum Phase { case waiting, confirming, closing, finished }
        struct Item: Equatable, Identifiable {
            enum State: Equatable { case open, closing, gone, stays, failed }
            var process: KernelProcess
            var name: String
            var state = State.open
            var id: Int32 { process.pid }
        }
        struct Refused: Equatable, Identifiable { var id: Int32; var name: String; var why: String }
        var items: [Item]
        var refused: [Refused] = []
        var phase = Phase.waiting
        var note: String?
        /// Still there after being asked: you may end them for good.
        var staying: [Item] { items.filter { $0.state == .stays } }
        var title: String {
            let gone = items.count { $0.state == .gone }, what = items.count == 1 ? items[0].name : "\(items.count) Processes"
            guard !items.isEmpty else { return "Nothing to Quit" }
            return phase == .finished && gone == items.count ? "\(what) Quit" : "Quit \(what)?"
        }
    }

    /// The app's side. Nothing is ended unless you said so to macOS.
    struct QuitHooks {
        var inspect: (Int32) -> KernelProcess? = KernelProcess.live
        var name: (KernelProcess) -> String = { $0.name }
        var isItYou: (_ reason: String) async -> Bool = { _ in false }
        /// Asks it to end, or with `force` ends it.
        var end: (_ p: KernelProcess, _ force: Bool) -> Bool = { _, _ in false }
        var log: (_ names: [String], _ force: Bool) -> Void = { _, _ in }
        /// How long one gets before it counts as staying.
        var patience: Duration = .seconds(6)
    }

    /// Runs the model's `quit_processes`: nothing ends by it.
    func proposeQuit(_ call: AssistantCall) -> Found {
        guard !words.isEmpty, !aboutRecord else { return Found(text: "Only the person can ask for this, in their own words.", failed: true) }
        guard let id = messages.last?.id, messages.last?.quit == nil else { return Found(text: "One card for one question. The person has it.", failed: true) }
        let pids = (call.values["pids"] as? [Any] ?? [call.values["pid"] as Any]).compactMap { ($0 as? NSNumber)?.intValue ?? Int($0 as? String ?? "") }
        guard !pids.isEmpty, pids.allSatisfy({ wasRead(number: $0) }) else {
            return Found(text: "Needs pids, a list of process ids you read in a result. Look the program up first.", failed: true)
        }
        guard let q = askToQuit(pids, in: id) else { return Found(text: "None of these runs any more. Look again.", failed: true) }
        return Found(text: (q.items.map { "- \($0.name), pid \($0.id): \($0.process.path)" } + q.refused.map { "- can't be quit here, \($0.why): \($0.name), pid \($0.id)" }).joined(separator: "\n")
                     + "\nThe person sees this on a card under your answer and quits them there with Touch ID. You can't. Nothing has ended yet.")
    }

    /// Puts the card under an answer, for the model or for your click on a row. Nil when none of them runs.
    @discardableResult func askToQuit(_ pids: [Int], in id: Message.ID) -> Quit? {
        if let now = messages.first(where: { $0.id == id })?.quit, now.phase == .confirming || now.phase == .closing { return nil }
        var seen: Set<Int32> = []
        let live = pids.compactMap { Int32(exactly: $0) }.filter { seen.insert($0).inserted }.compactMap(quitting.inspect)
        guard !live.isEmpty else { return nil }
        func name(_ p: KernelProcess) -> String { AssistantTools.plain(quitting.name(p), 60) }
        let allowed = live.filter { QuitRules.refusal($0) == nil }
        var q = Quit(items: QuitRules.roots(allowed, parent: quitting.inspect).prefix(QuitRules.most).map { .init(process: $0, name: name($0)) })
        q.refused = live.compactMap { p in QuitRules.refusal(p).map { .init(id: p.pid, name: name(p), why: $0) } }
        change(id) { $0.quit = q }
        return q
    }

    func dismissQuit(_ id: Message.ID) {
        change(id) { if $0.quit?.phase == .waiting || $0.quit?.phase == .finished { $0.quit = nil } }
    }

    /// Your button. First they're asked to end, so an app can offer to save. `force` is for those that stayed.
    func quit(_ id: Message.ID, force: Bool = false) {
        guard let q = messages.first(where: { $0.id == id })?.quit, q.phase == (force ? .finished : .waiting) else { return }
        let items = force ? q.staying : q.items
        guard !items.isEmpty else { return }
        change(id) { $0.quit?.phase = .confirming; $0.quit?.note = nil }
        let what = items.count == 1 ? items[0].name : "\(items.count) processes"
        Task { [weak self] in
            let yes = await self?.quitting.isItYou((force ? "force quit " : "quit ") + what) ?? false
            // The chat was cleared meanwhile: what you can't see any more isn't ended.
            guard let self, self.messages.contains(where: { $0.id == id && $0.quit?.phase == .confirming }) else { return }
            guard yes else {
                return self.change(id) { $0.quit?.phase = force ? .finished : .waiting; $0.quit?.note = "It wasn't confirmed, so nothing was closed." }
            }
            await self.end(items, force: force, in: id)
        }
    }

    private func end(_ items: [Quit.Item], force: Bool, in id: Message.ID) async {
        func set(_ pid: Int32, _ state: Quit.Item.State) {
            change(id) { m in if let i = m.quit?.items.firstIndex(where: { $0.id == pid }) { m.quit?.items[i].state = state } }
        }
        func here(_ p: KernelProcess) -> Bool { quitting.inspect(p.pid).map { QuitRules.isSame($0, p) } ?? false }
        change(id) { $0.quit?.phase = .closing }
        var asked: [Quit.Item] = []
        for item in items {
            // Looked at again right before: the list is older than your answer.
            guard here(item.process) else { set(item.id, .gone); continue }
            guard QuitRules.refusal(item.process) == nil, quitting.end(item.process, force) else { set(item.id, .failed); continue }
            set(item.id, .closing)
            asked.append(item)
        }
        if !asked.isEmpty { quitting.log(asked.map { "\($0.name) (\($0.id))" }, force) }
        let until = ContinuousClock.now + quitting.patience
        while !asked.isEmpty {
            for item in asked where !here(item.process) { set(item.id, .gone) }
            asked.removeAll { !here($0.process) }
            if asked.isEmpty || ContinuousClock.now >= until { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        for item in asked { set(item.id, .stays) }
        change(id) { $0.quit?.phase = .finished }
    }
}
