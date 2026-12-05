import Foundation
import Testing
@testable import Hostwatch

/// Every line in the collector's log starts with when it was written, and the app shows a failure without it.
@Suite struct CollectorLogStamp {
    @Test func stampIsLocalTimeToTheMillisecond() throws {
        let date = Date(timeIntervalSince1970: 1_796_000_000.4815)
        let stamp = Agent.stamp(date)
        #expect(stamp.wholeMatch(of: /\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3}/) != nil)
        #expect(stamp.hasSuffix(".481"))
        let local = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        #expect(stamp.hasPrefix(String(format: "%04d-%02d-%02d %02d:%02d:%02d", local.year!, local.month!, local.day!,
                                       local.hour!, local.minute!, local.second!)))
        #expect(Agent.stamp(Date(timeIntervalSince1970: 1_796_000_000.9999)).hasSuffix(".999"))    // never ".1000"
    }

    @Test func theAppShowsLinesWithoutTheirStamp() {
        let line = Agent.stamp() + " cannot start eslogger: denied"
        #expect(Agent.withoutStamp(line[...]) == "cannot start eslogger: denied")
        #expect(Agent.withoutStamp("eslogger: ERR_NOT_PERMITTED"[...]) == "eslogger: ERR_NOT_PERMITTED")   // eslogger's own
        #expect(Agent.withoutStamp(""[...]) == "")
    }
}
