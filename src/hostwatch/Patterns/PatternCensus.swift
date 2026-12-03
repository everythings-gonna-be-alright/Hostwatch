import Foundation

/// `Hostwatch --pattern-census [folder]`: who decided the saved patterns, what is left for you, and how far each
/// way of folding them would shrink the pile (read-only). For measuring changes to grouping and automatic decisions.
func runPatternCensus(_ folder: String?) -> Never {
    let dir = folder.map { URL(fileURLWithPath: $0) } ?? AppPaths.support
    guard let saved = SignatureStore.readSaved(from: dir) else { print("no patterns in \(dir.path)"); exit(1) }
    let all = saved.entries
    let now = Date()
    func pct(_ n: Int, _ of: Int) -> String { of == 0 ? "0%" : String(format: "%.1f%%", Double(n) * 100 / Double(of)) }
    func table(_ title: String, _ rows: [String: Int], top: Int = 20, of total: Int) {
        print("\n## \(title)")
        for (k, n) in rows.sorted(by: { $0.value > $1.value }).prefix(top) {
            print(String(format: "%7d  ", n) + pct(n, total).padding(toLength: 7, withPad: " ", startingAt: 0) + k)
        }
    }

    print("patterns: \(all.count), process rules: \(saved.processRules.count)")
    var who: [String: Int] = [:]
    for e in all { who["\(e.status.rawValue) · \(e.source ?? "-")\(e.reopened != nil ? " · reopened" : "")", default: 0] += 1 }
    table("status · decided by", who, top: 40, of: all.count)

    let open = all.filter { $0.status == .unclassified }
    var kinds: [String: Int] = [:], risks: [String: Int] = [:]
    for e in open { kinds[e.kind.rawValue, default: 0] += 1; risks["\(e.risk)", default: 0] += 1 }
    table("undecided by kind", kinds, of: open.count)
    table("undecided by risk", risks, of: open.count)
    print("undecided with an AI suggestion waiting: \(open.filter { $0.suggestion != nil }.count)")

    // Age and use: a pattern seen once, long ago, costs attention and protects nothing.
    let once = open.filter { $0.count == 1 }.count
    let stale30 = open.filter { now.timeIntervalSince($0.lastSeen) > 30 * 86400 }.count
    let stale7 = open.filter { now.timeIntervalSince($0.lastSeen) > 7 * 86400 }.count
    print("\nundecided seen once: \(once) (\(pct(once, open.count))), not seen for 7 days: \(stale7), for 30 days: \(stale30)")
    let decidedStale = all.filter { $0.status != .unclassified && now.timeIntervalSince($0.lastSeen) > 30 * 86400 }.count
    print("decided, not seen for 30 days: \(decidedStale)")

    // Who leaves the most undecided, and how they are signed.
    var byProc: [String: Int] = [:]
    for e in open { byProc["\(e.kind.rawValue)  \(e.process)", default: 0] += 1 }
    table("undecided by program (top 40)", byProc, top: 40, of: open.count)

    SigningCache.shared.live = false
    var signer: [String: Int] = [:]
    var signerOf: [String: String] = [:]
    for e in open {
        let path = e.exampleProc.isEmpty ? e.process : e.exampleProc
        let label: String
        if let l = signerOf[path] { label = l } else {
            let id = SigningCache.shared.cached(path) ?? SigningCache.inspect(path)
            label = id.missing ? "Missing" : !id.signed ? "Unsigned" : id.adhoc ? "Ad-hoc" : id.apple ? "Apple" : "Developer"
            signerOf[path] = label
        }
        signer[label, default: 0] += 1
    }
    table("undecided by the program's signer", signer, of: open.count)

    // How far each fold would shrink the undecided pile. A fold is only a measurement here, not a proposal.
    func folded(_ name: String, _ key: (SignatureEntry) -> String?) {
        var groups: [String: Int] = [:]
        var kept = 0
        for e in open { if let k = key(e) { groups[k, default: 0] += 1 } else { kept += 1 } }
        let after = groups.count + kept
        print("  " + name.padding(toLength: 52, withPad: " ", startingAt: 0) + " \(open.count) -> \(after)  (-\(pct(open.count - after, open.count)))")
    }
    func parent(_ p: String) -> String { (p as NSString).deletingLastPathComponent }
    func mode(_ pattern: String) -> String { String(pattern.prefix { $0 != " " }) }
    func target(_ pattern: String) -> String {
        guard let sp = pattern.firstIndex(of: " ") else { return pattern }
        return String(pattern[pattern.index(after: sp)...])
    }
    print("\n## folds of the undecided (measurement)")
    folded("file: same program, same folder") { e in
        e.kind == .file ? "\(e.process)|\(mode(e.pattern))|\(parent(target(e.pattern)))" : nil
    }
    folded("file: same program, folder two up") { e in
        e.kind == .file ? "\(e.process)|\(mode(e.pattern))|\(parent(parent(target(e.pattern))))" : nil
    }
    folded("file: same folder, any program of one signer") { e in
        guard e.kind == .file else { return nil }
        return "\(signerOf[e.exampleProc.isEmpty ? e.process : e.exampleProc] ?? "?")|\(mode(e.pattern))|\(parent(target(e.pattern)))"
    }
    folded("net: same program, same registrable domain") { e in
        guard e.kind == .net else { return nil }
        let host = e.exampleHost ?? ""
        let domain = host.split(separator: ".").suffix(2).joined(separator: ".")
        return domain.isEmpty ? nil : "\(e.process)|\(domain)"
    }
    folded("exec: same parent, same program") { e in
        e.kind == .exec ? "\(e.process)|\(e.pattern.split(separator: " ").first ?? "")" : nil
    }
    folded("drop seen once and not for 7 days") { e in
        e.count == 1 && now.timeIntervalSince(e.lastSeen) > 7 * 86400 ? "drop" : nil
    }

    // Decisions today's rules would no longer reach: a decided pattern whose example now builds another key.
    var orphans: [String: Int] = [:]
    for e in all where e.status != .unclassified && e.source != "auto" && e.kind != .net && !e.exampleTarget.isEmpty {
        if SignatureStore.rebuilt(e).pattern != e.pattern { orphans["\(e.kind.rawValue) · \(e.source ?? "-")", default: 0] += 1 }
    }
    table("decided patterns today's rules would write differently", orphans, of: all.count)

    // Decisions the 0.24 keys would strand: a shell's calm command line now its shape, a local numbered port now
    // "registered", a read of a place now marked sensitive.
    var stranded: [String: Int] = [:]
    for e in all where e.status != .unclassified && e.source != "auto" {
        var change = ""
        if e.kind == .exec, let c = CommandShape.savedCommand(e.pattern), c.flag == "-c",
           CommandShape.pattern(shell: c.target, flag: c.flag, command: c.command) != nil { change = "command shape" }
        if e.kind == .net, SignatureStore.isLocalPort(e.pattern),
           let port = e.pattern.split(separator: ":").last, SignatureBuilder.localPortBucket(String(port)) == "registered" {
            change = "local port"
        }
        if e.kind == .file, e.pattern.contains("~/.config/glab-cli") || e.pattern.contains("~/.orbstack/ssh") { change = "now sensitive" }
        if !change.isEmpty { stranded["\(change) · \(e.status.rawValue) · \(e.source ?? "-")", default: 0] += 1 }
    }
    table("decisions the new keys would strand", stranded, top: 40, of: all.count)
    let carry = SignatureStore.carryPlan(all)
    print("carried at launch: \(carry.values.reduce(0) { $0 + $1.from.count }) decisions into \(carry.count) keys")

    // Shell command lines by what they run: the first program and its verb, not the literal text.
    func inner(_ pattern: String) -> String? {
        guard let a = pattern.range(of: "‹") else { return nil }
        let body = pattern[a.upperBound...].prefix { $0 != "›" }
        let words = body.split(whereSeparator: { $0 == " " || $0 == ";" || $0 == "|" || $0 == "&" }).map(String.init)
            .filter { !$0.contains("=") || $0.hasPrefix("-") }
        guard let first = words.first else { return nil }
        let prog = (first as NSString).lastPathComponent
        let verb = words.dropFirst().first { !$0.hasPrefix("-") && !$0.hasPrefix("\"") && !$0.contains("/") } ?? ""
        return "\(prog) \(verb)"
    }
    folded("exec -c: same parent, same inner program + verb") { e in
        e.kind == .exec ? inner(e.pattern).map { "\(e.process)|\($0)" } : nil
    }
    folded("exec -c: same inner program + verb, any agent") { e in
        guard e.kind == .exec, let i = inner(e.pattern) else { return nil }
        let base = e.process.components(separatedBy: " via ").first ?? e.process
        return "\(base)|\(i)"
    }
    folded("any: drop the ' via X' (same pattern plain and via)") { e in
        "\(e.kind)|\(e.process.components(separatedBy: " via ").first ?? e.process)|\(e.pattern)"
    }
    folded("net lan/loopback: ports 1024-49151 as one") { e in
        guard e.kind == .net, let r = e.pattern.range(of: #"(lan|loopback):\d+$"#, options: .regularExpression),
              let port = Int(e.pattern[r].split(separator: ":").last ?? ""), port >= 1024 else { return nil }
        return "\(e.process)|\(e.pattern[..<r.lowerBound])\(e.pattern[r].split(separator: ":")[0]):registered"
    }
    let withC = open.filter { $0.kind == .exec && $0.pattern.contains("‹") }.count
    print("exec patterns that are shell command lines: \(withC) of \(kinds["exec"] ?? 0)")
    var inners: [String: Int] = [:]
    for e in open where e.kind == .exec { if let i = inner(e.pattern) { inners[i, default: 0] += 1 } }
    table("command lines by inner program + verb (top 30)", inners, top: 30, of: withC)
    let cellar = open.filter { $0.process.hasPrefix("/opt/homebrew/Cellar/") || $0.exampleProc.hasPrefix("/opt/homebrew/Cellar/") }
    print("undecided by a Homebrew Cellar program: \(cellar.count)")
    var parents: [String: Int] = [:]
    for e in open where e.kind == .exec {
        let p = (e.process.components(separatedBy: " via ").first ?? e.process) as NSString
        parents[p.lastPathComponent, default: 0] += 1
    }
    table("exec by parent program name", parents, top: 15, of: kinds["exec"] ?? 0)

    // Where each undecided pattern of the last 7 days goes: Needs You, the on-device model, a trust rule, or
    // nowhere (interpreters and shells stay New, unlisted).
    let identify = BaselinePolicy.identifyOnDisk
    var untrustedDev: [String: Int] = [:], reviewApps: [String: Int] = [:]
    var reviewSamples: [String] = []                 // CENSUS_REVIEW=text: the reviewed patterns whose reason says it
    var rows: Set<String> = []                       // Needs You lists apps, Homebrew's tools as one
    var route: [String: Int] = [:], reasons: [String: Int] = [:], ignoredKinds: [String: Int] = [:]
    let active = open.filter { now.timeIntervalSince($0.lastSeen) < 7 * 86400 }
    for e in active {
        if e.reopened != nil { route["needs you: reopened", default: 0] += 1; continue }
        switch BaselinePolicy.decide(e, identify: identify) {
        case .ignore: route["not listed (runs any code, or Hostwatch)", default: 0] += 1; ignoredKinds["\(e.kind.rawValue)", default: 0] += 1
        case .trust(let k):
            route["trust rule \(k.id == "system" ? "macOS" : k.id.hasPrefix("homebrew:") ? "Homebrew formula" : "app")", default: 0] += 1
        case .onDevice(let app):
            route["needs you: developer not trusted", default: 0] += 1
            let signer = identify(SignatureStore.subjectPath(e)).identity?.label ?? "?"
            untrustedDev["\(signer) · \(app)", default: 0] += 1
            rows.insert(app)
        case .review(let app, let why):
            route["needs you: review", default: 0] += 1
            reviewApps[app, default: 0] += 1
            let subject = SignatureStore.subjectPath(e)
            rows.insert(BaselinePolicy.isHomebrew(subject) ? BaselinePolicy.homebrewRow(subject)
                        : BaselinePolicy.buildGroup(subject, identity: identify(subject).identity) ?? app)
            if ProcessInfo.processInfo.environment["CENSUS_REVIEW"].map({ why.localizedCaseInsensitiveContains($0) }) == true {
                reviewSamples.append("\(e.kind.rawValue)  \(e.process)  →  \(e.pattern)  ×\(e.count)")
            }
            let bucket = why.replacingOccurrences(of: #"^[^:]*: "#, with: "", options: .regularExpression)
            reasons[String(bucket.prefix(70)), default: 0] += 1
        }
    }
    table("route of the undecided seen in 7 days (\(active.count))", route, of: active.count)
    print("Needs You rows (apps, reopened not counted): \(rows.count)")
    if ProcessInfo.processInfo.environment["CENSUS_ROWS"] != nil { print(rows.sorted().joined(separator: " | ")) }
    table("ignored by kind", ignoredKinds, of: route["not listed (runs any code, or Hostwatch)"] ?? 0)
    table("review reasons (top 20)", reasons, top: 20, of: route["needs you: review"] ?? 0)
    if !reviewSamples.isEmpty { print("\n## reviewed: \(reviewSamples.count)"); reviewSamples.sorted().forEach { print("  " + $0) } }
    table("review by app (top 15)", reviewApps, top: 15, of: route["needs you: review"] ?? 0)
    table("developer not trusted, by signer · app", untrustedDev, top: 500, of: route["needs you: developer not trusted"] ?? 0)

    // Sample undecided keys of the largest programs, to read what they are.
    print("\n## samples")
    for (k, _) in byProc.sorted(by: { $0.value > $1.value }).prefix(8) {
        let proc = String(k.split(separator: " ", maxSplits: 1).last ?? "").trimmingCharacters(in: .whitespaces)
        print("- \(k)")
        for e in open.filter({ $0.process == proc }).prefix(6) { print("    \(e.pattern)  ×\(e.count)") }
    }
    exit(0)
}
