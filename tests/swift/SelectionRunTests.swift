import AppKit
import Testing
@testable import Hostwatch

/// Several selected rows are one block: joined in the middle, a gap and round corners only at the run's ends.
@Suite struct SelectionRunTests {
    let row = NSRect(x: 0, y: 0, width: 400, height: 40)

    @Test func middleRowsJoin() {
        let middle = SelectionRun(top: false, bottom: false).rect(in: row)
        #expect(middle.minY == 0 && middle.height == 40)                 // touches the rows above and below
        let first = SelectionRun(top: true, bottom: false).rect(in: row)
        #expect(first.height == 39 && first.minY == 0)
        #expect(middle.minX == 6 && middle.width == 388)                  // inset as the single row's lens
    }

    @Test func onlyTheEndsAreRound() {
        let r = NSRect(x: 0, y: 0, width: 100, height: 40)
        let square = SelectionRun(top: false, bottom: false).path(r)
        #expect(square.contains(NSPoint(x: 0.5, y: 0.5)) && square.contains(NSPoint(x: 99.5, y: 39.5)))
        let ends = SelectionRun(top: true, bottom: true).path(r)
        #expect(!ends.contains(NSPoint(x: 0.5, y: 0.5)) && !ends.contains(NSPoint(x: 99.5, y: 39.5)))
    }

    /// The outline goes down both sides of every row, and across only where the run starts or ends: rows join.
    @Test func theOutlineCrossesOnlyAtTheEnds() {
        let r = NSRect(x: 0, y: 0, width: 100, height: 40)
        let middle = SelectionRun(top: false, bottom: false).outline(r).bounds
        #expect(middle.minX == 0 && middle.maxX == 100 && middle.minY == 0 && middle.maxY == 40)
        let parts = { (run: SelectionRun) -> Int in
            let p = run.outline(r)
            return (0..<p.elementCount).filter { p.element(at: $0) == .moveTo }.count
        }
        #expect(parts(SelectionRun(top: false, bottom: false)) == 2)        // two sides, nothing across
        #expect(parts(SelectionRun(top: true, bottom: true)) == 1)          // one line round the whole row
    }
}
