import SwiftUI

/// Pattern Composer's approving screen: what you are about to allow, program by program, what will be checked, and the
/// one button that starts it. While the checks run, where they are stands on top, where you look.
struct ComposerApproval: View {
    @ObservedObject var composer: PatternComposer
    let touchID: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let items = composer.chosen, running = composer.stage.running
        VStack(spacing: 0) {
            ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.l) {
                    if running { progress.transition(.opacity) }
                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                        Text("Approve \(items.count.formatted()) \(items.count == 1 ? "Pattern" : "Patterns")").font(.title2.weight(.semibold))
                        Text("For \(composer.list.purpose). They're marked Safe as your decision. Hostwatch keeps recording them, and asks again if a program is replaced.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    ComposerKinds(items: items)
                    VStack(alignment: .leading, spacing: DS.Space.s) {
                        Text("What You Allow").font(.headline)
                        ComposerPrograms(items: items)
                    }
                    if !running {
                        VStack(alignment: .leading, spacing: DS.Space.s) {
                            Text("What Is Checked").font(.headline)
                            checks
                        }
                    }
                }
                .padding(.horizontal, DS.Space.xl).padding(.vertical, DS.Space.l)
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity)
                .id(Self.top)
            }
            .onChange(of: running) { _, now in
                if now { withAnimation(still ? nil : .smooth(duration: 0.3)) { scroll.scrollTo(Self.top, anchor: .top) } }
            }
            }
            ComposerBar(note: running ? "" : line) {
                if composer.stage.running {
                    Button("Stop") { composer.stop() }.buttonStyle(.glass).disabled(composer.stage == .confirming)
                } else {
                    Button("Back to the List") { composer.review() }.buttonStyle(.glass)
                    Button { composer.approve() } label: {
                        Label("Approve with \(touchID ? "Touch ID" : "Password")…", systemImage: touchID ? "touchid" : "lock")
                    }
                    .buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                    .disabled(composer.blocked != nil)
                    .help(composer.blocked ?? "Confirm it's you. What passes the checks is marked Safe.")
                }
            }
        }
    }

    private static let top = "top"

    /// Where the approval is, on top of the page while it runs: the step working now in words, all four as a strip.
    private var progress: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(spacing: DS.Space.m) {
                ProgressView().controlSize(.small)
                Text(line).font(.headline).fixedSize(horizontal: false, vertical: true)
            }
            StepStrip(steps: composer.steps, tint: AreaAccent.patterns)
        }
        .padding(DS.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Approving")
    }

    private var checks: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            ForEach(composer.steps) { step in
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
                    StepStrip.Mark(step: step).frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(step.title)
                        Text(step.help).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: DS.Space.s)
                    if step.id == PatternComposer.secondCheck { checker }
                }
                .accessibilityElement(children: .contain)
                .accessibilityValue(step.word)
            }
        }
        .padding(DS.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    private var checker: some View {
        Picker("Second check", selection: $composer.checker) {
            Text("Claude (Recommended)").tag(AssistantEngine?.some(.claude))
            Text(AssistantEngine.server.title).tag(AssistantEngine?.some(.server))
            if !composer.byAI || composer.checker == nil { Text(composer.byAI ? "Choose…" : "None").tag(AssistantEngine?.none) }
        }
        .labelsHidden().fixedSize().disabled(composer.stage.running)
        .help("A fresh AI call that looks for a trick or a pattern that is too wide. It can only take patterns off.")
    }

    private var line: String {
        switch composer.stage {
        case .confirming: return "Waiting for you to confirm…"
        case .checking: return "Looking for a trick or a pattern that is too wide. It can take a minute."
        case .verifying: return "Checking each program's signature…"
        default: break
        }
        if let note = composer.note { return note }
        if composer.byAI, composer.checker == nil { return "An AI helped with this list, so choose who checks it." }
        guard let checker = composer.checker else { return "Hostwatch's own rules still check each one. Nothing leaves this Mac." }
        let config = CustomAIConfig.address()
        return checker == .server && config.isLocal ? "Your server runs on this Mac. Nothing leaves it."
            : "Your words and these patterns go to \(checker == .server ? config.host : "Anthropic"), secrets masked."
    }
}

/// What a screen of the composer ends with: one line that says where it is, and its buttons.
struct ComposerBar<Buttons: View>: View {
    let note: String
    @ViewBuilder let buttons: Buttons

    var body: some View {
        HStack(spacing: DS.Space.m) {
            Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DS.Space.m)
            HStack(spacing: DS.Space.s) { buttons }.controlSize(.large).fixedSize()
        }
        .padding(.horizontal, DS.Space.xl).padding(.vertical, DS.Space.m)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

/// How many launches, connections and files are among them.
private struct ComposerKinds: View {
    let items: [WorkloadProposal.Item]

    var body: some View {
        HStack(spacing: DS.Space.m) {
            ForEach([EventKind.exec, .file, .net], id: \.self) { kind in
                let n = items.count { $0.kind == kind }
                HStack(spacing: DS.Space.m) {
                    KindTile(kind: kind)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(n.formatted()).font(.title3.weight(.semibold)).monospacedDigit()
                        Text(kind == .exec ? "Programs started" : kind == .file ? "Files and folders" : "Connections").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(DS.Space.m)
                .frame(maxWidth: .infinity)
                .cardSurface(DS.Radius.inset)
                .opacity(n == 0 ? 0.5 : 1)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// The programs, each with who made it and, opened, exactly what it may do.
struct ComposerPrograms: View {
    let items: [WorkloadProposal.Item]

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            ForEach(WorkloadProposal.programs(items)) { p in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: DS.Space.s) {
                        ForEach(p.items) { i in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(i.does).font(.callout)
                                Text(i.pattern).font(DS.Face.data).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(i.pattern)
                                if let precedent = i.precedent {
                                    Label(precedent, systemImage: "person.fill.checkmark").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.top, DS.Space.s).padding(.leading, DS.Space.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    HStack(spacing: DS.Space.s) {
                        Text(p.name).lineLimit(1).truncationMode(.middle)
                        if !p.signer.isEmpty { Text(p.signer).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                        Spacer(minLength: DS.Space.s)
                        CountCapsule(count: p.items.count, noun: "pattern")
                    }
                }
            }
        }
        .padding(DS.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }
}

/// What no list may approve, each with the reason, and the buttons to decide it by itself.
struct ComposerLeft: View {
    @ObservedObject var composer: PatternComposer
    let items: [WorkloadProposal.Left]
    var filtered = false

    var body: some View {
        if items.isEmpty {
            ContentUnavailableView(filtered ? "Nothing Matches" : "Nothing Left Over", systemImage: "person",
                                   description: Text(filtered ? "Change the filter to see the others." : "Everything found may be approved together."))
        } else {
            List(items) { i in
                HStack(spacing: DS.Space.m) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(i.program).lineLimit(1).truncationMode(.middle)
                        Text(i.pattern).font(DS.Face.data).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        Label(i.why.prefix(1).uppercased() + i.why.dropFirst(), systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .help(i.pattern)
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: DS.Space.s)
                    decide(i)
                }
                .padding(.vertical, 2)
                .contextMenu { Button("Show in Patterns") { composer.hooks.show([i.id]) } }
            }
            .listStyle(.inset).scrollContentBackground(.hidden)
        }
    }

    @ViewBuilder private func decide(_ i: WorkloadProposal.Left) -> some View {
        if let status = composer.decided[i.id] {
            StatusPill(status: status)
            Button("Undo") { composer.undo(i.id) }.buttonStyle(.glass).controlSize(.small).accessibilityLabel("Undo \(i.program)")
        } else if composer.deciding == i.id {
            ProgressView().controlSize(.small).accessibilityLabel("Waiting for you to confirm")
        } else {
            HStack(spacing: DS.Space.xs) {
                Button("Safe…") { composer.decide(i.id, .safe) }.help("Read the reason first. Confirm it's you, and only this pattern is marked Safe.")
                    .accessibilityLabel("Mark \(i.program) Safe")
                Button("Suspicious") { composer.decide(i.id, .suspicious) }.help("Not something your work does").accessibilityLabel("Mark \(i.program) Suspicious")
            }
            .buttonStyle(.glass).controlSize(.small).fixedSize()
            .disabled(composer.deciding != nil || composer.stage.running)
        }
    }
}
