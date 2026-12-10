import Foundation
import Testing
@testable import Hostwatch

/// ADR 0030: reads inside a folder the project's own `.gitignore` leaves out are one pattern for that folder, whatever
/// made it. Writes and everything the project keeps stay as they were.
@Suite struct GeneratedFoldersTests {
    @Test func aGitignoreNamesTheFolders() {
        let rules = GeneratedFolders.rules(parsing: """
            # build output
            build/
            /DerivedData
            *.xcarchive
            Tools/appstore/shots/
            Vendor/*
            !Vendor/Readability/
            *
            .*
            **/tmp
            """)
        #expect(rules.map(\.parts) == [["build"], ["DerivedData"], ["*.xcarchive"], ["Tools", "appstore", "shots"],
                                       ["Vendor", "Readability"]])
        #expect(GeneratedFolders.generated(["build", "dd", "Build", "Products"], rules: rules) == "build")
        #expect(GeneratedFolders.generated(["App", "build", "x"], rules: rules) == "App/build")           // at any depth
        #expect(GeneratedFolders.generated(["App", "DerivedData"], rules: rules) == nil)                 // only at the top
        #expect(GeneratedFolders.generated(["Tools", "appstore", "shots", "a"], rules: rules) == "Tools/appstore/shots")
        #expect(GeneratedFolders.generated(["Out.xcarchive", "Products"], rules: rules) == "Out.xcarchive")
        #expect(GeneratedFolders.generated(["Sources", "App"], rules: rules) == nil)                     // what it keeps
        #expect(GeneratedFolders.generated(["Vendor", "Readability"], rules: rules) == nil)
        // A folder the project leaves out but takes something in it back: only part of it is generated.
        let back = GeneratedFolders.rules(parsing: "/out\n!/out/keep/")
        #expect(GeneratedFolders.generated(["out", "a"], rules: back) == nil)
    }

    @Test func aToolsReadsOfABuildAreOnePattern() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("hw-gen-\(UUID().uuidString)")
        let repo = root.appendingPathComponent("code/apps/shop")
        let products = repo.appendingPathComponent("build/dd/Build/Products/Release-iphoneos/Shop.app/en.lproj")
        try FileManager.default.createDirectory(at: products, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: repo.appendingPathComponent("Sources/App"), withIntermediateDirectories: true)
        try Data().write(to: repo.appendingPathComponent(".git"))
        try Data("build/\n.build/\n".utf8).write(to: repo.appendingPathComponent(".gitignore"))
        defer { try? FileManager.default.removeItem(at: root) }
        let codesign = "/usr/bin/codesign", norm = SignatureBuilder.normalize(repo.path)

        let a = file(codesign, pid: 1, "r", products.appendingPathComponent("Main.strings").path)
        let b = file(codesign, pid: 1, "r", repo.appendingPathComponent("build/simduo/Build/Products/Debug/Shop.app/Info.plist").path)
        #expect(a.signaturePattern == "r \(norm)/build/**")
        #expect(a.signatureKey == b.signatureKey)
        #expect(!SignatureBuilder.isTooWide(filePattern: a.signaturePattern))
        #expect(file("/bin/zsh", pid: 2, "r", products.appendingPathComponent("x").path).signaturePattern == "r \(norm)/build/**")
        // What the project keeps, and every write, stay as they were.
        #expect(!file(codesign, pid: 1, "r", repo.appendingPathComponent("Sources/App/main.swift").path).signaturePattern.contains("/build/**"))
        #expect(!file(codesign, pid: 1, "w", products.appendingPathComponent("x").path).signaturePattern.contains("/build/**"))
    }
}

/// ADR 0030: Apple's own code outside the sealed volume counts as Apple by its certificate chain, and the iOS
/// Simulator's services are one pattern.
@Suite struct AppleCodeTests {
    @Test func appleToolsWithATeamIDAreApple() throws {
        // Command Line Tools: signed "Software Signing" with Apple's team ID, as Xcode's tools are. Where tests build.
        let tool = "/Library/Developer/CommandLineTools/usr/bin/swift-frontend"
        try #require(FileManager.default.fileExists(atPath: tool))
        let id = SigningCache.inspect(tool)
        #expect(id.apple && id.teamID == "59GAB85EFG")
        #expect(SigningCache.inspect("/usr/bin/true").apple)
        // A script is no one's code.
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("hw-apple-\(UUID().uuidString).sh")
        try Data("#!/bin/sh\n".utf8).write(to: script)
        defer { try? FileManager.default.removeItem(at: script) }
        #expect(!SigningCache.inspect(script.path).apple)
    }

    let runtime = "/private/var/run/com.apple.security.cryptexd/mnt/com.apple.iPhoneOS.SimulatorRuntime-v24.2.8117.0.My8ksa"
        + "/Library/Developer/CoreSimulator/Profiles/Runtimes/iOS 27.2.simruntime/Contents/Resources/RuntimeRoot"

    @Test func theSimulatorsServicesAreOnePattern() {
        let proxy = runtime + "/usr/libexec/xpcproxy_sim", daemon = runtime + "/usr/libexec/trustd"
        #expect(SimulatorSystem.runtimeRoot(daemon) == runtime)
        #expect(SimulatorSystem.isService(parent: proxy, target: daemon, apple: { _ in true }))
        #expect(!SimulatorSystem.isService(parent: proxy, target: daemon, apple: { $0 != daemon }))     // a rebuilt one
        #expect(!SimulatorSystem.isService(parent: proxy, target: runtime + "/bin/sh", apple: { _ in true }))
        #expect(!SimulatorSystem.isService(parent: proxy, target: "/usr/libexec/trustd", apple: { _ in true }))
        #expect(!SimulatorSystem.isService(parent: runtime + "/usr/libexec/trustd", target: daemon, apple: { _ in true }))
        // The runtime's random mount name is one name in patterns.
        let other = daemon.replacingOccurrences(of: "My8ksa", with: "Kclc4M").replacingOccurrences(of: "v24.2.8117.0", with: "v24.3.1.0")
        #expect(SignatureBuilder.normalize(daemon) == SignatureBuilder.normalize(other))
        #expect(SignatureBuilder.normalize(daemon).contains("SimulatorRuntime-<mount>/"))
    }
}
