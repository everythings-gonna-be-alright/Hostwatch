import Foundation
import Testing
@testable import Hostwatch

/// The iOS Simulator is not a download: its iOS system is mounted under CoreSimulator/Volumes, and Xcode signs the
/// apps it installs there ad-hoc. Both turned a Simulator session into a story of dozens of "suspicious" steps.
@Suite struct SimulatorNoise {
    static let runtime = "/Library/Developer/CoreSimulator/Volumes/iOS_22F77/Library/Developer/CoreSimulator/Profiles/Runtimes/"
        + "iOS 18.5.simruntime/Contents/Resources/RuntimeRoot/usr/libexec/gamecontrollerd"
    static let app = AppPaths.userHome + "/Library/Developer/CoreSimulator/Devices/07DBF9D0-D5BB-439B-97EE-BC4677AD4F7A/data/"
        + "Containers/Bundle/Application/54FA9EE6-66F9-49B8-96C9-C0CA3AFBCEAA/Hovir.app/Hovir"

    @Test func onlyAPathStartingWithVolumesIsAMountedDisk() {
        #expect(SignatureBuilder.onMountedVolume("/Volumes/Installer/Setup.app/Contents/MacOS/Setup"))
        #expect(!SignatureBuilder.onMountedVolume(Self.runtime))
    }

    @Test func simulatorAppsAreKnownByTheirPlace() {
        #expect(SignatureBuilder.isSimulatorApp(Self.app))
        #expect(!SignatureBuilder.isSimulatorApp(Self.runtime))
        #expect(!SignatureBuilder.isSimulatorApp(AppPaths.userHome + "/Downloads/Hovir.app/Hovir"))
        let adhoc = CodeIdentity(signed: true, adhoc: true)
        #expect(BaselinePolicy.buildGroup(Self.app, identity: adhoc) == "iOS Simulator apps")
        var downloaded = adhoc; downloaded.quarantined = true
        #expect(BaselinePolicy.buildGroup(Self.app, identity: downloaded) == nil)
    }

    @MainActor @Test func theSimulatorsDaemonsDontRunFromADownloadFolder() {
        let engine = StoryEngine(persistent: false)
        engine.liveLookups = false
        let daemon = exec(Self.runtime, pid: 742, ppid: 600, parent: "/sbin/xpcproxy_sim")
        #expect(!engine.ingest(daemon, decidedSafe: false).contains { $0.0 == .runFromDrop })
        let mounted = exec("/Volumes/Installer/Setup", pid: 743, ppid: 600, parent: "/bin/zsh")
        #expect(engine.ingest(mounted, decidedSafe: false).contains { $0.0 == .runFromDrop })
    }

    @Test func aSimulatorAppConnectingIsntAnUntrustedProgramByItself() {
        #expect(!DomainRegistry.untrustedProgram(Self.app))
        #expect(DomainRegistry.untrustedProgram("/Volumes/Installer/Setup"))
    }
}
