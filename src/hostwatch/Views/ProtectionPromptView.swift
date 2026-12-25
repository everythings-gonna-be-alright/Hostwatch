import AppKit
import SwiftUI

/// "curl wants to run": a launch or file access the collector holds, with the time it will wait. macOS gives
/// Endpoint Security a few seconds, so the panel says what happens if you don't answer.
struct ProtectionPromptView: View {
    let ask: ProtectionAsk
    let chain: LaunchChainReport
    /// The protected card's or your place's name ("SSH keys", "contracts").
    var place: String? = nil
    /// Paused the Ctrl+Z way, from your shell: say how to bring it back after Allow.
    var fgHint = false
    /// Folders Always Allow in Folder may name, nearest first (`ProtectionMonitor.folderChoices`).
    var folders: [String] = []
    /// Its clock waits while you answer the others (ADR 0049).
    var waits: (Date) -> Bool = { _ in false }
    /// You let this many programs into this folder this session: offer your developer tools there.
    var tools: (folder: String, programs: Int)? = nil
    var allowTools: (String) -> Void = { _ in }
    /// The protected folder whose "Your projects' own tools" would let this through, turned on (ADR 0050).
    var projects: String? = nil
    var trustProjects: () -> Void = {}
    let respond: (ProtectionMonitor.PromptAnswer) -> Void

    /// How often it was asked while waiting, and the other files the answer covers.
    static func repeated(_ ask: ProtectionAsk) -> String {
        let times = "Asked \(ask.repeats + 1) times while waiting"
        guard !ask.alsoFiles.isEmpty else { return times + ". Your answer covers each one." }
        let names = ask.alsoFiles.prefix(3).map { ($0 as NSString).lastPathComponent }
        let more = ask.alsoFiles.count - names.count
        return times + ". Your answer also covers " + names.joined(separator: ", ") + (more > 0 ? " and \(more) more." : ".")
    }

    /// "curl wants to run", "python3 wants to read SSH keys": also the deck's "Next:" line.
    static func title(_ ask: ProtectionAsk, place: String?) -> String {
        let name = ask.event.name
        if ask.area == .launches { return "\(name) wants to run" }
        let verb = ask.into ? nil : ask.op.title
        return "\(name) wants to \(verb ?? (ask.event.extra.contains("w") ? "change" : "read")) \(place ?? "a protected file")"
    }

    var body: some View {
        let launch = ask.area == .launches
        QuestionSplit(kind: launch ? .exec : .file, kindTitle: launch ? "Program launch" : "Protected file",
                      kindNote: launch ? "A program wants to start" : "A program wants a file you protect",
                      icon: ProcessIcons.icon(ask.event.proc), title: Self.title(ask, place: place),
                      subject: launch ? ("Runs", ask.event.args.isEmpty ? ask.event.proc : ask.event.args) : ("Opens", ask.event.target)) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, Int(ask.deadline.timeIntervalSince(context.date).rounded(.up)))
                if waits(context.date) {
                    Label("Waits while you answer", systemImage: "timer")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    // Paused by Hostwatch: it goes on without an answer. Else blocked.
                    Label(ask.reactive ? "Continues in \(left) s" : "Blocks in \(left) s", systemImage: "timer")
                        .font(.callout.monospacedDigit()).foregroundStyle(.orange)
                }
            }
        } detail: {
            Text(ask.reason).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if ask.repeats > 0 {
                Text(Self.repeated(ask))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let what = ask.op.sentence(other: ask.other, into: ask.into) {
                Text(what).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let projects {
                Text("It's one of your project's own tools. Turn on Your projects' own tools for \(projects) to stop these questions.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Turn On for \(projects)", action: trustProjects)
                    .buttonStyle(.glass)
                    .help("In your repositories in \(projects), your shells, git, coding agent and toolchains read and change files without asking. Their secrets (.env, keys) are still asked about")
            }
            if let tools {
                let name = (tools.folder as NSString).lastPathComponent
                Text("You let \(tools.programs) programs into \(name) this session.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Allow Developer Tools Here") { allowTools(tools.folder) }
                    .buttonStyle(.glass)
                    .help("Until you quit, programs that aren't shells, interpreters or downloads open files in \(name) without asking")
            }
        } facts: {
            LaunchChainColumn(report: chain)
            if ask.reactive {
                Text(launch ? "It started and is paused until you answer."
                     : "It opened the file and is paused until you answer. Block stops it.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if fgHint {
                Label("Your shell shows it as stopped. After Allow it goes on in the background: type fg in your terminal to bring it back.",
                      systemImage: "terminal")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        } judgement: {
            if let verdict = ask.aiVerdict {
                AIConclusion(verdict: verdict, limit: ask.aiLimit, why: ask.aiWhy)
            } else {
                // No answer, or no model: one quiet line.
                Label(ask.aiNote ?? "No AI looked at this one", systemImage: "sparkles")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } answers: {
            // No answer in time: ProtectionQuestions expires it, shown or not.
            QuestionAnswers(alwaysBlock: { respond(.block) }, blockOnce: { respond(.blockOnce) },
                            allowOnce: { respond(.allowOnce) }, alwaysAllow: { respond(.alwaysAllow) },
                            help: ("Stop it, and mark its pattern Blocked: it's stopped every time",
                                   "Stop it this time. Next time you're asked again",
                                   "Let it go on this time. Next time you're asked again",
                                   "Let it go on, and mark its pattern Safe"),
                            folders: folders, allowFolder: { respond(.allowFolder($0)) },
                            forSession: ask.again)
        }
    }
}

/// The AI's conclusion, at the top of a question's judgement pane, which it washes in its colour: the verdict as a
/// headline in its colour, the confidence, the reason, and, when the case is yours whatever the AI says, why. Shared
/// by every question (launch, file, connection).
struct AIConclusion: View {
    let verdict: LocalVerdict
    let limit: String?
    /// What Hostwatch checked itself and showed the AI: the facts behind the verdict.
    var why: LiveAICheck.AIWhy? = nil

    private var headline: String {
        switch verdict.verdict {
        case .safe: "AI thinks it's safe"
        case .suspicious: "AI thinks it's suspicious"
        case .dangerous: "AI thinks it's dangerous"
        case .unknown: "AI isn't sure"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").font(.title3.weight(.bold)).foregroundStyle(verdict.verdict.color)
                Text(headline).font(.title3.weight(.bold)).foregroundStyle(verdict.verdict.color)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            Text("\(verdict.confidence.rawValue.capitalized) confidence")
                .font(.caption.weight(.semibold)).foregroundStyle(verdict.verdict.color)
                .padding(.horizontal, DS.Space.s).padding(.vertical, 3)
                .background(Capsule().fill(verdict.verdict.color.opacity(0.16)))
            if !verdict.reason.isEmpty {
                Text(verdict.reason).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            // Where it was started isn't repeated here: the launch chain beside it says it.
            if let why, !(why.signs.isEmpty && why.risk.isEmpty) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Why").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(why.signs, id: \.self) { sign in
                        Label(sign.prefix(1).uppercased() + sign.dropFirst(), systemImage: "exclamationmark.triangle.fill")
                    }
                    if !why.risk.isEmpty { Label(why.risk.prefix(1).uppercased() + why.risk.dropFirst(), systemImage: "shield.lefthalf.filled") }
                }
                .font(.caption)
                .symbolRenderingMode(.hierarchical)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
            }
            if let limit {
                Label("Yours to decide: \(limit).", systemImage: "hand.raised")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .preference(key: QuestionTint.self, value: verdict.verdict.color)       // the pane it sits on is its card
        .accessibilityElement(children: .combine)
    }
}
