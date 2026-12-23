import Foundation

/// A program held again while its question waits, the same pattern the same way: one question, and its answer settles
/// every hold. A build or an agent opens the same files many times a second, and each hold used to be a card of its
/// own, answered one by one or blocked when time ran out.
extension ProtectionMonitor {
    /// The waiting question this hold repeats, if any. A secret only repeats a question about the same file: an answer
    /// about one key says nothing about the next.
    func question(repeatedBy ask: ProtectionAsk) -> Int? {
        guard !ask.event.signatureKey.isEmpty else { return nil }         // not judged yet: nothing to compare
        return prompts.first { $0.area == ask.area && $0.event.signatureKey == ask.event.signatureKey
            && $0.op == ask.op && $0.escapes == ask.escapes && $0.projectsHere == ask.projectsHere
            && ($0.event.target == ask.event.target || !Self.isSecret($0.event) && !Self.isSecret(ask.event)) }?.id
    }

    /// Joins a waiting question: its card counts one more and names the file, and its answer settles this hold too.
    func join(_ ask: ProtectionAsk, to id: Int) {
        repeats[id, default: []].append(ask)
        guard let i = prompts.firstIndex(where: { $0.id == id }) else { return }
        prompts[i].repeats += 1
        let file = ask.event.target
        if ask.area == .files, file != prompts[i].event.target, !prompts[i].alsoFiles.contains(file) { prompts[i].alsoFiles.append(file) }
    }

    /// The repeats of a question, settled as it was: `allow`, and how long the collector may reuse the answer.
    func settleRepeats(of id: Int, allow: Bool, reuse: TimeInterval = 0) {
        for ask in repeats.removeValue(forKey: id) ?? [] {
            if ask.reactive { engine.release(pid: ask.event.pid, path: Self.subject(ask.event), stop: !allow) }
            else { answer?(ask.id, allow, reuse) }
        }
    }

    /// The question ran out of time: a program Hostwatch paused goes on, as its question's does. The collector
    /// decides the ones it holds by the mode when their own time runs out.
    func expireRepeats(of id: Int) {
        for ask in repeats.removeValue(forKey: id) ?? [] where ask.reactive {
            engine.release(pid: ask.event.pid, path: Self.subject(ask.event), stop: false)
        }
    }

    /// The collector let a repeat go because no quick answer came: it waits paused, as a question would.
    /// False when `id` isn't a repeat.
    func repeatLate(id: Int, pid: Int) -> Bool {
        guard let (leader, i) = repeats.lazy.compactMap({ l, asks in asks.firstIndex { $0.id == id && !$0.reactive }.map { (l, $0) } }).first
        else { return false }
        if engine.pause(pid: pid, path: Self.subject(repeats[leader]![i].event)) { repeats[leader]![i].reactive = true }
        else { wentOn(repeats[leader]!.remove(at: i)) }
        return true
    }

    /// Hostwatch is quitting, or the area stopped enforcing: every repeat it paused goes on.
    func releaseRepeats(where match: (Int) -> Bool = { _ in true }) {
        for id in repeats.keys where match(id) { settleRepeats(of: id, allow: true) }
    }
}

extension ProtectionMonitor {
    /// The program whose card decides for this one: itself, or an identical copy with a card of its own (the same name
    /// and code hash, ADR 0048). esbuild in each project's node_modules is one tool, allowed in a folder once.
    func cardProgram(_ program: String) -> String {
        guard program.hasPrefix("/"), AppFileRulesList.rules(for: program, in: appFiles) == nil else { return program }
        let name = (program as NSString).lastPathComponent
        let copies = appFiles.map(\.app).filter { !$0.hasSuffix(".app") && ($0 as NSString).lastPathComponent == name }
        guard !copies.isEmpty, let mine = codeHash(program) else { return program }
        return copies.first { codeHash($0) == mine } ?? program
    }
}
