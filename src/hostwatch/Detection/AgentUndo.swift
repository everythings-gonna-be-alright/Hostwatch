import Foundation

/// Something you did to a finding, and how to take it back: the line under Needs a Look and ⌘Z.
@MainActor
final class AgentAct: Identifiable {
    let session: Int
    /// "Marked fine".
    let words: String
    /// After "Undo" in the Edit menu: "Fine".
    let name: String
    fileprivate let back: () -> Void

    init(session: Int, words: String, name: String, back: @escaping () -> Void) {
        self.session = session
        self.words = words
        self.name = name
        self.back = back
    }
}

/// The acts you can still take back. ⌘Z goes through the window's own undo, so it stays in order with your typing.
@MainActor
final class AgentUndo: ObservableObject {
    /// Offered on screen for a while. ⌘Z still takes it back after.
    @Published private(set) var offered: AgentAct?
    /// The main window's, set by the app.
    var manager: () -> UndoManager? = { nil }
    static let offeredFor: Duration = .seconds(10)
    static let limit = 50
    /// Held here: the undo manager doesn't keep what it points at.
    private var acts: [AgentAct] = []

    func did(_ act: AgentAct) {
        acts.append(act)
        if acts.count > Self.limit { manager()?.removeAllActions(withTarget: acts.removeFirst()) }
        if let m = manager() {
            m.registerUndo(withTarget: act) { [weak self] act in MainActor.assumeIsolated { self?.takeBack(act) } }
            m.setActionName(act.name)
        }
        offered = act
        Task { [weak self] in
            try? await Task.sleep(for: Self.offeredFor)
            if self?.offered === act { self?.offered = nil }
        }
    }

    /// Once only, from the button or from ⌘Z.
    func takeBack(_ act: AgentAct) {
        guard let i = acts.firstIndex(where: { $0 === act }) else { return }
        acts.remove(at: i)
        if offered === act { offered = nil }
        if let m = manager(), !m.isUndoing { m.removeAllActions(withTarget: act) }
        act.back()
    }
}
