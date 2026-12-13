import Foundation
import Testing
@testable import Hostwatch

@Suite struct ProcessCostTests {
    static let sample = """
    Call graph:
        10 Thread_1
    Sort by top of stack, same collapsed (when >= 5):
            mach_msg2_trap  (in libsystem_kernel.dylib)        600
            __workq_kernreturn  (in libsystem_kernel.dylib)        200
            JSC::Interpreter::execute  (in JavaScriptCore)        120
            CA::Render::draw  (in QuartzCore)        40
            _platform_memmove  (in libsystem_platform.dylib)        40

    Binary Images:
    """

    static let vmmap = """
    REGION TYPE                           SIZE     SIZE     SIZE     SIZE     SIZE     SIZE     SIZE    COUNT (non-coalesced)
    ===========                        ======= ========    =====  ======= ========   ======    =====  =======
    IOSurface                            2800K    2608K    2208K     400K       0K    2608K      16K       15
    JS VM Reservations (reserved)         3.9G       0K       0K       0K       0K       0K       0K        1         reserved VM address space (unallocated)
    Malloc Small                        281.8M    46.9M    46.9M   146.1M       0K       0K    1440K      769         see MALLOC ZONE table below
    __TEXT                                1.6G   261.2M       0K       0K       0K       0K       0K     1387
    Stack                                11.7M     288K     256K     176K       0K       0K       0K        8
    ===========                        ======= ========    =====  ======= ========   ======    =====  =======
    TOTAL                               394.4G     1.0G    59.4M   313.2M       0K    11.9M    8960K    10471
    """

    @Test func busySamplesSayWhatTheCPUDoes() {
        let (shares, busy) = ProcessCost.cpu(fromSamples: [Self.sample])
        #expect(abs(busy - 0.2) < 0.001)                   // 200 of 1000 samples were working
        #expect(shares.first?.title == "Running JavaScript")
        #expect(abs((shares.first?.value ?? 0) - 0.6) < 0.001)
        #expect(shares.contains { $0.title == "Animating its interface" })
        #expect(!shares.contains { $0.title == "System calls" })      // waiting in the kernel is not work
    }

    @Test func memoryCountsDirtyAndCompressedByHolder() {
        let shares = ProcessCost.memory(fromVmmap: [Self.vmmap])
        let data = shares.first { $0.title == "Its working data" }
        #expect(data.map { abs($0.value - (46.9 + 146.1) * 1024 * 1024) < 1024 } == true)
        #expect(shares.first?.title == "Its working data")
        #expect(!shares.contains { $0.title == "Program code and libraries" })    // __TEXT is clean: nothing counted
        #expect(shares.contains { $0.title == "Graphics" })
    }

    @Test func sentencesNameTheBiggestParts() {
        var cost = ProcessCost()
        cost.cpu = [.init(title: "Running JavaScript", why: "", value: 0.6), .init(title: "Images", why: "", value: 0.2)]
        #expect(cost.cpuSentence == "Most of its CPU went to running javascript (60%) and images (20%).")
        #expect(cost.memorySentence == nil)
    }

    @Test func aRefusedSampleGivesNothing() {
        #expect(ProcessCost.cpu(fromSamples: ["sample: failed to examine process"]).shares.isEmpty)
        #expect(ProcessCost.memory(fromVmmap: [""]).isEmpty)
    }

    @Test func manyFilesInOnePlaceFoldIntoOneLine() {
        let home = "/Users/me"
        var p = BehaviorProfile(pid: 1, name: "evil", path: "/tmp/evil", home: home)
        for n in ["Cookies", "History", "Login Data"] {
            p.files[home + "/Library/Application Support/Google/Chrome/Default/" + n] = .init(ops: ["write"], count: 1)
        }
        let lines = p.highlights(home: home).filter { $0.text.contains("Chrome profile") }
        #expect(lines.count == 1)
        #expect(lines.first?.text == "Changed 3 files in Chrome profile, such as Cookies and History")
        #expect(lines.first?.level == .risky)
    }

    @Test func aBrowserInItsOwnProfileIsNoWarning() {
        let home = "/Users/me"
        var p = BehaviorProfile(pid: 1, name: "Google Chrome", path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", home: home)
        p.files[home + "/Library/Application Support/Google/Chrome/Default/Cookies"] = .init(ops: ["write"], count: 1)
        #expect(p.highlights(home: home).first { $0.text.contains("Chrome profile") }?.level == .info)
    }
}
