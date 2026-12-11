import Foundation
import Security

/// Hostwatch Voice runs from a copy beside Hostwatch's data, not from inside the app. macOS counts a program inside an
/// app as that app, so it would look for the microphone right on Hostwatch, which must never have one, and refuse
/// without asking. source: docs/adr/0038-voice.md
enum VoiceCopy {
    static let name = "Hostwatch Voice.app"
    static let program = "Contents/MacOS/Hostwatch Voice"

    /// The copy to run, made or replaced when it isn't exactly what this build carries. Checked before every start:
    /// another program of yours can write there. Reads all of it, so never on the main thread.
    static func ready(from original: URL, in folder: URL = AppPaths.support) -> String? {
        let copy = folder.appendingPathComponent(name, isDirectory: true), files = FileManager.default
        if !isSame(copy, as: original) {
            let fresh = folder.appendingPathComponent(".voice-\(UUID().uuidString).app", isDirectory: true)
            defer { try? files.removeItem(at: fresh) }
            do {
                try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                try files.copyItem(at: original, to: fresh)
                guard isSame(fresh, as: original) else { return nil }
                approve(fresh)
                if (try? files.attributesOfItem(atPath: copy.path)) != nil { try files.removeItem(at: copy) }
                try files.moveItem(at: fresh, to: copy)
            } catch { return nil }
        }
        return copy.appendingPathComponent(program).path
    }

    /// Whole, signed by the same signer, and the same build.
    static func isSame(_ copy: URL, as original: URL) -> Bool {
        guard let mine = signature(original), let its = signature(copy), mine.hash == its.hash else { return false }
        return AgentSocket.isIntactCopy(copy, requirement: mine.requirement)
    }

    /// The download mark goes: you let the app run with this program in it, and it was just found unchanged. With the
    /// mark macOS would stop the copy as a download nobody opened.
    private static func approve(_ app: URL) {
        let inside = (FileManager.default.enumerator(atPath: app.path)?.compactMap { $0 as? String } ?? []).map { app.path + "/" + $0 }
        for path in [app.path] + inside { removexattr(path, "com.apple.quarantine", XATTR_NOFOLLOW) }
    }

    private static func signature(_ app: URL) -> (hash: Data, requirement: SecRequirement)? {
        var code: SecStaticCode?, facts: CFDictionary?, requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, [], &facts) == errSecSuccess,
              let hash = (facts as? [String: Any])?[kSecCodeInfoUnique as String] as? Data,
              SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess, let requirement else { return nil }
        return (hash, requirement)
    }
}
