import SwiftUI

/// What the window shows apart from the work itself (no @State macro with the command line tools).
@MainActor final class PatternComposerState: ObservableObject {
    enum Side: Hashable { case approve, left }
    @Published var side = Side.approve
    @Published var filter = ""
    @Published var term = ""
    @Published var selection: Set<String> = []
    let touchID = AppDelegate.hasTouchID       // asks a system service, so not on every redraw
}

/// Pattern Composer: say what work you do, see its new patterns by program, approve them together. One window, four
/// screens: the words, the list, approving it, what happened. source: docs/adr/0037-workload-approval.md
struct PatternComposerView: View {
    @ObservedObject var composer: PatternComposer
    let close: () -> Void
    @StateObject private var state = PatternComposerState()
    @FocusState private var typing: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        VStack(spacing: 0) {
            StepStrip(steps: composer.screens, tint: AreaAccent.patterns)
                .padding(.horizontal, DS.Space.xl).padding(.top, DS.Space.xl).padding(.bottom, DS.Space.l)
                .frame(maxWidth: .infinity)
            Divider()
            Group {
                switch composer.stage {
                case .describe, .finding: describe
                case .review: ComposerReview(composer: composer, state: state)
                case .approve, .confirming, .checking, .verifying: ComposerApproval(composer: composer, touchID: state.touchID)
                case .stopped, .done, .takenBack: ComposerResult(composer: composer, close: close)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PageBackdrop(accent: AreaAccent.patterns))
        .animation(still ? nil : .smooth(duration: 0.2), value: composer.stage)
        .onChange(of: composer.stage) { _, stage in
            if stage == .finding { (state.side, state.filter, state.selection) = (.approve, "", []) }
        }
    }

    // MARK: The words

    private var describe: some View {
        let finding = composer.stage == .finding
        return ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text("What work do you do on this Mac?").font(.title2.weight(.semibold))
                    Text("Hostwatch finds its new patterns and leaves out what is risky. You approve the rest together.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                HStack(alignment: .bottom, spacing: DS.Space.m) {
                    TextField("Your work", text: $composer.text, prompt: Text("I started iOS development and need simulators"), axis: .vertical)
                        .textFieldStyle(.plain).font(.title3).lineLimit(1...4)
                        .focused($typing)
                        .onSubmit { composer.find() }
                        .padding(.vertical, DS.Space.xs)
                    Button { composer.find() } label: {
                        HStack(spacing: 6) {
                            if finding { ProgressView().controlSize(.small) }
                            Text(finding ? "Finding…" : "Find Patterns")
                        }
                    }
                    .buttonStyle(.glassProminent).controlSize(.large)
                    .disabled(!composer.canFind)
                    .help("Looks in what Hostwatch recorded. No AI is asked.")
                }
                .padding(DS.Space.l)
                .cardSurface()
                if let note = composer.note { Label(note, systemImage: "info.circle").font(.callout).foregroundStyle(.secondary) }
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Add Kinds of Work").font(.headline)
                        Text("Their words join yours. Find Patterns looks for all of it together.").font(.callout).foregroundStyle(.secondary)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: DS.Space.m)], spacing: DS.Space.m) {
                        ForEach(kinds) { k in
                            WorkKindCard(kind: k, count: composer.counts[k.id] ?? 0, on: composer.picked(k)) { composer.pick(k) }.disabled(finding)
                        }
                    }
                }
            }
            .padding(DS.Space.xl)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onAppear { typing = true }
    }

    /// Those with something new first.
    private var kinds: [WorkKind] {
        WorkKind.all.enumerated().sorted { a, b in
            let x = composer.counts[a.element.id] ?? 0, y = composer.counts[b.element.id] ?? 0
            return x == y ? a.offset < b.offset : x > y
        }.map(\.element)
    }
}

/// One kind of work: what it is, and how many new patterns carry its names.
struct WorkKindCard: View {
    let kind: WorkKind
    let count: Int
    let on: Bool
    let pick: () -> Void

    /// Each kind its own colour, so the grid is read by colour and symbol at a glance. Never red or green: those are
    /// status colours. Grey when there is nothing new.
    static func colour(_ id: String) -> Color {
        switch id {
        case "apple": .blue
        case "android": .mint
        case "web": .teal
        case "containers": .brown
        case "vm": .gray
        case "devops": .orange
        case "cloud": .cyan
        case "python": .yellow
        case "systems": .indigo
        case "databases": .purple
        case "localai": .pink
        case "games": .purple
        case "media": .orange
        case "design": .pink
        default: AreaAccent.patterns
        }
    }

    var body: some View {
        Button(action: pick) {
            HStack(spacing: DS.Space.m) {
                SymbolTile(symbol: kind.symbol, color: count > 0 ? Self.colour(kind.id) : .secondary, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(kind.title).lineLimit(1)
                    Text(count == 0 ? "Nothing new" : "\(count.formatted()) new pattern\(count == 1 ? "" : "s")")
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "plus.circle")
                    .foregroundStyle(on ? AnyShapeStyle(AreaAccent.patterns) : AnyShapeStyle(.tertiary)).imageScale(.large)
            }
            .padding(DS.Space.m)
            .cardSurface(DS.Radius.inset)
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).strokeBorder(on ? AreaAccent.patterns.opacity(0.7) : .clear, lineWidth: 1.5))
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(on ? "Take “\(kind.words)” out of your words" : "Add “\(kind.words)” to your words")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: The list

private struct ComposerReview: View {
    @ObservedObject var composer: PatternComposer
    @ObservedObject var state: PatternComposerState

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            header
            terms
            bar
            Group {
                if state.side == .approve { ComposerItems(composer: composer, state: state) } else { ComposerLeft(composer: composer, items: left, filtered: !state.filter.isEmpty) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .listCard()
        }
        .padding(.horizontal, DS.Space.xl).padding(.top, DS.Space.l).padding(.bottom, DS.Space.m)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            let n = composer.chosen.count
            ComposerBar(note: composer.note ?? "Nothing is marked yet. Next you see what you allow and how it is checked.") {
                Button("Continue with \(n.formatted())") { composer.next() }
                    .buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                    .disabled(n == 0 || composer.deciding != nil)
                    .help(n == 0 ? "Tick at least one pattern." : "See what you approve before you do")
            }
        }
    }

    private var ready: Bool { composer.stage == .review }
    private var left: [WorkloadProposal.Left] {
        state.filter.isEmpty ? composer.list.left
            : composer.list.left.filter { i in [i.program, i.pattern, i.why].contains { $0.localizedCaseInsensitiveContains(state.filter) } }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(composer.list.purpose).font(.title2.weight(.semibold)).lineLimit(1)
                Text("“\(composer.text)”").font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: DS.Space.m)
            HeaderActions {
                Button("Change Work…") { composer.edit() }.disabled(!ready).help("Back to your words and the kinds of work")
            }
        }
    }

    /// What was looked for, yours to trim or extend.
    private var terms: some View {
        HStack(spacing: DS.Space.s) {
            Text("Looking for").font(.caption).foregroundStyle(.secondary).fixedSize()
            ScrollView(.horizontal) {
                HStack(spacing: DS.Space.xs) {
                    ForEach(composer.terms, id: \.self) { t in
                        HStack(spacing: 4) {
                            Text(t).font(DS.Face.data)
                            Button { composer.remove(term: t) } label: { Image(systemName: "xmark").font(DS.Face.mark) }
                                .buttonStyle(.plain).foregroundStyle(.secondary)
                                .help("Don't look for \(t)").accessibilityLabel("Don't look for \(t)")
                        }
                        .padding(.horizontal, DS.Space.s).padding(.vertical, 3)
                        .background(DS.insetFill, in: Capsule())
                    }
                    TextField("Add a name", text: $state.term, prompt: Text("Add a name"))
                        .textFieldStyle(.roundedBorder).controlSize(.small).frame(width: 110)
                        .onSubmit { composer.add(term: state.term); state.term = "" }
                }
            }
            .scrollIndicators(.never)
            if composer.checker != nil {
                AIGlowButton(title: composer.suggesting ? "Asking…" : "Find More with AI") { composer.suggest() }
                    .controlSize(.small).disabled(composer.suggesting)
                    .help("Asks for more names this work uses. Only your own words are sent.")
            }
        }
        .disabled(!ready)
    }

    private var bar: some View {
        HStack(spacing: DS.Space.s) {
            IconSegments(selection: $state.side, items: [
                .init(value: .approve, title: "To Approve \(composer.list.items.count)", symbol: "checklist"),
                .init(value: .left, title: "Left for You \(composer.list.left.count)", symbol: "person", help: "What Hostwatch won't approve in a list, each with the reason. Decide them here one by one."),
            ])
            TextField("Filter", text: $state.filter, prompt: Text("Filter")).textFieldStyle(.roundedBorder).frame(maxWidth: 200)
            Spacer(minLength: 0)
            if state.side == .approve, !composer.list.items.isEmpty {
                let all = composer.off.isEmpty
                Button(all ? "Untick All" : "Tick All") { composer.tick(composer.list.items.map(\.id), on: !all) }.disabled(!ready)
            }
        }
        .buttonStyle(.glass).controlSize(.small)
    }
}

/// The patterns by program, ticked. Arrows move, Space ticks what is selected.
private struct ComposerItems: View {
    @ObservedObject var composer: PatternComposer
    @ObservedObject var state: PatternComposerState

    private var programs: [WorkloadProposal.Program] {
        let shown = state.filter.isEmpty ? composer.list.items
            : composer.list.items.filter { i in [i.program, i.pattern, i.does, i.signer].contains { $0.localizedCaseInsensitiveContains(state.filter) } }
        return WorkloadProposal.programs(shown)
    }

    var body: some View {
        let programs = programs, ready = composer.stage == .review
        if programs.isEmpty {
            ContentUnavailableView {
                Label(state.filter.isEmpty ? "No New Patterns" : "Nothing Matches", systemImage: "checklist")
            } description: {
                Text(!state.filter.isEmpty ? "Change the filter to see the others."
                     : composer.list.left.isEmpty ? "Add a name this work uses, or use the tools for a while and come back." : "What was found is yours to decide one by one, under Left for You.")
            }
        } else {
            List(selection: $state.selection) {
                ForEach(programs) { p in
                    Section {
                        ForEach(p.items) { item in row(item).tag(item.id).listRowSeparator(.hidden) }
                    } header: {
                        Toggle(sources: p.items.map { ticked($0.id) }, isOn: \.self) {
                            HStack(spacing: DS.Space.s) {
                                Text(p.name).font(.headline).foregroundStyle(.primary).lineLimit(1).truncationMode(.middle)
                                if !p.signer.isEmpty { Text(p.signer).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                                CountCapsule(count: p.items.count, noun: "pattern")
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                if composer.list.more > 0 {
                    Text("\(composer.list.more.formatted()) more match. Find again after these.").font(.caption).foregroundStyle(.secondary).selectionDisabled()
                }
            }
            .listStyle(.inset).scrollContentBackground(.hidden)
            .disabled(!ready)
            .onKeyPress(.space) {
                let keys = Array(state.selection)
                guard !keys.isEmpty else { return .ignored }
                composer.tick(keys, on: keys.contains(where: composer.off.contains))
                return .handled
            }
        }
    }

    private func ticked(_ key: String) -> Binding<Bool> {
        Binding { !composer.off.contains(key) } set: { composer.tick([key], on: $0) }
    }

    private func row(_ item: WorkloadProposal.Item) -> some View {
        HStack(spacing: DS.Space.s) {
            Toggle(isOn: ticked(item.id)) { EmptyView() }.toggleStyle(.checkbox).labelsHidden()
                .accessibilityLabel("\(item.does), \(item.pattern)")
            KindTile(kind: item.kind)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.does).lineLimit(1)
                Text(item.pattern).font(DS.Face.data).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                if let precedent = item.precedent {
                    Label(precedent, systemImage: "person.fill.checkmark").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .help("From your own decisions and answers in the Decision Log")
                }
            }
            Spacer(minLength: DS.Space.s)
            Text("\(item.count.formatted())×").font(.caption).monospacedDigit().foregroundStyle(.secondary).help("Times seen")
        }
        .padding(.vertical, 2)
        .help(item.pattern)
        .contextMenu { Button("Show in Patterns") { composer.hooks.show([item.id]) } }
    }
}

extension PatternComposer {
    static let secondCheck = "Second check"

    /// The four screens, for the strip on top.
    var screens: [StepStrip.Step] {
        let now = switch stage { case .describe, .finding: 0; case .review: 1; case .approve, .confirming, .checking, .verifying: 2; case .stopped: 2; case .done, .takenBack: 4 }
        let stopped = if case .stopped = stage { true } else { false }
        return [("Your Work", "text.bubble"), ("Choose", "checklist"), ("Approve", "touchid"), ("Done", "checkmark.seal")].enumerated().map { i, s in
            .init(title: s.0, symbol: s.1, state: i < now ? .done : i > now ? .waiting : stopped ? .failed : .current)
        }
    }

    /// The checks an approval goes through, and where it is now.
    var steps: [StepStrip.Step] {
        func state(_ n: Int, _ now: Int) -> StepStrip.Step.State { n < now ? .done : n == now ? .working : .waiting }
        let now = switch stage { case .confirming: 1; case .checking: 2; case .verifying: 3; default: 0 }
        return [
            .init(title: "Rules", symbol: "checklist", state: .done, help: "Risky, wide and sensitive patterns are already left for you."),
            .init(title: "You", symbol: "touchid", state: now == 0 ? .waiting : state(1, now), help: "Touch ID, Apple Watch or your password."),
            .init(title: Self.secondCheck, symbol: "eye", state: checker == nil ? .skipped : now == 0 ? .waiting : state(2, now), help: "A strict AI call looks for a trick. It can only take patterns off."),
            .init(title: "Signatures", symbol: "signature", state: now == 0 ? .waiting : state(3, now), help: "Each program is checked once more, right before it is marked."),
        ]
    }
}

// MARK: What happened

private struct ComposerResult: View {
    @ObservedObject var composer: PatternComposer
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: DS.Space.l) {
                    switch composer.stage {
                    case .done(let marked, let kept) where marked.isEmpty:
                        head("exclamationmark.triangle.fill", DS.attention, "Nothing Was Marked", "No pattern passed the checks. They stay New. Decide them here one by one if you know them.")
                        reasons(kept)
                    case .done(let marked, let kept):
                        head("checkmark.circle.fill", .green, marked.count == 1 ? "1 Pattern Is Safe" : "\(marked.count.formatted()) Patterns Are Safe",
                             "For \(composer.list.purpose). They're in the decision log as yours.")
                        ComposerPrograms(items: composer.list.items.filter { marked.contains($0.id) })
                        reasons(kept)
                    case .takenBack: head("arrow.uturn.backward.circle.fill", .secondary, "Taken Back", "The patterns are New again.")
                    case .stopped(let why):
                        head("exclamationmark.triangle.fill", DS.attention, "Stopped", why)
                        if !composer.suspects.isEmpty {
                            VStack(alignment: .leading, spacing: DS.Space.s) {
                                Text("What It Stopped On").font(.headline)
                                Text("Leave these out and the list is made again without them. A line in your words keeps them off next time. "
                                     + "Or change your words to say the work more exactly. If you know one is yours, mark it Safe yourself, with Touch ID.")
                                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                ComposerLeft(composer: composer, items: composer.doubted)
                                    .frame(height: min(CGFloat(composer.doubted.count) * 72 + 24, 280)).listCard()
                            }
                        }
                    default: EmptyView()
                    }
                }
                .padding(DS.Space.xl)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            ComposerBar(note: composer.note ?? "") {
                switch composer.stage {
                case .done(let marked, _) where !marked.isEmpty:
                    Button("Undo") { composer.takeBack() }.help("Make them New again")
                    Button("Compose Another") { composer.startOver() }
                case .takenBack:
                    Button("Back to the List") { composer.review() }
                    Button("Compose Another") { composer.startOver() }
                case .stopped:
                    Button("Back to the List") { composer.review() }
                    Button("Change Your Words") { composer.edit() }.help("Say the work more exactly, then find again")
                default: Button("Back to the List") { composer.review() }
                }
                if case .stopped = composer.stage, !composer.suspects.isEmpty {
                    Button("Done", action: close)
                    Button(composer.suspects.count == 1 ? "Leave It Out" : "Leave Them Out") { composer.leaveOutSuspects() }
                        .buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                        .help("Make the list again without what the second check stopped on")
                } else {
                    Button("Done", action: close).buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                }
            }
            .buttonStyle(.glass)
        }
    }

    private func head(_ symbol: String, _ tint: Color, _ title: String, _ text: String) -> some View {
        VStack(spacing: DS.Space.s) {
            Image(systemName: symbol).font(.largeTitle).foregroundStyle(tint).accessibilityHidden(true)
            Text(title).font(.title2.weight(.semibold))
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func reasons(_ kept: [WorkloadProposal.Left]) -> some View {
        if !kept.isEmpty {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                Text(kept.count == 1 ? "1 Stays New" : "\(kept.count.formatted()) Stay New").font(.headline)
                ComposerLeft(composer: composer, items: kept).frame(height: min(CGFloat(kept.count) * 72 + 24, 280)).listCard()
            }
        }
    }
}

// MARK: From the chat

/// The assistant's list in the chat: how many, and the way to Pattern Composer, where you approve.
struct AssistantProposalCard: View {
    let proposal: Assistant.Proposal
    @ObservedObject var composer: PatternComposer

    var body: some View {
        let n = proposal.list.items.count, left = proposal.list.left.count
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                SymbolTile(symbol: "checklist", color: AreaAccent.patterns, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(proposal.list.purpose).font(.headline).lineLimit(1)
                    Text("\(n.formatted()) to approve, \(left.formatted()) left for you").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            switch composer.outcomes[proposal.id] {
            case .marked(let count): Label(count == 1 ? "1 pattern marked Safe" : "\(count.formatted()) patterns marked Safe", systemImage: count > 0 ? "checkmark.circle.fill" : "minus.circle").font(.callout)
            case .stopped: Label("Stopped. Nothing was marked.", systemImage: "exclamationmark.triangle").font(.callout)
            case .takenBack: Label("Taken back", systemImage: "arrow.uturn.backward").font(.callout)
            case nil: EmptyView()
            }
            Button("Review in Pattern Composer…") { composer.take(proposal) }
                .buttonStyle(.glass)
                .help("See the list by program, and approve it there")
        }
        .padding(DS.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
    }
}
