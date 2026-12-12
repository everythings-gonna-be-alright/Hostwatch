import Testing
@testable import Hostwatch

/// SwiftPM's manifest runs from a temp folder on every first build: an ordinary launch when Apple's swift tool starts it.
@Suite struct SwiftPMManifestTests {
    let tmp = "/private/var/folders/m2/x/T/TemporaryDirectory.AbC123"
    let swift = "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift-build"

    @Test func appleSwiftStartingItsManifest() {
        #expect(SignatureBuilder.isSwiftPMManifest("\(tmp)/brant-manifest", parent: swift, parentIsApple: true))
    }

    @Test func anythingElseInTempStaysADropper() {
        #expect(!SignatureBuilder.isSwiftPMManifest("\(tmp)/brant-manifest", parent: swift, parentIsApple: false))       // a fake swift-build
        #expect(!SignatureBuilder.isSwiftPMManifest("\(tmp)/brant-manifest", parent: "/bin/zsh", parentIsApple: true))   // not swift
        #expect(!SignatureBuilder.isSwiftPMManifest("\(tmp)/miner", parent: swift, parentIsApple: true))                  // not a manifest
        #expect(!SignatureBuilder.isSwiftPMManifest("/tmp/x/brant-manifest", parent: swift, parentIsApple: true))         // not SwiftPM's folder
        #expect(!SignatureBuilder.isSwiftPMManifest("\(tmp)/-manifest", parent: swift, parentIsApple: true))
    }
}
