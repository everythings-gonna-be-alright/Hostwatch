import Darwin
import Testing
@testable import Hostwatch

@Suite struct FileLimitTests {
    @Test func raisesLaunchdDefault() {
        #expect(FileLimit.target(current: 256, hard: rlim_t.max, perProcess: 245_760) == FileLimit.wanted)
    }

    @Test func staysUnderTheHardAndKernelLimits() {
        #expect(FileLimit.target(current: 256, hard: 1024, perProcess: 245_760) == 1024)
        #expect(FileLimit.target(current: 256, hard: rlim_t.max, perProcess: 4096) == 4096)
    }

    @Test func neverLowers() {
        #expect(FileLimit.target(current: 10_240, hard: rlim_t.max, perProcess: 245_760) == nil)
        #expect(FileLimit.target(current: 8192, hard: rlim_t.max, perProcess: 245_760) == nil)
    }
}
