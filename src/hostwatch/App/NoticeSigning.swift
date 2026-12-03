import CryptoKit
import Foundation
import Security

/// The developer's side of urgent notices (ADR 0027): the signing key in the login Keychain, and signing a draft.
///
///     Hostwatch --notice-key              makes the key once, prints its public half (NoticeFormat.publicKey)
///     Hostwatch --sign-notice draft.txt   prints the signed NOTICE.txt
enum NoticeSigning {
    static let keyFlag = "--notice-key"
    static let signFlag = "--sign-notice"
    private static let service = "Hostwatch urgent notice signing key"
    private static let account = "ed25519"

    static func runKey() -> Never {
        do {
            let key = try load() ?? create()
            print(key.publicKey.rawRepresentation.base64EncodedString())
            let matches = key.publicKey.rawRepresentation.base64EncodedString() == NoticeFormat.publicKey
            FileHandle.standardError.write(Data((matches ? "This is the key built into this Hostwatch.\n"
                : "Not the key built into this Hostwatch: put it in NoticeFormat.publicKey and release.\n").utf8))
            exit(0)
        } catch {
            fail("\(error)")
        }
    }

    static func runSign(_ path: String) -> Never {
        guard let draft = FileManager.default.contents(atPath: path) else { fail("can't read \(path)") }
        do {
            guard let key = try load() else { fail("no signing key in the Keychain: run Hostwatch \(keyFlag) first") }
            let signed = try NoticeFormat.sign(draft, with: key)
            // The same check every Hostwatch makes, with the key built into this one.
            let notice = try NoticeFormat.verify(Data(signed.utf8))
            FileHandle.standardError.write(Data("Signed \"\(notice.title)\" (id \(notice.id)). Commit it as NOTICE.txt at the root of the public repository.\n".utf8))
            print(signed, terminator: "")
            exit(0)
        } catch {
            fail("\(error)")
        }
    }

    private static func fail(_ why: String) -> Never {
        FileHandle.standardError.write(Data("Hostwatch: \(why)\n".utf8))
        exit(1)
    }

    private static func load() throws -> Curve25519.Signing.PrivateKey? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecReturnData as String: true]
        var out: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else { throw KeyError(status: status) }
        return try Curve25519.Signing.PrivateKey(rawRepresentation: data)
    }

    private static func create() throws -> Curve25519.Signing.PrivateKey {
        let key = Curve25519.Signing.PrivateKey()
        let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: account, kSecValueData as String: key.rawRepresentation,
                                   kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked]
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeyError(status: status) }
        return key
    }

    struct KeyError: Error, CustomStringConvertible {
        let status: OSStatus
        var description: String { "Keychain: \(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")" }
    }
}
