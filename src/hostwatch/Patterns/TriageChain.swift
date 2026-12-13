import Foundation

/// The whole chain behind a launch, for the AI: each step above it with its command line, what the chain ran just
/// before, the folder it started in, and the first lines of an interpreter's script. One launch alone hides a chain
/// that downloads and then runs, or reads secrets and then connects.
enum TriageChain {
    static let steps = 8
    static let window: Double = 120
    static let beforeCount = 6
    static let scriptBytes = 1_500

    static func context(report: LaunchChainReport, session: String?, cwd: String, before: [String], scriptPath: String?,
                        script: String) -> TriageContext {
        let names = report.steps.reversed().map { CodingAgent.of($0.path)?.title ?? $0.name } + [report.process.name]
        let trail = names.count > 5 ? ([names[0], "…"] + names.suffix(3)).joined(separator: " › ") : names.joined(separator: " › ")
        // Nearest first from the report: the origin's end is what the steps cap keeps, its start is named in the trail.
        let chain = report.steps.prefix(steps).reversed().map(describe)
        return TriageContext(trail: trail, origin: report.summary, session: session, command: report.process.args,
                             chain: chain, cwd: cwd, before: before, scriptPath: scriptPath ?? "", script: script)
    }

    /// A step as one line: its command line, else its path.
    static func describe(_ s: LaunchStep) -> String { s.args.isEmpty ? s.path : s.args }

    /// What the same processes launched in the minutes before this one (history is newest first), oldest first.
    static func before(_ history: [ActivityEvent], event: ActivityEvent, chain: Set<Int>, at: Double) -> [String] {
        var out: [String] = []
        for e in history where e.kind == .exec && e.id != event.id && chain.contains(e.ppid) && e.ts > 0 {
            if e.ts > at { continue }
            if e.ts < at - window { break }
            if e.pid == event.pid, e.target == event.target { continue }
            out.append(e.args.isEmpty ? e.target : e.args)
            if out.count == beforeCount { break }
        }
        return out.reversed()
    }

    /// The start of a script, as text: nothing for a folder, a binary, or a file too big to be a script.
    static func head(_ path: String) -> String {
        var st = stat()
        guard stat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_size < 4_000_000,
              let handle = FileHandle(forReadingAtPath: path) else { return "" }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: scriptBytes)) ?? Data()
        guard !data.contains(0), let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }
}
