import Foundation
import Testing
@testable import Hostwatch

/// Times as people say them, in this Mac's zone: a range "between 2 and 3 pm" must land on those hours.
@Suite struct TimeTextTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Kyiv")!; return c }
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 16, minute: 20))! }
    private func at(_ day: Int, _ h: Int, _ m: Int = 0, _ s: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m, second: s))! }
    private func read(_ text: String) -> Date? { TimeText.read(text, now: now, calendar: cal) }

    @Test func clockTimesAreLocalAndInThePast() {
        #expect(read("14:00") == at(11, 14) && read("14:05:30") == at(11, 14, 5, 30))
        #expect(read("3 pm") == at(11, 15) && read("3:30pm") == at(11, 15, 30) && read("12 am") == at(11, 0) && read("12 pm") == at(11, 12))
        #expect(read("18:00") == at(10, 18))                                  // not yet today: yesterday's
        #expect(read("yesterday 9:30") == at(10, 9, 30) && read("today 9 am") == at(11, 9))
        #expect(read("2026-12-09 14:00") == at(9, 14) && read("2026-12-09T14:00:15") == at(9, 14, 0, 15))
        #expect(read("2026-12-09") == at(9, 0))                              // a day starts at this Mac's midnight
    }

    @Test func theOldFormsStillWork() {
        #expect(read("30m") == now.addingTimeInterval(-1800) && read("today") == at(11, 0) && read("yesterday") == at(10, 0))
        #expect(read("2026-12-11T12:00:00Z") == Date(timeIntervalSince1970: 1_796_990_400))   // a zone given is kept
        #expect(read("25:00") == nil && read("13 pm") == nil && read("soon") == nil && read("") == nil)
    }
}
