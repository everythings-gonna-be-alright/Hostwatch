import CryptoKit
import Foundation

/// A notice from Hostwatch's developer to everyone running it, for a serious security problem (ADR 0027). Text and
/// nothing more: no links, images, Markdown or actions, and shown only when signed with the developer's key.
struct UrgentNotice: Equatable, Sendable {
    var id: String
    var title: String
    var body: String
    /// Shown only to versions older than this one (the fixed release), when set.
    var below: String?
    /// Not shown after this day, when set.
    var until: Date?

    func applies(version: String, now: Date = Date()) -> Bool {
        if let below, !Version.isNewer(below, than: version) { return false }
        if let until, now > until { return false }
        return true
    }
}

/// NOTICE.txt in the public repository:
///
///     Hostwatch notice
///     id: 2026-12-03-a
///     below: 0.26.1                 (optional)
///     until: 2027-01-31             (optional)
///     signature: <base64 Ed25519>
///
///     The title, one line
///     The text, plain lines.
///
/// The signature covers every line but its own. Anything else in the file (another field, a control or invisible
/// character, too much text) and nothing is shown: the signing command checks the same rules first.
enum NoticeFormat {
    static let magic = "Hostwatch notice"
    static let maxBytes = 8192, maxTitle = 120, maxBody = 3000, maxLines = 40

    /// The developer's public key (Ed25519, raw, base64). Its private half is in the developer's Keychain
    /// (`Hostwatch --notice-key`): a notice from anyone else, the repository's other writers included, is ignored.
    static let publicKey = "Gz8L4UJgO0+LTX8U5yLd7DdFdqCq/oL6o/0VMPtxXYk="

    enum Problem: Error, Equatable, CustomStringConvertible {
        case tooLarge, notText, notANotice, field(String), noID, unsigned, badSignature, noTitle, tooLong

        var description: String {
            switch self {
            case .tooLarge: "the file is larger than \(NoticeFormat.maxBytes) bytes"
            case .notText: "the file has characters other than plain text"
            case .notANotice: "the first line isn't \"\(NoticeFormat.magic)\""
            case .field(let line): "unknown or malformed line \"\(line.prefix(40))\""
            case .noID: "no id"
            case .unsigned: "no signature"
            case .badSignature: "the signature doesn't match the developer's key"
            case .noTitle: "no title"
            case .tooLong: "the title or text is too long"
            }
        }
    }

    struct Parsed {
        var notice: UrgentNotice
        var signature: Data?
        /// What the signature covers.
        var signed: Data
    }

    /// The notice in a file, checked for shape but not for its signature.
    static func parse(_ data: Data) throws -> Parsed {
        guard data.count <= maxBytes else { throw Problem.tooLarge }
        guard let raw = String(data: data, encoding: .utf8) else { throw Problem.notText }
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n")
        guard isPlainText(text) else { throw Problem.notText }
        var lines = text.components(separatedBy: "\n")
        guard lines.first?.trimmingCharacters(in: .whitespaces) == magic else { throw Problem.notANotice }
        var notice = UrgentNotice(id: "", title: "", body: "")
        var signature: Data?
        var signatureLine: Int?
        var i = 1
        while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
            let line = lines[i]
            guard let colon = line.firstIndex(of: ":") else { throw Problem.field(line) }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "id" where value.count <= 64 && !value.isEmpty
                && value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }):
                notice.id = value
            case "below" where !value.isEmpty && value.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }):
                notice.below = value
            case "until":
                guard let day = day(value) else { throw Problem.field(line) }
                notice.until = day
            case "signature":
                guard let sig = Data(base64Encoded: value), sig.count == 64 else { throw Problem.field(line) }
                signature = sig; signatureLine = i
            default: throw Problem.field(line)
            }
            i += 1
        }
        guard !notice.id.isEmpty else { throw Problem.noID }
        let words = lines[min(i, lines.count)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let title = words.prefix { $0 != "\n" }.trimmingCharacters(in: .whitespaces)
        let body = words.dropFirst(title.isEmpty ? 0 : words.prefix { $0 != "\n" }.count)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw Problem.noTitle }
        guard title.count <= maxTitle, body.count <= maxBody, body.split(separator: "\n", omittingEmptySubsequences: false).count <= maxLines
        else { throw Problem.tooLong }
        notice.title = title
        notice.body = body
        if let signatureLine { lines.remove(at: signatureLine) }
        let signed = Data(lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        return Parsed(notice: notice, signature: signature, signed: signed)
    }

    /// The notice, if the file is well formed and signed with `key`.
    static func verify(_ data: Data, key: String = publicKey) throws -> UrgentNotice {
        let parsed = try parse(data)
        guard let signature = parsed.signature else { throw Problem.unsigned }
        guard let raw = Data(base64Encoded: key), let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
              pub.isValidSignature(signature, for: parsed.signed) else { throw Problem.badSignature }
        return parsed.notice
    }

    /// The file with its signature line added after the header (the signing command).
    static func sign(_ data: Data, with key: Curve25519.Signing.PrivateKey) throws -> String {
        let parsed = try parse(data)
        guard parsed.signature == nil else { throw Problem.field("signature: (already signed)") }
        let signature = try key.signature(for: parsed.signed)
        var lines = String(decoding: parsed.signed, as: UTF8.self).components(separatedBy: "\n")
        let headerEnd = lines.firstIndex { $0.trimmingCharacters(in: .whitespaces).isEmpty } ?? lines.count
        lines.insert("signature: \(signature.base64EncodedString())", at: headerEnd)
        return lines.joined(separator: "\n") + "\n"
    }

    /// Letters, numbers, punctuation, symbols, spaces and line breaks. Not control characters, invisible formatting
    /// (direction overrides that make text read differently than it is, zero-width joiners), private-use or unassigned
    /// code points.
    static func isPlainText(_ s: String) -> Bool {
        s.unicodeScalars.allSatisfy { u in
            if u == "\n" || u == "\t" { return true }
            switch u.properties.generalCategory {
            case .control, .format, .privateUse, .surrogate, .unassigned, .lineSeparator, .paragraphSeparator: return false
            default: return true
            }
        }
    }

    /// "2027-01-31": the end of that day, UTC.
    private static func day(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s).map { $0.addingTimeInterval(86_399) }
    }
}
