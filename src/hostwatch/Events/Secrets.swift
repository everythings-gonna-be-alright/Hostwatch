import Foundation

/// Masks passwords, tokens and keys in text. One set of rules for everything that leaves the process or
/// lands on disk: the collector masks command lines before they reach history, and every prompt is
/// masked right before it goes to an AI (Claude or the on-device model), whatever built it.
enum Secrets {
    static let historyMarker = "***"
    static let aiMarker = "[REDACTED]"

    /// Header and flag names whose value is a credential.
    private static let names = "password|passwd|passphrase|pwd|pass|token|secret|api[-_]?key|apikey|access[-_]?key|"
        + "private[-_]?key|client[-_]?secret|auth|authtoken|session|credentials?|sig|signature"

    /// (pattern, template). `M` in a template is replaced by the marker. Values stop at whitespace,
    /// quotes, `&` and backslashes, so masking inside JSON or a query string never eats a delimiter.
    private static let rules: [(String, String)] = [
        // Private key blocks.
        (#"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----"#, "M"),
        // Well-known token formats (prefix kept, so you can tell what it was).
        (#"\b(gh[pousr]_|github_pat_|glpat-|xox[abprs]-|xapp-|sk-ant-|sk-|[sr]k_(?:live|test)_|whsec_|ya29\.|AKIA|ASIA|AIza|npm_|hf_)[A-Za-z0-9_-]{8,}"#, "$1M"),
        // Webhook URLs: the path is the key.
        (#"(hooks\.slack\.com/(?:services|workflows|triggers)/)[A-Za-z0-9/_-]+"#, "$1M"),
        (#"(discord(?:app)?\.com/api/webhooks/[0-9]+/)[A-Za-z0-9_-]+"#, "$1M"),
        // JSON Web Tokens.
        (#"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}"#, "M"),
        // Authorization headers, and other credential headers and cookies.
        (#"(?i)((?:proxy-)?authorization:\s*(?:bearer|basic|token|digest)?\s*)[^\s'"\\]+"#, "$1M"),
        (#"(?i)((?:x-api-key|x-auth-token|x-access-token|api-key|cookie|set-cookie):\s*)[^'"\\\n]+"#, "$1M"),
        (#"(?i)\b(bearer)\s+[A-Za-z0-9._~+/=-]{8,}"#, "$1 M"),
        // URL credentials: scheme://user:password@ and scheme://longtoken@.
        (#"(?i)(\b[a-z][a-z0-9+.-]*://[^/\s:@'"]+:)[^@\s/'"]+@"#, "$1M@"),
        (#"(://)[A-Za-z0-9_-]{20,}@"#, "$1M@"),
        // name=value and name: value (also FOO_TOKEN=…, AWS_SECRET_ACCESS_KEY=…, ?token=… in URLs).
        (#"(?i)\b((?:[a-z0-9_]*[-_])?(?:"# + names + #")\s*[=:]\s*)[^\s'"&\\]+"#, "$1M"),
        // The same name glued to a prefix (PGPASSWORD=…). Only `=`, and only names no setting ends in by accident.
        (#"(?i)\b([a-z0-9]+(?:password|passwd|passphrase|secret|token)\s*=\s*)[^\s'"&\\]+"#, "$1M"),
        // `aws configure set aws_secret_access_key …`, `npm config set //host/:_authToken …`: the value follows a space.
        (#"(?i)(\bconfig(?:ure)?\s+set\s+[^\s=]*(?:secret|token|password|passwd|api[_-]?key|access[_-]?key)[^\s=]*\s+)(?!-)[^\s'"\\]+"#, "$1M"),
        // `docker login -p …` and the other registry logins (`-p` is a port elsewhere, so only after `login`).
        (#"(\blogin\b[^\n"]*?\s-p\s+)(?!-)[^\s'"\\]+"#, "$1M"),
        // --password value, -token value (separate argument).
        (#"(?i)((?:^|\s)--?(?:password|passwd|pass|token|secret|api[-_]?key|access[-_]?key|client[-_]?secret|auth[-_]?token)\s+)(?!-)[^\s'"\\]+"#, "$1M"),
        // Tools that take a password as a short flag.
        (#"(\bsecurity\b[^\n]*?\s-w\s+)[^\s'"\\]+"#, "$1M"),
        (#"(\bsshpass\s+-p\s*)[^\s'"\\]+"#, "$1M"),
        (#"(\bmysql(?:dump|admin)?\b[^\n]*?\s-p)[^\s'"\\]+"#, "$1M"),
        (#"((?:^|\s)(?:-u|--user)\s+[^\s:'"]+:)[^\s'"\\]+"#, "$1M"),
    ]

    private static let compiled: [(NSRegularExpression, String)] = rules.map {
        (try! NSRegularExpression(pattern: $0.0), $0.1)
    }

    /// The rules, and for text going to an AI (the AI marker) also `maskRandomWords`. History stays rule-only: the
    /// collector's masked lines become pattern text, and a guess there would change a pattern's key.
    static func mask(_ text: String, marker: String = aiMarker) -> String {
        guard !text.isEmpty else { return text }
        var out = text
        for (rx, template) in compiled {
            let t = template.replacingOccurrences(of: "M", with: NSRegularExpression.escapedTemplate(for: marker))
            out = rx.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: t)
        }
        return marker == aiMarker ? maskRandomWords(out, marker: marker) : out
    }

    // MARK: Random-looking words

    /// A whole word of token characters, or the value after `NAME=`: not inside a path, a domain, a file name or an
    /// address.
    private static let word = try! NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9_+/.%@~$\\-])[A-Za-z0-9_+/-]{24,}={0,2}(?![A-Za-z0-9_+/=.%@~$-])"#)

    /// A key nobody named (`tool push <key>`): long, varied and switching between upper case, lower case and digits
    /// the way random text does. Identifiers, hashes, UUIDs, paths and base64 that decodes to text stay: the AI
    /// needs them as evidence, and an encoded command is what it should see.
    static func maskRandomWords(_ text: String, marker: String) -> String {
        let ns = text as NSString
        var out = "", last = 0
        for m in word.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let w = ns.substring(with: m.range)
            guard looksRandom(w) else { continue }
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last)) + marker
            last = m.range.location + m.range.length
        }
        return last == 0 ? text : out + ns.substring(from: last)
    }

    static func looksRandom(_ w: String) -> Bool {
        if w.hasPrefix("/") || w.hasPrefix("-") || w.contains("//") { return false }
        if ["sha1-", "sha256-", "sha384-", "sha512-"].contains(where: w.hasPrefix) { return false }   // package integrity
        let body = w.trimmingCharacters(in: CharacterSet(charactersIn: "="))
        if body.allSatisfy({ $0.isHexDigit || $0 == "-" }) { return false }                         // hashes, UUIDs
        if body.contains("/"), body.split(separator: "/").contains(where: isWordLike) { return false } // a path
        let alnum = Array(body.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII })
        guard alnum.count >= 24, alnum.contains(where: { $0.properties.numericType != nil }),
              alnum.contains(where: { $0.properties.isAlphabetic }) else { return false }
        if decodesToText(body) { return false }
        // Measured: random base62 keys have entropy 4.2+ and switch class ~0.6 of the time (1st percentile 0.39);
        // names like HostwatchPackageTests2024 or WebContent0123ABCD stay at 3.8 and 0.30 or less. CamelCase made of
        // short words switches often too, but most of it is lower-case runs (0.74 and up, random keys 0.58 at most).
        return entropy(alnum) >= 3.8 && switches(alnum) >= 0.33 && wordShare(alnum) < 0.6
    }

    /// The share of characters in runs of three or more lower-case letters: the words of a name.
    private static func wordShare(_ s: [Unicode.Scalar]) -> Double {
        var inWords = 0, run = 0
        for c in s + [" "] {
            if c.properties.isLowercase { run += 1; continue }
            if run >= 3 { inWords += run }
            run = 0
        }
        return Double(inWords) / Double(max(1, s.count))
    }

    private static func isWordLike(_ s: Substring) -> Bool {
        guard s.count >= 3, let f = s.first, f.isLetter else { return false }
        return s.dropFirst().allSatisfy { $0.isLowercase || $0 == "_" || $0 == "-" }
    }

    private static func decodesToText(_ s: String) -> Bool {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        b += String(repeating: "=", count: (4 - b.count % 4) % 4)
        guard let data = Data(base64Encoded: b), data.count >= 12 else { return false }
        let printable = data.filter { (0x20...0x7E).contains($0) || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D }.count
        return Double(printable) >= Double(data.count) * 0.9
    }

    private static func entropy(_ s: [Unicode.Scalar]) -> Double {
        var counts: [Unicode.Scalar: Int] = [:]
        for c in s { counts[c, default: 0] += 1 }
        let n = Double(s.count)
        return counts.values.reduce(0) { h, k in let p = Double(k) / n; return h - p * log2(p) }
    }

    /// How often neighbouring characters change class (upper, lower, digit).
    private static func switches(_ s: [Unicode.Scalar]) -> Double {
        func kind(_ c: Unicode.Scalar) -> Int { c.properties.isUppercase ? 0 : c.properties.isLowercase ? 1 : 2 }
        guard s.count > 1 else { return 0 }
        let n = zip(s, s.dropFirst()).filter { kind($0) != kind($1) }.count
        return Double(n) / Double(s.count - 1)
    }
}
