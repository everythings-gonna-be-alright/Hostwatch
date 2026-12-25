import Darwin
import Foundation

// MARK: - Parsing (pure; fixtures in tests/swift/AgentTests.swift)

enum AgentParse {
    private static func rx(_ p: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: options)
    }

    static let dnsQuestion = rx(#" q: \S+\? (\S+?)\.? "#)
    static let dnsAnswer = rx(#"(?:^|[ ,])\S+? (?:\[\S+\] )?(A|AAAA) ([0-9a-fA-F:.]+?)(?=[, ]|\s*\(|$)"#)
    static let meta = rx(#"\(([^()]*\b(?:proc|pid) [^()]*)\)"#)
    static let metaProc = rx(#"\bproc ([^,:)]+?):(\d+)"#)
    static let metaPid = rx(#"\bpid (\d+)"#)
    static let syn = rx(#"(\S+)\.(\d+) > (\S+)\.(\d+): Flags \[S\]"#)
    static let incoming = rx(#"(^|[ ,])in([ ,]|$)"#)
    static let hostish = rx(#"(?:\b([a-z][a-z0-9+.-]*)://)?(?:[^\s/@'"]+@)?((?:[a-z0-9-]+\.)+[a-z]{2,}|\d{1,3}(?:\.\d{1,3}){3})(?::(\d{1,5}))?"#,
                            .caseInsensitive)
    static let ipv4 = rx(#"^\d{1,3}(?:\.\d{1,3}){3}$"#)
    static let schemePorts = ["http": "80", "https": "443", "ws": "80", "wss": "443", "ftp": "21", "ssh": "22", "git": "9418"]

    static func group(_ m: NSTextCheckingResult, _ i: Int, in s: String) -> String? {
        let r = m.range(at: i)
        guard r.location != NSNotFound, let range = Range(r, in: s) else { return nil }
        return String(s[range])
    }

    static func first(_ re: NSRegularExpression, in s: String) -> NSTextCheckingResult? {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s))
    }

    /// "... q: A? www.google.com. 2/0/0 www.google.com. A 1.2.3.4, ..." -> ("www.google.com", ["1.2.3.4"]).
    static func dnsLine(_ line: String) -> (name: String, ips: [String])? {
        guard let q = first(dnsQuestion, in: line), let name = group(q, 1, in: line),
              let qEnd = Range(q.range, in: line)?.upperBound else { return nil }
        let answers = String(line[qEnd...])
        let ips = dnsAnswer.matches(in: answers, range: NSRange(answers.startIndex..., in: answers))
            .compactMap { group($0, 2, in: answers) }
        var trimmed = name
        while trimmed.hasSuffix(".") { trimmed.removeLast() }
        guard isHostName(trimmed.lowercased()) else { return nil }
        return (trimmed.lowercased(), ips)
    }

    /// A real internet name: two labels or more, letters, digits and hyphens, a top-level label that is a word. Any
    /// program can ask its own DNS server for "127.0.0.1" or "loopback" and get the address it is about to reach:
    /// that answer must not become the name of its connection (an exclusion hid it, a loopback pattern was Safe).
    static func isHostName(_ name: String) -> Bool {
        guard (1...253).contains(name.count) else { return false }
        let labels = name.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let top = labels.last, top.count >= 2,
              top.hasPrefix("xn--") || top.allSatisfy({ $0.isASCII && $0.isLetter }) else { return false }
        return labels.allSatisfy { label in
            (1...63).contains(label.count) && label.first != "-" && label.last != "-"
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        }
    }

    /// Packet metadata "(en0, proc curl:123, out, …)" from a tcpdump header line.
    static func metadata(_ line: String) -> String {
        first(meta, in: line).flatMap { group($0, 1, in: line) } ?? ""
    }

    /// SYN line + packet metadata -> (pid, process name hint, remote, outgoing).
    static func synLine(_ line: String, meta: String) -> (pid: Int, hint: String, remote: String, outgoing: Bool)? {
        guard let m = first(syn, in: line), let src = group(m, 1, in: line), let sport = group(m, 2, in: line),
              let dst = group(m, 3, in: line), let dport = group(m, 4, in: line) else { return nil }
        let pm = first(metaProc, in: meta)
        var pid = pm.flatMap { group($0, 2, in: meta) }.flatMap { Int($0) } ?? 0
        if pm == nil { pid = first(metaPid, in: meta).flatMap { group($0, 1, in: meta) }.flatMap { Int($0) } ?? 0 }
        guard pid != 0 else { return nil }
        let outgoing = first(incoming, in: meta) == nil
        let remote = outgoing ? lsofAddr(dst, dport) : lsofAddr(src, sport)
        let hint = pm.flatMap { group($0, 1, in: meta) }?.trimmingCharacters(in: .whitespaces) ?? ""
        return (pid, hint, remote, outgoing)
    }

    static func lsofAddr(_ ip: String, _ port: String) -> String { ip.contains(":") ? "[\(ip)]:\(port)" : "\(ip):\(port)" }

    /// "[2a00::1]:443" / "1.2.3.4:80" -> the IP.
    static func stripHost(_ remote: String) -> String {
        let colons = remote.filter { $0 == ":" }.count
        var host = remote
        if colons == 1 || remote.hasPrefix("["), let i = remote.lastIndex(of: ":") { host = String(remote[..<i]) }
        return host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    }

    /// A public (globally routed) address: worth a reverse DNS lookup.
    static func isPublic(_ ip: String) -> Bool {
        var v4 = in_addr()
        if inet_pton(AF_INET, ip, &v4) == 1 {
            let a = UInt32(bigEndian: v4.s_addr)
            let o1 = a >> 24, o2 = (a >> 16) & 0xFF
            if o1 == 0 || o1 == 10 || o1 == 127 || o1 >= 224 { return false }          // this, private, loopback, multicast/reserved
            if o1 == 169 && o2 == 254 { return false }                                   // link-local
            if o1 == 172 && (16...31).contains(o2) { return false }
            if o1 == 192 && o2 == 168 { return false }
            if o1 == 100 && (64...127).contains(o2) { return false }                     // carrier-grade NAT
            if (o1 == 192 && o2 == 0) || (o1 == 198 && (o2 == 18 || o2 == 19 || o2 == 51)) || (o1 == 203 && o2 == 0) {
                return false                                                             // protocol/benchmark/documentation
            }
            return true
        }
        var v6 = in6_addr()
        guard inet_pton(AF_INET6, ip, &v6) == 1 else { return false }
        let b = withUnsafeBytes(of: v6) { Array($0) }
        if b.allSatisfy({ $0 == 0 }) { return false }                                    // ::
        if b[0..<15].allSatisfy({ $0 == 0 }) && b[15] == 1 { return false }              // ::1
        if b[0] == 0xFF { return false }                                                 // multicast
        if b[0] == 0xFE && (b[1] & 0xC0) == 0x80 { return false }                        // fe80::/10
        if (b[0] & 0xFE) == 0xFC { return false }                                        // fc00::/7
        if b[0] == 0x20 && b[1] == 0x01 && b[2] == 0x0D && b[3] == 0xB8 { return false } // 2001:db8::/32
        if b[0..<10].allSatisfy({ $0 == 0 }) && b[10] == 0xFF && b[11] == 0xFF {         // ::ffff:a.b.c.d
            return isPublic("\(b[12]).\(b[13]).\(b[14]).\(b[15])")
        }
        return true
    }

    /// "05:28:30.5,curl.44636,,,10053,343,…" -> ("curl", 44636, 10053, 343); nil for headers and flows.
    static func nettopLine(_ line: String) -> (name: String, pid: Int, rx: Int, tx: Int)? {
        let parts = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 6, parts[0] != "time", parts[1].contains("."), !parts[1].contains("<->"),
              let dot = parts[1].lastIndex(of: "."), !parts[1][parts[1].index(after: dot)...].contains(" "),
              let pid = Int(parts[1][parts[1].index(after: dot)...]) else { return nil }
        let rx = parts[4].isEmpty ? 0 : Int(parts[4])
        let tx = parts[5].isEmpty ? 0 : Int(parts[5])
        guard let rx, let tx else { return nil }
        return (String(parts[1][..<dot]), pid, rx, tx)
    }

    /// A connection line under a process in `nettop` (without -P):
    /// "tcp4 192.168.1.5:64046<->17.57.146.20:5223,en0,Established,7311,6130,…" -> ("17.57.146.20:5223", 13441).
    /// IPv6 ("tcp6 fe80::1%en0.62889<->2a00::1.443") becomes "[2a00::1]:443". Listening sockets have no remote.
    static func nettopFlow(_ line: String) -> (remote: String, bytes: Int)? {
        let parts = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 6, let arrow = parts[1].range(of: "<->") else { return nil }
        let head = parts[1][..<arrow.lowerBound]
        var remote = String(parts[1][arrow.upperBound...])
        guard !remote.hasPrefix("*") else { return nil }
        if head.hasPrefix("tcp6") || head.hasPrefix("udp6") {
            guard let dot = remote.lastIndex(of: ".") else { return nil }
            var ip = String(remote[..<dot])
            if let scope = ip.firstIndex(of: "%") { ip = String(ip[..<scope]) }
            remote = lsofAddr(ip, String(remote[remote.index(after: dot)...]))
        }
        return (remote, (Int(parts[4]) ?? 0) + (Int(parts[5]) ?? 0))
    }
}

/// A connected socket, as the collector compares them between looks.
struct LsofConnection: Hashable { let pid: Int; let proto: String; let local: String; let remote: String }

// MARK: - Names for addresses

extension Agent {
    func rememberDNS(_ name: String, _ ips: [String]) {
        dnsLock.lock(); defer { dnsLock.unlock() }
        dnsByName[name] = (ips, ProcessInfo.processInfo.systemUptime)
        for ip in ips { dnsNames[ip] = name }
    }

    /// The name a DNS answer gave this address, if packet capture has seen one.
    func dnsName(_ ip: String) -> String? {
        dnsLock.lock(); defer { dnsLock.unlock() }
        return dnsNames[ip]
    }

    private static let ptrQueue = DispatchQueue(label: "hostwatch.agent.ptr", attributes: .concurrent)
    private static let ptrSlots = DispatchSemaphore(value: 8)

    static func reverseDNS(_ ip: String) -> String {
        var hints = addrinfo(ai_flags: AI_NUMERICHOST, ai_family: AF_UNSPEC, ai_socktype: 0, ai_protocol: 0,
                             ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(ip, nil, &hints, &res) == 0, let info = res else { return "" }
        defer { freeaddrinfo(res) }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(info.pointee.ai_addr, info.pointee.ai_addrlen, &host, socklen_t(host.count), nil, 0,
                          NI_NAMEREQD) == 0 else { return "" }
        var name = String(cBuffer: host).lowercased()
        while name.hasSuffix(".") { name.removeLast() }
        return name
    }

    /// ip -> (name, "dns" | "ptr"). DNS names are instant; reverse DNS runs in parallel for at most
    /// `budget` seconds so a slow resolver never stalls the stream (late answers are kept for next time).
    func resolveHosts(_ ips: [String], budget: TimeInterval = 0.8) -> [String: (String, String)] {
        var out: [String: (String, String)] = [:]
        var pending: [String] = []
        for ip in Set(ips) {
            dnsLock.lock()
            let name = dnsNames[ip], ptr = ptrNames[ip]
            dnsLock.unlock()
            if let name { out[ip] = (name, "dns") } else if let ptr { if !ptr.isEmpty { out[ip] = (ptr, "ptr") } }
            else if AgentParse.isPublic(ip) { pending.append(ip) }
        }
        guard !pending.isEmpty else { return out }
        let group = DispatchGroup()
        for ip in pending {
            group.enter()
            Self.ptrQueue.async { [self] in
                Self.ptrSlots.wait()
                let name = Self.reverseDNS(ip)
                Self.ptrSlots.signal()
                dnsLock.lock(); ptrNames[ip] = name; dnsLock.unlock()
                group.leave()
            }
        }
        _ = group.wait(timeout: .now() + budget)
        dnsLock.lock()
        for ip in pending { if let ptr = ptrNames[ip], !ptr.isEmpty { out[ip] = (ptr, "ptr") } }
        dnsLock.unlock()
        return out
    }

    /// "curl https://google.ua/x" -> ("142.251.110.94:443", "google.ua", "dns"). Prefers names whose DNS
    /// answer was just seen; falls back to the name itself.
    func inferDestination(_ args: String) -> (target: String, host: String, source: String) {
        var fallback: (String, String, String)?
        let tool = Agent.base(String(args.split(separator: " ", maxSplits: 1).first ?? "")).lowercased()
        let webTool = ["curl", "wget", "http", "https"].contains(tool)
        for m in AgentParse.hostish.matches(in: args, range: NSRange(args.startIndex..., in: args)) {
            guard var host = AgentParse.group(m, 2, in: args)?.lowercased() else { continue }
            while host.hasSuffix(".") { host.removeLast() }
            if [".plist", ".json", ".txt", ".log", ".sh", ".py", ".app"].contains(where: host.hasSuffix) { continue }
            let scheme = AgentParse.group(m, 1, in: args)?.lowercased() ?? ""
            let port = AgentParse.group(m, 3, in: args)
                ?? AgentParse.schemePorts[scheme] ?? (scheme.isEmpty && webTool ? "80" : "?")
            if AgentParse.first(AgentParse.ipv4, in: host) != nil { return ("\(host):\(port)", "", "") }
            dnsLock.lock()
            let hit = dnsByName[host]
            dnsLock.unlock()
            if let hit, ProcessInfo.processInfo.systemUptime - hit.1 < 120, let ip = hit.0.first {
                return (AgentParse.lsofAddr(ip, port), host, "dns")
            }
            if fallback == nil { fallback = ("\(host):\(port)", host, "args") }
        }
        return fallback ?? ("?:?", "", "")
    }

    /// A net event, unless this (pid, remote) was already reported.
    func publishConnection(pid: Int, remote: String, proto: String, nameHint: String = "", host: String = "",
                           budget: TimeInterval = 0.3, blocked: Bool = false, path: String = "") {
        guard !isOursOrStarting(pid), !seenConns.seen(PidKey(pid: pid, text: remote)) else { return }
        markNetPid(pid)
        if !path.isEmpty { rememberPid(pid, path: path) }
        let exe = path.isEmpty ? pidPath(pid) : path
        let ip = AgentParse.stripHost(remote)
        let name = Agent.base(exe)
        var ev = AgentEvent([("kind", .str("net")), ("time", .str(Agent.nowHMS())), ("pid", .int(pid)),
                             ("ppid", .int(pidParent(pid))), ("parent", .str(parentPath(ppid: pidParent(pid)))), ("name", .str(name.isEmpty ? (nameHint.isEmpty ? "?" : nameHint) : name)),
                             ("proc", .str(exe)), ("target", .str(remote)), ("extra", .str(proto))])
        if !host.isEmpty {
            ev.set("host", .str(host)); ev.set("host_src", .str("dns"))          // the name it asked for (TLS)
        } else if let (host, source) = resolveHosts([ip], budget: budget)[ip] {
            ev.set("host", .str(host)); ev.set("host_src", .str(source))
        }
        if blocked { ev.set("note", .str("blocked by the firewall")) }
        publish(ev)
    }
}

// MARK: - Sources

extension Agent {
    static let pcapFilter = "(udp src port 53 or tcp src port 53)"
        + " or (tcp[tcpflags] & (tcp-syn|tcp-ack) == tcp-syn)"
        + " or (ip6 and ip6[6] == 6 and ip6[53] & 0x12 == 0x02)"

    /// One tcpdump for both DNS answers and TCP SYNs, so a DNS answer is always handled before the
    /// connection it led to; pktap adds the owning process. Falls back to DNS-only capture.
    func runPacketSniffer() {
        let dnsOnly = "udp src port 53 or tcp src port 53"
        let attempts: [([String], String, Bool)] = [(["-i", "pktap,all", "-k", "NPD"], Self.pcapFilter, true),
                                                    (["-i", "any"], dnsOnly, false), ([], dnsOnly, false)]
        var choice = 0, failures = 0
        while !isStopped {
            if daemon, idle || clientCount == 0 { guard waitForClient() else { return } }
            let (args, filter, connects) = attempts[choice]
            let child: Spawned
            do {
                // -Z nobody: tcpdump drops root right after opening the capture device, so packet
                // decoding (DNS answers from anyone on the network) never runs as root.
                child = try Spawned.start("/usr/sbin/tcpdump", ["-l", "-n", "-vv", "-s", "0", "-Z", "nobody"] + args + [filter])
            } catch {
                Agent.logError("packet capture disabled: \(error)")
                return
            }
            ignore(Int(child.pid))
            currentSniffer = child
            onShutdown { child.terminate() }
            Agent.log("packet capture: \(args.isEmpty ? "default" : args.joined(separator: " ")) (\(connects ? "DNS + connections" : "DNS only"))")
            let started = ProcessInfo.processInfo.systemUptime
            var parsed = 0, meta = "", header = "", unparsedLogged = 0
            let reader = LineReader(fd: child.stdout!)
            reader.forEach { raw in
                let line = String(decoding: raw, as: UTF8.self)
                if isStopped || idle { return false }
                parsed += 1
                // Metadata "(en0, proc curl:123, out, …)" is on the packet's first line.
                if line.first?.isNumber == true { header = line; meta = AgentParse.metadata(line) }
                if let dns = AgentParse.dnsLine(line), !dns.ips.isEmpty {
                    rememberDNS(dns.name, dns.ips)
                    return true
                }
                guard connects else { return true }
                let syn = AgentParse.synLine(line, meta: meta)
                if line.contains("Flags [S]"), syn == nil, !header.contains("(in)"), unparsedLogged < 3 {
                    unparsedLogged += 1
                    Agent.log("packet capture: unattributed SYN; header=\(header.prefix(300)) line=\(line.prefix(200))")
                }
                if let syn, syn.outgoing {
                    publishConnection(pid: syn.pid, remote: syn.remote, proto: "TCP", nameHint: syn.hint)
                } else if line.contains("Flags [S]"), let try_ = NetMapParse.inbound(line, header: header) {
                    netMap.note(remote: try_.remote, port: try_.port)   // the map's incoming tries
                }
                return true
            }
            child.wait()
            currentSniffer = nil
            unignore(Int(child.pid))
            if isStopped { return }
            if idle { continue }                             // stopped on purpose: not a failure
            if ProcessInfo.processInfo.systemUptime - started < 3 && parsed == 0 {
                choice += 1                                  // unsupported here: try the next mode
                failures += 1
                if choice >= attempts.count || failures >= 6 {
                    Agent.logError("packet capture disabled: tcpdump keeps failing")
                    return
                }
            }
            if wait(2) { return }
        }
    }

    /// Connections that close before packet capture or the socket list can see them (or that a security product
    /// hides from both): macOS's connection statistics report every TCP and UDP socket with its process and real
    /// destination. Without that framework, `nettop` (built on it) is the fallback.
    func runConnectionStats(settle: TimeInterval = 0.5) {
        guard let stats = NetStats.load() else {
            Agent.log("network statistics unavailable on this macOS; using nettop")
            runNettopBackstop()
            return
        }
        let sockets = recentSockets
        stats.onSocket = { owner, tcp, port in sockets.note(owner, tcp: tcp, port: port) }
        let tally = netMap
        stats.onCounts = { flow, sent, received in tally.addTraffic(pid: flow.pid, name: flow.name, remote: flow.remote, sent: sent, received: received) }
        netStats = stats
        stats.start { [self] flow, existing in
            // Sockets open before we started were baseline; this Mac talking to itself isn't a destination.
            guard !existing, !NetAddress.isLocalOnly(flow.remote), !isOursOrStarting(flow.pid) else { return }
            // A moment for packet capture to report it first (it knows the DNS name that led to it).
            DispatchQueue.global().asyncAfter(deadline: .now() + settle) { [self] in
                publishConnection(pid: flow.pid, remote: flow.remote, proto: flow.tcp ? "TCP" : "UDP", nameHint: flow.name)
            }
        }
        onShutdown { stats.stop() }
        Agent.log("network statistics: watching every TCP and UDP connection")
    }

    static let nettopArgs = ["-L", "0", "-s", "1", "-m", "tcp", "-n", "-x"]

    /// A nettop left running by a collector that was killed (it spins on its closed input): stopped at start.
    static func stopStrayNettop() {
        _ = try? Spawned.run("/usr/bin/pkill", ["-P", "1", "-x", "-f", (["/usr/bin/nettop"] + nettopArgs).joined(separator: " ")])
    }

    /// A shell script that runs `command` with the shell's stdin (a pipe the collector holds open and never writes)
    /// and stops it when that pipe ends, i.e. when the collector is gone however it ended; it also ends when the
    /// command does. Nothing polls (it used to spawn `sleep` every 3 s).
    static func whileAlive(_ command: String) -> String {
        """
        exec 3<&0
        \(command) <&3 &
        n=$!
        ( while read -r _; do :; done <&3; kill $n 2>/dev/null ) &
        w=$!
        wait $n
        kill $w 2>/dev/null
        """
    }

    /// The fallback: nettop's statistics count a short connection's traffic, so a new process with TCP traffic
    /// nobody reported gets an inferred event.
    func runNettopBackstop(settle: TimeInterval = 1.5) {
        let child: Spawned
        do {
            // stdin must be a pipe that stays open: nettop polls stdin for key presses, and with /dev/null (or a
            // closed pipe) every poll returns at once (~1.4 cores busy instead of ~1%). So a small shell watches
            // the collector and stops nettop as soon as the collector is gone, however it ended.
            // Per connection (no -P): each process line is followed by its connections and their addresses.
            let command = (["/usr/bin/nettop"] + Self.nettopArgs).joined(separator: " ")
            child = try Spawned.start("/bin/sh", ["-c", Self.whileAlive(command)], stdin: .pipe)
        } catch {
            Agent.logError("nettop backstop disabled: \(error)")
            return
        }
        ignore(Int(child.pid))
        onShutdown { kill(-child.pid, SIGTERM) }             // the shell and nettop (its own process group)
        Agent.log("nettop backstop: watching for connections that close before they can be seen")
        let started = ProcessInfo.processInfo.systemUptime
        var known = Set<Int>()
        var pending: [Int: (seen: TimeInterval, name: String, rx: Int, tx: Int)] = [:]
        // Remote addresses nettop listed under each process (the busiest kept), for the inferred event.
        var flows: [Int: [String: Int]] = [:]
        var current = 0
        let reader = LineReader(fd: child.stdout!)
        reader.forEach { raw in
            let line = String(decoding: raw, as: UTF8.self)
            if isStopped { return false }
            if let flow = AgentParse.nettopFlow(line) {
                if current > 0, pending[current] != nil || !known.contains(current) {
                    flows[current, default: [:]][flow.remote] = max(flow.bytes, flows[current]?[flow.remote] ?? 0)
                }
                return true
            }
            guard let p = AgentParse.nettopLine(line) else { return true }
            current = p.pid
            let now = ProcessInfo.processInfo.systemUptime
            if !known.contains(p.pid), p.rx + p.tx > 0 {
                known.insert(p.pid)
                if now - started > 3, !isOursOrStarting(p.pid) { pending[p.pid] = (now, p.name, p.rx, p.tx) }   // first samples = baseline
            }
            // Anything the socket list or packet capture did not report within `settle` seconds gets inferred.
            for (pid, info) in pending where now - info.seen >= settle {
                pending[pid] = nil
                netLock.lock()
                let reported = netPids[pid] != nil
                let args = pidArgs[pid] ?? ""
                netLock.unlock()
                if reported { continue }
                // The address nettop saw (busiest connection), else a guess from the command line.
                let seen = flows.removeValue(forKey: pid)?.filter { !AgentParse.stripHost($0.key).hasPrefix("127.") && $0.key != "[::1]" }
                    .max { $0.value < $1.value }?.key
                var dest = inferDestination(args)
                if let seen {
                    let ip = AgentParse.stripHost(seen)
                    let host = resolveHosts([ip], budget: 0.3)[ip]
                    dest = (seen, host?.0 ?? (dest.host.isEmpty ? "" : dest.host), host?.1 ?? (dest.host.isEmpty ? "" : dest.source))
                }
                let exe = pidPath(pid)
                let name = Agent.base(exe)
                var ev = AgentEvent([("kind", .str("net")), ("time", .str(Agent.nowHMS())), ("pid", .int(pid)),
                                     ("ppid", .int(pidParent(pid))), ("parent", .str(parentPath(ppid: pidParent(pid)))),
                                     ("name", .str(name.isEmpty ? (info.name.isEmpty ? "?" : info.name) : name)),
                                     ("proc", .str(exe)), ("target", .str(dest.target)), ("extra", .str("TCP")),
                                     ("inferred", .bool(true)),
                                     ("note", .str("closed before it could be read; \(info.rx) B in / \(info.tx) B out"))])
                if !dest.host.isEmpty { ev.set("host", .str(dest.host)); ev.set("host_src", .str(dest.source)) }
                markNetPid(pid)
                publish(ev)
            }
            if known.count > 50_000 { known.removeAll() }
            if flows.count > 5_000 { flows = flows.filter { pending[$0.key] != nil } }
            return true
        }
        child.wait()
    }

    /// Every process's connected sockets every `interval` s (libproc, like `lsof -i`): new ones since the previous look.
    func pollNetwork(interval: TimeInterval) {
        var previous: [LsofConnection: (ppid: Int, command: String)]?
        while !isStopped {
          if daemon, idle { previous = nil; if wait(2) { return }; continue }
          autoreleasepool {
            let current = SocketOwner.connections()
            if let previous {
                let new = current.keys.filter {
                    previous[$0] == nil && !isOursOrStarting($0.pid) && !seenConns.seen(PidKey(pid: $0.pid, text: $0.remote))
                }
                let hosts = new.isEmpty ? [:] : resolveHosts(new.map { AgentParse.stripHost($0.remote) })
                for key in new {
                    guard let info = current[key] else { continue }
                    markNetPid(key.pid)
                    let exe = pidPath(key.pid)
                    let name = info.command.isEmpty ? Agent.base(exe) : info.command
                    var ev = AgentEvent([("kind", .str("net")), ("time", .str(Agent.nowHMS())), ("pid", .int(key.pid)),
                                         ("ppid", .int(info.ppid)), ("name", .str(name.isEmpty ? "?" : name)),
                                         ("proc", .str(exe)), ("target", .str(key.remote)), ("extra", .str(key.proto))])
                    if let (host, source) = hosts[AgentParse.stripHost(key.remote)] {
                        ev.set("host", .str(host)); ev.set("host_src", .str(source))
                    }
                    publish(ev)
                }
            }
            previous = current
          }
            if wait(interval) { return }
        }
    }
}

// MARK: - Entry

/// `Hostwatch --collector [--no-files] [--no-net] [--net-interval s] [--socket path] [--owner-pid pid]
/// [--token-file path] [--daemon]`, as root. `--daemon`: started by launchd as a background service, so there is no
/// owner app: the console user's Hostwatch may connect (whoever is at the Mac), and a shutdown request is ignored
/// (launchd keeps the service alive; the app unregisters it to stop it).
func runCollectorAgent(_ args: [String]) -> Never {
    LogRotation.rotateStandardOutput()
    // Parsed once into constants: the threads below read them.
    let (noFiles, noNet, netInterval, socketPath, ownerPid, tokenFile, daemon) = { () -> (Bool, Bool, Double, String, Int, String, Bool) in
        var noFiles = false, noNet = false, netInterval = 1.0, socketPath = CollectorSocket.path
        var ownerPid = 0, tokenFile = "", daemon = false
        var i = 0
        while i < args.count {
            let a = args[i]
            func value() -> String { i += 1; return i < args.count ? args[i] : "" }
            switch a {
            case "--no-files": noFiles = true
            case "--no-net": noNet = true
            case "--net-interval": netInterval = Double(value()) ?? 1
            case "--socket": socketPath = value()
            case "--owner-pid": ownerPid = Int(value()) ?? 0
            case "--token-file": tokenFile = value()
            case "--daemon": daemon = true
            default: Agent.logError("unknown option \(a)"); exit(64)
            }
            i += 1
        }
        return (noFiles, noNet, netInterval, socketPath, ownerPid, tokenFile, daemon)
    }()
    signal(SIGPIPE, SIG_IGN)
    Agent.log(FileLimit.raise())
    let agent = Agent()
    agent.daemon = daemon
    if !tokenFile.isEmpty {
        do {
            agent.shutdownToken = try String(contentsOfFile: tokenFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            Agent.logError("cannot read token file: \(error.localizedDescription)")
        }
    }
    guard geteuid() == 0 else { Agent.logError("Run this collector as root (sudo)."); exit(1) }
    guard FileManager.default.fileExists(atPath: "/usr/bin/eslogger") else {
        Agent.logError("This macOS installation does not provide /usr/bin/eslogger."); exit(1)
    }
    var kinds = Set(Agent.allKinds)
    if noFiles { kinds.remove("file") }
    if noNet { kinds.remove("net") }

    // Who may connect: the app that launched us, (as a service) the user at the Mac, or (started by hand) the
    // user who ran sudo.
    let clientUID: uid_t? = ownerPid > 0 ? ProcessList.uid(ownerPid)
        : daemon ? (AgentSocket.consoleUID() ?? 0)
        : uid_t(ProcessInfo.processInfo.environment["SUDO_UID"] ?? "0") ?? 0
    let server: Int32
    do {
        server = try AgentSocket.create(path: socketPath, clientUID: clientUID)
    } catch {
        Agent.logError("cannot create the collector socket: \(error)"); exit(1)
    }
    agent.onShutdown { unlink(socketPath) }
    PFRedirect.clearStale()                                  // a firewall redirect left by a crashed collector
    PFRedirect.clearStale(anchor: AddressBlock.anchor)       // and blocks from the network map
    Agent.stopStrayNettop()                                  // and its nettop, from versions before 0.9
    agent.onShutdown { agent.firewall.shutdown() }
    Thread.detachNewThread { agent.acceptClients(server, ownerPid: ownerPid, clientUID: clientUID, socketPath: socketPath) }

    agent.adoptOwnProcesses(ownerPid: ownerPid)              // before events flow: Hostwatch's own processes
    // "exit" only keeps the set of Hostwatch's own pids exact; it is never published.
    let events = ["exec", "exit", "fork"] + (kinds.contains("file") ? ["open"] : [])     // fork: who is behind each process
    agent.onShutdown { agent.currentESLogger?.terminate() }
    if ownerPid > 0 { Thread.detachNewThread { agent.watchOwner(ownerPid) } }
    if daemon {
        // No client for a while: nothing is watched until one connects (a service shouldn't work for nobody).
        Thread.detachNewThread { while !agent.wait(2) { agent.checkIdle() } }
        // An update replaced the app: this process is the old binary. Exit once the new app is whole and signed, and
        // launchd (KeepAlive) starts it. Exiting mid-copy got the service refused (exit 78), see UpdateRestart.
        let me = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let app = AppPaths.outerApp
        let look: @Sendable () -> UpdateRestart.Look? = {
            guard let a = try? FileManager.default.attributesOfItem(atPath: me), let modified = a[.modificationDate] as? Date
            else { return nil }
            return UpdateRestart.Look(modified: modified, size: (a[.size] as? NSNumber)?.intValue ?? 0)
        }
        Thread.detachNewThread {
            var update = UpdateRestart(birth: look())
            var saidInvalid = false, saidStuck = false
            while !agent.wait(update.isPending ? 2 : 30) {
                let now = Date(), wasPending = update.isPending
                var step = update.observe(look(), at: now)
                if !wasPending && update.isPending { Agent.log("the app is being updated: waiting until the new version is complete") }
                if step == .verify {
                    step = update.verified(AgentSocket.isIntactOwnApp(app), at: now)
                    if step == .wait && !saidInvalid {
                        saidInvalid = true
                        Agent.log("the new version's signature doesn't check out yet: this version keeps running")
                    }
                }
                if step == .restart {
                    Agent.log("the app was updated: restarting as the new version")
                    agent.sendToAll(AgentEvent(PlannedRestart.fields))
                    agent.requestShutdown()
                }
                if !saidStuck && update.isStuck(at: now) {
                    saidStuck = true
                    Agent.log("the app changed \(Int(UpdateRestart.stuckAfter / 60)) minutes ago and still isn't a whole, signed Hostwatch: this version keeps running")
                }
            }
        }
    }
    Thread.detachNewThread { agent.runTopSampler() }
    // Its own memory once an hour in its log, a leak shows as a steady climb. The log is rotated on the same beat.
    Thread.detachNewThread {
        while true {
            LogRotation.rotateStandardOutput()
            Agent.log("collector memory: \(MemoryFootprint.current() / 1_000_000) MB")
            Thread.sleep(forTimeInterval: 3600)
        }
    }
    if kinds.contains("net") {
        Thread.detachNewThread { agent.runPacketSniffer() }
        Thread.detachNewThread { agent.runConnectionStats() }
        Thread.detachNewThread { agent.pollNetwork(interval: netInterval) }
        Thread.detachNewThread { agent.runNetMap() }
    }
    Agent.log("Hostwatch agent listening on \(socketPath) for \(ownerPid > 0 ? "pid \(ownerPid)" : "uid \(clientUID ?? 0)") "
              + "(\(kinds.sorted().joined(separator: ", ")))")

    var signalSources: [DispatchSourceSignal] = []
    for sig in [SIGINT, SIGTERM] {
        signal(sig, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: sig, queue: .global())
        source.setEventHandler { agent.requestShutdown() }
        source.resume()
        signalSources.append(source)
    }

    // The source runs while there is someone to tell; a service without a client stops it and waits.
    // Endpoint Security directly when this build is entitled (ADR 0018), eslogger otherwise. A source that fails at
    // once (Full Disk Access missing) is tried again after 10 s, then every minute, and the app is told (SensorHealth).
    var nativeES = true
    var backoff = SensorBackoff()
    func record(_ outcome: SensorBackoff.Outcome) -> TimeInterval {
        let step = backoff.record(outcome)
        // The app that launched us reads our exit instead: only a service stays to retry and needs to say it.
        if let status = step.report, daemon || status.watching { agent.reportSensor(status) }
        return step.delay
    }
    while !agent.isStopped {
        if daemon, agent.idle || agent.clientCount == 0 {
            guard agent.waitForClient() else { break }
        }
        var notPermitted = false
        if nativeES {
            switch ESSource.start(events: events, isRepeat: agent.isRepeatedOpen, handler: { raw in
                guard !agent.isStopped, !agent.idle, let ev = agent.normalize(raw) else { return }
                agent.publish(ev)
            }) {
            case .success(let source):
                Agent.log("Endpoint Security client: \(events.joined(separator: " ")) (no eslogger)")
                agent.guardian.setEndpointSecurity("available")
                _ = record(.ran)
                while !agent.isStopped && !agent.idle { _ = agent.wait(1) }
                source.stop()
                Agent.log("Endpoint Security client stopped")
                if !daemon { break }
                continue
            case .failure(let why):
                // Not entitled stays so: eslogger from now on. Anything else (Full Disk Access not granted yet)
                // is tried again next time.
                if !backoff.isOff { Agent.log("Endpoint Security client unavailable (\(why.text)): using eslogger") }
                if why == .notEntitled { nativeES = false }
                notPermitted = why == .notPermitted
                agent.guardian.setEndpointSecurity(why == .notEntitled ? "not_entitled" : why == .notPermitted ? "not_permitted" : "failed",
                                                   detail: why.text)
            }
        }
        let eslogger: Spawned
        do {
            // Already known to be refused: its refusal once a minute would fill the log again.
            eslogger = try Spawned.start("/usr/bin/eslogger", events, stderr: backoff.isOff ? .null : .log("eslogger: "))
        } catch {
            Agent.logError("cannot start eslogger: \(error)")
            if daemon, !agent.wait(5) { continue }
            exit(1)
        }
        agent.ignore(Int(eslogger.pid))
        agent.currentESLogger = eslogger
        if !backoff.isOff { Agent.log("eslogger \(events.joined(separator: " ")) started (PID \(eslogger.pid))") }
        let started = ProcessInfo.processInfo.systemUptime
        var lines = 0
        let reader = LineReader(fd: eslogger.stdout!)
        // One autorelease pool per event: this loop has no run loop to drain one (it kept GBs per hour).
        reader.forEach { line in
            if agent.isStopped || agent.idle { return false }
            lines += 1
            if lines == 1 { _ = record(.ran) }
            guard let raw = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let ev = agent.normalize(raw) else { return true }
            agent.publish(ev)
            return true
        }
        eslogger.terminate()
        eslogger.wait()
        agent.currentESLogger = nil
        agent.unignore(Int(eslogger.pid))
        let outcome = SensorBackoff.outcome(ranFor: ProcessInfo.processInfo.systemUptime - started, lines: lines,
                                            interrupted: agent.isStopped || agent.idle,
                                            notPermitted: notPermitted || !SensorReporter.rootHasFullDiskAccess())
        let delay = record(outcome)
        if !daemon { break }                                  // launched by the app: eslogger ending ends us
        if delay > 0 { agent.waitBeforeRetry(delay) }
    }
    agent.requestShutdown()
    close(server)
    agent.closeAllClients()
    withExtendedLifetime(signalSources) {}
    exit(0)
}
