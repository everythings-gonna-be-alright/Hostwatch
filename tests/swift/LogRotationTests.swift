import Foundation
import Testing
@testable import Hostwatch

@Suite struct LogRotationTests {
    private func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("log-rotation-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func shiftKeepsThreeOldLogsAndDropsTheOldest() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = dir.appendingPathComponent("agent.log").path
        for n in 1...5 {
            try "run \(n)\n".write(toFile: log, atomically: false, encoding: .utf8)
            #expect(LogRotation.shift(log, keep: 3))
        }
        func read(_ suffix: String) -> String? { try? String(contentsOfFile: log + suffix, encoding: .utf8) }
        #expect(read("") == nil)
        #expect(read(".1") == "run 5\n")
        #expect(read(".2") == "run 4\n")
        #expect(read(".3") == "run 3\n")
        #expect(read(".4") == nil)
    }

    @Test func shiftWithoutALogDoesNothing() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(!LogRotation.shift(dir.appendingPathComponent("agent.log").path))
    }

    @Test func aRotatedLogIsReadFromItsStart() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("agent.log")
        try "old line\nnew line\n".write(to: url, atomically: false, encoding: .utf8)
        #expect(LogRotation.text(of: url, since: 9) == "new line\n")
        try "fresh\n".write(to: url, atomically: false, encoding: .utf8)
        #expect(LogRotation.text(of: url, since: 9) == "fresh\n")
    }

    @Test func theCollectorsOwnLogMovesAsideAndANewOneTakesItsPlace() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = dir.appendingPathComponent("agent.log").path
        let savedOut = dup(1), savedErr = dup(2)
        let fd = open(log, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        try #require(savedOut >= 0 && savedErr >= 0 && fd >= 0)
        fflush(stdout)
        dup2(fd, 1); dup2(fd, 2); close(fd)
        _ = "before\n".withCString { write(1, $0, strlen($0)) }
        LogRotation.rotateStandardOutput(limit: 0, keep: 3)
        _ = "after\n".withCString { write(2, $0, strlen($0)) }
        dup2(savedOut, 1); dup2(savedErr, 2); close(savedOut); close(savedErr)
        #expect(try String(contentsOfFile: log + ".1", encoding: .utf8).contains("before"))
        #expect(try String(contentsOfFile: log, encoding: .utf8) == "after\n")
    }
}
