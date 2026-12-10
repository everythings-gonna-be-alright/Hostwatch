import Foundation

extension SignatureStore {
    /// Undo of a decision you just made: the status, who decided and the note as they were. Not when something decided
    /// it again since: a risk raised in between stands.
    func takeBack(to was: SignatureEntry, from set: SignatureStatus, note: String) {
        guard var e = entry(was.id), e.id == was.id, e.status == set, e.source == "you" else { return }
        (e.status, e.source, e.note, e.reopened) = (was.status, was.source, was.note, was.reopened)
        restore(e)
        onDecisionsChanged?([was.id])
        onYouSet?(was.status, [was.id], note, [was.id: set])
        onStatusSet?([was.id])
    }
}
