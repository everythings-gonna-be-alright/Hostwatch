import Foundation

/// When a connection question's Always Allow needs a word under it: it covers much more than this destination (an
/// app's "TCP internet:443" is any website), or it can't be offered at all. Everyday answers carry no line: the
/// buttons say enough. Pure, so every pattern form is tested.
enum AnswerScope {
    struct Lines: Equatable {
        /// Under Always Allow, only when it matters: "Slack may reach any website", or why it can't be allowed for good.
        var allow: String?
        /// Always Allow covers more than this destination: shown as a warning.
        var allowIsWide: Bool
        /// False for a program Hostwatch can't name: its pattern would cover every unnamed connection.
        var allowOffered: Bool
    }

    static let unknownAllow = "Only once: Hostwatch can't tell which program this is"

    /// - program: who asks ("curl", "Docker container"). - unknown: the program can't be named.
    /// - pattern: "TCP internet:443".
    static func lines(program: String, unknown: Bool, pattern: String) -> Lines {
        guard !unknown else { return Lines(allow: unknownAllow, allowIsWide: false, allowOffered: false) }
        let place = place(pattern)
        return Lines(allow: place.wide ? "\(program) may reach \(place.text)" : nil, allowIsWide: place.wide, allowOffered: true)
    }

    /// "TCP internet:443" → ("any website", wide). "TCP testua.com:80" → ("testua.com on port 80", not wide).
    static func place(_ pattern: String) -> (text: String, wide: Bool) {
        let rest = pattern.split(separator: " ", maxSplits: 1).last.map(String.init) ?? pattern
        guard let colon = rest.lastIndex(of: ":") else { return (rest, false) }
        let bucket = String(rest[..<colon]), port = String(rest[rest.index(after: colon)...])
        let on = portWords(port)
        switch bucket {
        case "internet":
            switch port {
            case "443": return ("any website", true)
            case "80": return ("any website without encryption (port 80)", true)
            case "53", "853": return ("any DNS server", true)
            case "123": return ("any time server", true)
            default: return ("any internet address\(on)", true)
            }
        case "lan": return ("any device on your network\(on)", true)
        case "loopback": return ("other programs on this Mac\(on)", false)
        case "link-local": return ("any nearby device\(on)", true)
        case "cgnat": return ("any address on your VPN or provider's network\(on)", true)
        case "multicast": return ("local broadcasts\(on)", true)
        case "any": return ("any address\(on)", true)
        default:
            if bucket.hasSuffix(".*.*") { return ("any address starting \(bucket.dropLast(4))\(on)", true) }
            if bucket.hasSuffix("::*") { return ("any address starting \(bucket.dropLast(2))\(on)", true) }
            let name = bucket.hasPrefix("name ") ? String(bucket.dropFirst(5)) : bucket
            return ("\(name)\(port == "443" ? "" : on)", false)
        }
    }

    /// " on port 80", nothing for a pattern that names no port.
    private static func portWords(_ port: String) -> String {
        switch port {
        case "": return ""
        case "ephemeral": return " on a high port"
        case "registered": return " on ports 1024 to 49151"
        default: return " on port \(port)"
        }
    }
}
