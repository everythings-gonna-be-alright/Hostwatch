import SwiftUI

/// The Patterns and Protection tabs. Every pattern is decided by you, a rule, the baseline (code signatures) or an AI
/// suggestion you accepted: *Needs You* is what's still New, *Rules* is what decides automatically, *Decided Patterns* shows
/// who decided what. Protection's pages are what it does with those decisions.
enum RulesSegment: Int, CaseIterable {
    case allPatterns, needsYou, rules, decided, protectionOverview, protectedFiles, protectionFound, firewall, packages, decisionLog
    case launchKinds                                    // last, so the pages before keep their numbers

    /// The Protection tab's pages; the rest belong to the Patterns tab.
    var isProtection: Bool { rawValue >= RulesSegment.protectionOverview.rawValue }
    /// The window tab holding this page.
    var windowTab: Int { isProtection ? 4 : 1 }
}

/// Which page each of the two tabs shows: Patterns (the table, Needs You, Rules, Decided Patterns) and Protection.
final class RulesTabState: ObservableObject {
    @Published var patterns: RulesSegment = .allPatterns
    @Published var protection: RulesSegment = .protectionOverview

    /// Shows a page in whichever tab holds it.
    func open(_ page: RulesSegment) {
        if page.isProtection { protection = page } else { patterns = page }
    }

    /// Each tab's sidebar can be hidden, for a wider table; remembered between launches.
    @Published var patternsSidebar = UserDefaults.standard.object(forKey: "patternsSidebar") as? Bool ?? true {
        didSet { UserDefaults.standard.set(patternsSidebar, forKey: "patternsSidebar") }
    }
    @Published var protectionSidebar = UserDefaults.standard.object(forKey: "protectionSidebar") as? Bool ?? true {
        didSet { UserDefaults.standard.set(protectionSidebar, forKey: "protectionSidebar") }
    }

    /// Whether this window tab has a sidebar, and whether it's showing.
    static func hasSidebar(_ windowTab: Int) -> Bool { windowTab == 1 || windowTab == 4 }
    func sidebarShown(_ windowTab: Int) -> Bool { windowTab == 4 ? protectionSidebar : patternsSidebar }
    func toggleSidebar(_ windowTab: Int) {
        if windowTab == 4 { protectionSidebar.toggle() } else if windowTab == 1 { patternsSidebar.toggle() }
    }
}

/// The two tabs built on this view: the same sidebar style, each with its own section.
enum RulesScope { case patterns, protection }

struct RulesView: View {
    @ObservedObject var book: RuleBook
    @ObservedObject var signatures: SignatureStore
    @ObservedObject var classifier: PatternClassifier
    @ObservedObject var baseline: BaselineLearner
    @ObservedObject var tab: RulesTabState
    var scope: RulesScope = .patterns
    /// The Patterns tab's main page, the table (full height, it scrolls by itself).
    var allPatterns: AnyView? = nil
    /// Launch and file protection (its own segment: the toolbar has no room, and these are rules too).
    var protection: ProtectionMonitor? = nil
    /// The network map's blocks, listed on Protection ▸ Network with the firewall's.
    var networkMap: NetworkMapStore? = nil
    /// The network firewall's settings: protection for connections, next to launches and files.
    var firewall: FirewallMonitor? = nil
    /// Malicious packages in your projects (ADR 0024).
    var packages: PackageGuard? = nil
    /// Every decision you made, with its time (Protection ▸ Decision Log).
    var decisions: DecisionLog? = nil
    /// Opens Patterns filtered to an app.
    var showPatterns: (String) -> Void = { _ in }
    /// Opens Patterns showing exactly these patterns.
    var showKeys: (String, [String]) -> Void = { _, _ in }
    /// Opens a page in whichever tab holds it, switching tabs (Decided Patterns ↔ Decision Log).
    var openPage: (RulesSegment) -> Void = { _ in }
    /// Opens the Network tab (the firewall's connections).
    var showNetwork: () -> Void = {}
    /// This tab is in front of a window on screen. The views here watch their stores themselves, so a hidden or
    /// minimized tab still redraws: it leaves the Found badge's count of every connection for when it's seen.
    var onScreen = true
    /// The detail's visible height, for pages that fill a tall window (the Protection overview).
    @StateObject private var viewport = ViewportState()
    @StateObject private var sections = VisitedTabs()
    @Environment(\.askBarRoom) private var askBarRoom
    @StateObject private var found = ViewMemo<[(FirewallEntry, FirewallDecision)]>()

    private var review: [BaselineReport.Group] { baseline.report?.review ?? [] }

    /// What the firewall would block or ask about (or does): part of Protection's Found and Overview.
    private var connections: () -> [(FirewallEntry, FirewallDecision)] {
        // Once per change of the firewall or the patterns: the sidebar's badge, the Overview and Found all ask.
        { [firewall, signatures, found, onScreen] in
            found.value([firewall?.changes ?? 0, signatures.revision], live: onScreen) {
                firewall?.list(status: { signatures.status(forKey: $0) }, byYou: { signatures.decidedByYou($0) }) ?? []
            }
        }
    }
    private var waiting: Int { review.count + book.proposals.count }
    /// Connections the firewall would block on its own: Found's badge counts them with launches and files.
    private var networkStops: () -> Int {
        { [connections, onScreen] in onScreen ? connections().filter { $0.1.verdict == .block && !$0.1.byYou }.count : 0 }
    }

    var body: some View {
        let _ = signatures.revision
        // A source list, as System Settings and Mail do it: two groups of pages, a badge only where something
        // waits for you. A row of four segments mixed the two groups and had no room to grow.
        HStack(spacing: 0) {
            // Expanded: the full sidebar. Collapsed: a rail of icons, so where you are and what waits stay in view.
            if scope == .patterns ? tab.patternsSidebar : tab.protectionSidebar {
                sidebar
            } else {
                rail
            }
            detail                  // no divider: the glass pane floats, its edge is the separation
        }
    }

    private var page: RulesSegment { scope == .patterns ? tab.patterns : tab.protection }

    /// The full sidebar: one header row with the section's title and, level with it, the button that collapses the
    /// sidebar to its rail. The list below carries no header of its own.
    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text(scope == .patterns ? "Patterns" : "Protection")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                SidebarCollapseButton(collapsed: false) { toggle() }
            }
            .padding(.leading, 18)
            .padding(.trailing, 8)
            .padding(.top, 10)
            list
        }
        .frame(width: SidebarMetrics.width)
        .modifier(SidebarGlass())
    }

    private var list: some View {
        List(selection: Binding<RulesSegment?>(get: { page }, set: { if let s = $0 { tab.open(s) } })) {
            if scope == .patterns {
                Section {
                    Label("All Patterns", systemImage: "square.stack.3d.up").tag(RulesSegment.allPatterns)
                    Label("Needs You", systemImage: "tray.full").badge(waiting).tag(RulesSegment.needsYou)
                    Label("Rules", systemImage: "checklist").tag(RulesSegment.rules)
                    Label("Decided Patterns", systemImage: "person.crop.circle.badge.checkmark").tag(RulesSegment.decided)
                }
            } else if let protection {
                Section {
                    ProtectionSidebarRows(protection: protection, firewall: firewall, networkStops: networkStops)
                    if let packages { PackagesSidebarRow(packages: packages) }
                    if decisions != nil {
                        Label("Decision Log", systemImage: "clock.arrow.circlepath").tag(RulesSegment.decisionLog)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
    }

    private func toggle() {
        withAnimation(.snappy(duration: 0.22)) { tab.toggleSidebar(scope == .patterns ? 1 : 4) }
    }

    private var rail: some View {
        SidebarRail(expand: toggle) {
            if scope == .patterns {
                RailButton(symbol: "square.stack.3d.up", title: "All Patterns", selected: page == .allPatterns) { tab.open(.allPatterns) }
                RailButton(symbol: "tray.full", title: "Needs You", badge: waiting, selected: page == .needsYou) { tab.open(.needsYou) }
                RailButton(symbol: "checklist", title: "Rules", selected: page == .rules) { tab.open(.rules) }
                RailButton(symbol: "person.crop.circle.badge.checkmark", title: "Decided Patterns", selected: page == .decided) { tab.open(.decided) }
            } else if let protection {
                ProtectionRailItems(protection: protection, firewall: firewall, networkStops: networkStops, page: page, open: { tab.open($0) })
                if let packages { PackagesRailButton(packages: packages, page: page, open: { tab.open($0) }) }
                if decisions != nil {
                    RailButton(symbol: "clock.arrow.circlepath", title: "Decision Log", selected: page == .decisionLog) {
                        tab.open(.decisionLog)
                    }
                }
            }
        }
    }

    /// The sections switch as the tabs do (`PageDeck`): each stays alive once built, a placeholder answers the click.
    /// Built in the switch's frame, a section took 86 to 237 ms (the demo's sectiontiming).
    private var detail: some View {
        VStack(spacing: 0) {
            PageDeck(deck: sections, current: page.rawValue) { p in section(RulesSegment(rawValue: p) ?? page) }
            if page != .allPatterns {
                Divider()
                StatusBar {
                    Text(footer)
                    Spacer()
                    Text("\(signatures.yourDecisionCount) of your decisions")
                }
            }
        }
        // The other sections of this tab, built ahead one at a time once the window has settled.
        .task {
            try? await Task.sleep(for: .seconds(6))
            for p in RulesSegment.allCases where p.isProtection == (scope == .protection) && !sections.tabs.contains(p.rawValue) {
                try? await Task.sleep(for: .seconds(1))
                sections.tabs.insert(p.rawValue)
            }
        }
    }

    @ViewBuilder private func section(_ page: RulesSegment) -> some View {
        if page == .allPatterns {
            if let allPatterns { allPatterns.frame(maxWidth: .infinity, maxHeight: .infinity) }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    switch page {
                    case .allPatterns: EmptyView()
                    case .needsYou: needsYou
                    case .rules: baselineSection; learnedSection
                    case .decided: DecidedView(signatures: signatures, showKeys: showKeys,
                                               openLog: decisions == nil ? nil : { openPage(.decisionLog) })
                    case .firewall:
                        if let firewall {
                            NetworkFirewallPage(firewall: firewall, signatures: signatures, showNetwork: showNetwork,
                                               openFound: { tab.open(.protectionFound) }, protection: protection,
                                               networkMap: networkMap)
                        }
                    case .packages:
                        if let packages { PackagesPage(packages: packages) }
                    case .decisionLog:
                        if let decisions {
                            DecisionLogPage(log: decisions, showPattern: { showKeys("From the Decision Log", [$0]) },
                                            openDecided: { openPage(.decided) })
                        }
                    case .protectionOverview, .protectedFiles, .protectionFound, .launchKinds:
                        if let protection {
                            ProtectionView(protection: protection, firewall: firewall, connections: connections,
                                           markConnection: { [firewall, signatures] entry, status in
                                               firewall?.mark(status, keys: [entry.facts.patternKey], in: signatures,
                                                              note: status == .safe ? "allowed in Protection" : "blocked in Protection")
                                           },
                                           page: page, mark: { keys, status in
                                signatures.set(status, keys: keys,
                                               note: status == .safe ? "allowed in Protection" : "blocked in Protection")
                            }, go: { tab.open($0) })
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .clearsAskBar()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                // The Overview's pools of colour, on the area pages built like it too.
                if scope == .patterns {
                    PageBackdrop(accent: AreaAccent.patterns)
                } else if [.protectionOverview, .launchKinds, .protectedFiles, .firewall, .protectionFound, .packages].contains(page), let protection {
                    ProtectionBackdrop(protection: protection, firewall: firewall,
                                       accent: page == .firewall ? AreaAccent.network : page == .protectedFiles ? AreaAccent.files
                                           : page == .launchKinds ? AreaAccent.launches
                                           : page == .protectionFound || page == .packages ? AreaAccent.found : nil)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewport.height = $0 - 32 }   // less the page's padding
            .environment(\.viewportHeight, max(0, viewport.height - askBarRoom))
        }
    }

    private var footer: String {
        if !baseline.message.isEmpty { return baseline.message }
        if !classifier.lastMessage.isEmpty { return classifier.lastMessage }
        if !book.message.isEmpty { return book.message }
        return "Your own decisions always win over any rule or AI."
    }

    // MARK: Needs You

    @ViewBuilder private var needsYou: some View {
        let count = review.reduce(0) { $0 + $1.keys.count }
        GlassSection(symbol: "tray.full.fill", tint: .orange, title: "Needs You",
                     subtitle: review.isEmpty ? "New patterns, by app" : "\(review.count) app\(review.count == 1 ? "" : "s") · \(count) pattern\(count == 1 ? "" : "s")") {
            HStack(alignment: .top, spacing: 12) {
                Text("New patterns, by app. Trust an app you know (a rule is added for it), accept the AI's "
                     + "suggestion, or Dismiss to hide it here (its patterns stay New). Interpreters and shells "
                     + "like python or bash aren't listed: they run any script, so they can't be trusted.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if classifier.running {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { classifier.cancel() }.buttonStyle(.glass)
                } else {
                    Button { classifier.classifyNow() } label: { Label("Ask AI for Suggestions", systemImage: "sparkles") }
                        .buttonStyle(.glass)
                        .disabled(review.isEmpty)
                        .help("AI suggests a status for up to \(classifier.batchSize) New patterns (\(classifier.engine.title)). "
                              + "Nothing changes until you accept.")
                }
            }
            .controlSize(.small)
            if book.running {
                RuleProgressCard(book: book)
            } else if let result = book.lastResult {
                InsetPanel(padding: EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)) {
                    HStack(spacing: 8) {
                        Image(systemName: book.proposals.isEmpty ? "info.circle" : "checkmark.circle.fill")
                            .foregroundStyle(book.proposals.isEmpty ? Color.secondary : Color.green)
                        Text("Suggest Rules: " + result).font(.callout).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button { book.lastResult = nil } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).foregroundStyle(.secondary).help("Close")
                    }
                }
            }
            if review.isEmpty && book.proposals.isEmpty && !book.running {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle").font(.system(size: 34)).foregroundStyle(.green)
                    Text("Nothing needs you").font(.headline)
                    Text("\(signatures.allEntries.count - signatures.count(.unclassified)) patterns are decided. "
                         + "New ones appear here.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else if !review.isEmpty {
                InsetPanel {
                    // Lazy, and each row redraws only when its own group changes: the store publishes every few
                    // seconds while events arrive, and redrawing every row then made scrolling stutter.
                    LazyVStack(spacing: 0) {
                        ForEach(Array(review.enumerated()), id: \.element.id) { i, g in
                            if i > 0 { Divider() }
                            ReviewRow(group: g, baseline: baseline, signatures: signatures, showKeys: showKeys).equatable()
                        }
                    }
                }
            }
        }
        if !book.proposals.isEmpty {
            GlassSection(symbol: "sparkles", tint: .claude, title: "Rule proposals", subtitle: "from Claude, checked by Hostwatch") {
                ForEach(book.proposals) { ProposalCard(proposal: $0, book: book) }
            }
        }
    }

    // MARK: Rules

    private var baselineSection: some View {
        GlassSection(symbol: "checkmark.shield.fill", tint: .green, title: "Baseline rules",
                     subtitle: "from code signatures, on this Mac, no AI") {
            HStack(spacing: 10) {
                Image(systemName: baseline.phase == .done ? "checkmark.shield" : "hourglass")
                    .foregroundStyle(baseline.phase == .done ? .green : .secondary)
                Text(baseline.statusText).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button { Task { await baseline.buildNow() } } label: {
                    Label(baseline.running ? "Updating…" : "Update Baseline", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.glass)
                .disabled(baseline.running)
                .help("Sort New patterns again by code signature and add rules for trusted apps. Local, no AI.")
                Menu {
                    Button("Remove All Baseline Rules", role: .destructive) { baseline.undo() }
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.button).buttonStyle(.glass).fixedSize()
                    .disabled(baseline.rules.isEmpty)
                    .help("Remove every baseline rule. What they trusted goes back to New")
            }
            .controlSize(.small)
            Text("One rule per app (its developer's signature must match), plus one for macOS itself. A rule trusts "
                 + "the kinds of normal-risk behaviour the app showed in its first week. Something new for it comes to "
                 + "Needs You. Never high-risk, unsigned or downloaded code, interpreters or shells.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let notice = signatures.upgradeNotice {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.merge").foregroundStyle(.secondary)
                    Text(notice.sentence).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    Spacer()
                    Button("Show") { showKeys("After the update", notice.keys) }
                        .buttonStyle(.glass).controlSize(.small).disabled(notice.keys.isEmpty)
                    Button("OK") { signatures.dismissUpgradeNotice() }
                        .buttonStyle(.glass).controlSize(.small)
                }
                .accessibilityElement(children: .combine)
            }
            let recent = recentlyTrusted
            if !recent.isEmpty {
                let total = recent.reduce(0) { $0 + $1.keys.count }
                HStack(spacing: 8) {
                    Image(systemName: "clock.badge.checkmark").foregroundStyle(.green)
                    Text("Trusted automatically in the last 24 hours: \(total) new pattern\(total == 1 ? "" : "s") ("
                         + recent.prefix(4).map { "\($0.name) \($0.keys.count)" }.joined(separator: ", ") + (recent.count > 4 ? "…" : "") + ")")
                        .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    Spacer()
                    Button("Show") { showKeys("Trusted automatically, last 24 hours", recent.flatMap(\.keys)) }
                        .buttonStyle(.glass).controlSize(.small)
                }
            }
            if !baseline.rules.isEmpty {
                InsetPanel {
                    // Lazy, and a row redraws only when its rule or its patterns change (as in Needs You).
                    LazyVStack(spacing: 0) {
                        ForEach(Array(baseline.rules.enumerated()), id: \.element.id) { i, rule in
                            if i > 0 { Divider() }
                            BaselineRuleRow(rule: rule, keys: baseline.keys(rule), baseline: baseline, signatures: signatures,
                                            showKeys: showKeys).equatable()
                        }
                    }
                }
            }
        }
    }

    /// New patterns that baseline rules trusted in the last 24 hours, by rule (busiest first).
    private var recentlyTrusted: [(name: String, keys: [String])] {
        let since = Date().addingTimeInterval(-24 * 3600)
        return baseline.rules
            .map { rule in (name: rule.name, keys: signatures.decided(noted: rule.note)
                .filter { $0.source == "baseline" && $0.firstSeen >= since }.map(\.id)) }
            .filter { !$0.keys.isEmpty }
            .sorted { $0.keys.count > $1.keys.count }
    }

    private var learnedSection: some View {
        GlassSection(symbol: "checklist", tint: .teal, title: "Learned rules",
                     subtitle: "\(book.activeCount) active · from your decisions") {
            HStack(alignment: .top, spacing: 12) {
                Text("Claude turns patterns you marked yourself into rules. Hostwatch checks each one (never a "
                     + "blanket trust of python, bash or node). You approve it in Needs You.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if book.running {
                    ProgressView().controlSize(.small)
                    Text("Claude is working… proposals appear in Needs You").font(.callout).foregroundStyle(.secondary)
                    Button("Cancel") { book.cancel() }.buttonStyle(.glass)
                } else {
                    Button { book.suggest(); tab.open(.needsYou) } label: { Label("Suggest Rules…", systemImage: "sparkles") }
                        .buttonStyle(.glass)
                        .disabled(classifier.engine == .onDevice || signatures.yourDecisionCount < 2)
                        .help(classifier.engine == .onDevice
                              ? "Needs Claude: rule learning is beyond the on-device model (Settings ▸ Models)."
                              : "Sends your decisions (patterns you marked, secrets masked) to Claude for rule proposals.")
                }
            }
            .controlSize(.small)
            if book.rules.isEmpty {
                let mine = signatures.yourDecisionCount
                Text(mine >= 2
                     ? "No learned rules yet. You've decided \(mine) patterns yourself: Suggest Rules… can turn them into a few "
                       + "rules that also cover new ones."
                     : "No learned rules yet. Mark at least two patterns Safe or Suspicious yourself, then ask for suggestions.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if classifier.engine == .onDevice {
                    Text("Suggest Rules needs the cloud model: choose an engine with it in Settings ▸ Models.")
                        .font(.callout).foregroundStyle(.orange)
                }
            } else {
                InsetPanel {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(book.rules.enumerated()), id: \.element.id) { i, rule in
                            if i > 0 { Divider() }
                            RuleRow(rule: rule, book: book, signatures: signatures, keys: matchingKeys(rule), showKeys: showKeys)
                                .equatable()
                        }
                    }
                }
            }
        }
    }

    private func matchingKeys(_ rule: LearnedRule) -> [String] {
        signatures.decided(noted: rule.name).filter { $0.source == "rule" && rule.matches($0) }.map(\.id)
    }
}

/// A rule in plain words: who, does what, then what. The glob form is behind "Details".
struct RuleSentenceView: View {
    let sentence: RuleText.Sentence
    let matcher: String
    @StateObject private var details = ExpandState()

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: sentence.symbol).foregroundStyle(.secondary).frame(width: 14)
                Text("\(Text(sentence.who).fontWeight(.semibold)) \(sentence.does) \(Text("→").foregroundStyle(.secondary)) \(Text(sentence.then).fontWeight(.semibold))")
                    .fixedSize(horizontal: false, vertical: true)
                Button(details.open ? "Hide details" : "Details") { withAnimation(.snappy(duration: 0.2)) { details.open.toggle() } }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
                    .help("The exact match: kind · program → pattern (globs: * is anything)")
            }
            .font(.system(size: 12))
            if details.open {
                Text(matcher).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                    .textSelection(.enabled).padding(.leading, 20)
            }
        }
    }
}

private struct ActionPill: View {
    let status: SignatureStatus
    var body: some View { StatusPill(status: status) }
}

private struct ProposalCard: View {
    let proposal: RuleProposal
    let book: RuleBook

    var body: some View {
        let r = proposal.rule, e = proposal.evaluation
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ActionPill(status: r.action)
                Text(r.name).font(.system(size: 13, weight: .semibold))
                Spacer()
            }
            RuleSentenceView(sentence: RuleText.sentence(r), matcher: r.matcherText)
            if !r.rationale.isEmpty { Text(r.rationale).font(.system(size: 12)).foregroundStyle(.secondary) }
            VStack(alignment: .leading, spacing: 3) {
                Text("If you approve").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                ForEach(RuleText.effects(proposal), id: \.self) { line in
                    Label(line, systemImage: "arrow.turn.down.right").font(.system(size: 11))
                }
                if e.newHighRisk > 0 {
                    Label("\(e.newHighRisk) of them \(e.newHighRisk == 1 ? "is" : "are") high-risk", systemImage: "flame")
                        .foregroundStyle(.orange).font(.system(size: 11))
                }
            }
            ForEach(e.warnings, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                .font(.system(size: 11))
            ForEach(e.problems, id: \.self) { Label($0, systemImage: "xmark.octagon").foregroundStyle(.red) }
                .font(.system(size: 11))
            HStack {
                Button("Approve") { book.approve(proposal) }
                    .buttonStyle(.glassProminent)
                    .disabled(!e.approvable)
                    .help(e.approvable ? "Apply this rule from now on" : "Fix the problems above first; it can't be approved")
                Button("Reject") { book.reject(proposal) }.buttonStyle(.glass)
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.045)))
    }
}

private struct RuleRow: View, Equatable {
    let rule: LearnedRule
    let book: RuleBook
    let signatures: SignatureStore
    let keys: [String]
    let showKeys: (String, [String]) -> Void
    @StateObject private var expand = ExpandState()

    nonisolated static func == (a: RuleRow, b: RuleRow) -> Bool { a.rule == b.rule && a.keys == b.keys }
    private var matches: Int { keys.count }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ActionPill(status: rule.action)
            VStack(alignment: .leading, spacing: 3) {
                Text(rule.name).fontWeight(.semibold)
                RuleSentenceView(sentence: RuleText.sentence(rule), matcher: rule.matcherText)
                if let why = rule.pausedReason {
                    Label("Paused: \(why)", systemImage: "pause.circle").foregroundStyle(.orange).font(.system(size: 11))
                } else {
                    HStack(spacing: 6) {
                        Label("Check passes", systemImage: "checkmark.seal").foregroundStyle(.green)
                        Text("·").foregroundStyle(.tertiary)
                        Text("decided").foregroundStyle(.secondary)
                        PatternsToggle(count: matches, expand: expand)
                    }
                    .font(.system(size: 11))
                }
                if expand.open {
                    InlinePatterns(keys: keys, signatures: signatures) { showKeys(rule.name, keys) }
                }
            }
            Spacer()
            Button(rule.isActive ? "Pause" : "Resume") { book.pause(rule, rule.isActive) }.buttonStyle(.glass)
            Button(role: .destructive) { book.delete(rule) } label: { Image(systemName: "trash") }.buttonStyle(.glass)
        }
        .controlSize(.small)
        .font(.system(size: 12))
        .padding(.vertical, 8)
    }
}

private struct BaselineRuleRow: View, Equatable {
    let rule: BaselineRule
    let keys: [String]
    let baseline: BaselineLearner
    let signatures: SignatureStore
    let showKeys: (String, [String]) -> Void
    @StateObject private var expand = ExpandState()

    nonisolated static func == (a: BaselineRuleRow, b: BaselineRuleRow) -> Bool { a.rule == b.rule && a.keys == b.keys }

    var body: some View {
        let count = keys.count
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: rule.id == "system" ? "apple.logo" : "app.badge.checkmark")
                .frame(width: 18)
                .padding(.top, 1)
                .foregroundStyle(rule.paused ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.green))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(rule.name).fontWeight(.semibold)
                    if rule.automatic && !rule.approvedByYou {
                        Text("Automatic")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .foregroundStyle(.secondary)
                            .background(Capsule().fill(Color.secondary.opacity(0.14)))
                            .help("Made by itself: \(rule.id == "system" ? "macOS's own tools" : "a new app from a developer you trust")")
                    }
                    if rule.approvedByYou {
                        Text("Trusted by you")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .foregroundStyle(.blue)
                            .background(Capsule().fill(Color.blue.opacity(0.14)))
                    }
                }
                if rule.paused {
                    Text("\(rule.signer) · paused, its patterns are New again")
                        .font(.system(size: 11)).foregroundStyle(.orange)
                } else {
                    Text(RuleText.baseline(rule)).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Text("Trusted so far").foregroundStyle(.secondary)
                        PatternsToggle(count: count, expand: expand)
                    }
                    .font(.system(size: 11))
                }
                if expand.open {
                    InlinePatterns(keys: keys, signatures: signatures) { showKeys(rule.name, keys) }
                }
            }
            Spacer()
            Button(rule.paused ? "Resume" : "Pause") { baseline.setPaused(rule, !rule.paused) }.buttonStyle(.glass)
            Button(role: .destructive) { baseline.delete(rule) } label: { Image(systemName: "trash") }.buttonStyle(.glass)
                .help("Delete this rule. Its patterns become New. Update Baseline may create it again: pause it to keep it off.")
        }
        .controlSize(.small)
        .font(.system(size: 12))
        .padding(.vertical, 8)
        .opacity(rule.paused ? 0.7 : 1)
    }
}

final class ExpandState: ObservableObject { @Published var open = false }

/// "12 patterns ›": shows or hides the row's patterns in place.
private struct PatternsToggle: View {
    let count: Int
    @ObservedObject var expand: ExpandState

    var body: some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { expand.open.toggle() }
        } label: {
            HStack(spacing: 3) {
                Text("\(count) pattern\(count == 1 ? "" : "s")").monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .rotationEffect(.degrees(expand.open ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .font(.system(size: 11)).foregroundStyle(.secondary)
        .disabled(count == 0)
        .help(expand.open ? "Hide the patterns" : "Show the patterns here")
    }
}

/// A row's patterns, listed in place (high risk first, then most recent).
private struct InlinePatterns: View {
    let entries: [SignatureEntry]
    let openAll: () -> Void
    static let limit = 40

    init(keys: [String], signatures: SignatureStore, openAll: @escaping () -> Void) {
        entries = keys.compactMap { signatures.entry($0) }
            .sorted { $0.risk != $1.risk ? $0.risk > $1.risk : $0.lastSeen > $1.lastSeen }
        self.openAll = openAll
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(entries.prefix(Self.limit)) { ReviewPatternLine(entry: $0) }
            HStack(spacing: 6) {
                if entries.count > Self.limit {
                    Text("and \(entries.count - Self.limit) more").foregroundStyle(.tertiary)
                }
                Button("Open in Patterns", action: openAll)
                    .buttonStyle(.glass).controlSize(.small)
            }
            .font(.system(size: 11))
            .padding(.top, 2)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.secondary.opacity(0.07)))
        .padding(.vertical, 3)
    }
}

private struct ReviewRow: View, Equatable {
    let group: BaselineReport.Group
    let baseline: BaselineLearner
    let signatures: SignatureStore
    let showKeys: (String, [String]) -> Void
    @StateObject private var expand = ExpandState()

    /// What the row shows is all in its group (worked out once per refresh): nothing else redraws it.
    nonisolated static func == (a: ReviewRow, b: ReviewRow) -> Bool { a.group == b.group }

    private var suggestionText: String? { group.suggestion }
    private var anyCode: Bool { group.anyCode ?? baseline.runsAnyCode(group) }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "questionmark.app")
                .frame(width: 18)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(group.app).fontWeight(.semibold)
                    PatternsToggle(count: group.keys.count, expand: expand)
                }
                ForEach(group.reasons.prefix(4), id: \.self) { reason in
                    Text("· " + reason).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                if group.reasons.count > 4 {
                    Text("· and \(group.reasons.count - 4) more").font(.system(size: 11)).foregroundStyle(.tertiary)
                }
                if let text = suggestionText {
                    HStack(spacing: 4) {
                        Image(systemName: text.contains("Claude") ? "asterisk" : "apple.intelligence")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(text.contains("Claude") ? Color.claude : Color.secondary)
                        Text("AI suggests: " + text).foregroundStyle(.secondary)
                    }
                    .font(.system(size: 11)).lineLimit(1)
                }
                if expand.open {
                    InlinePatterns(keys: group.keys, signatures: signatures) { showKeys(group.app, group.keys) }
                }
            }
            Spacer()
            if suggestionText != nil {
                Button("Accept") { Task { await baseline.acceptSuggestions(group) } }.buttonStyle(.glass)
                    .help("Your decision: apply the AI's suggestions to these patterns")
            }
            if !anyCode {
                Button("Trust") { Task { await baseline.trustApp(group) } }.buttonStyle(.glass)
                    .help("Your decision: mark these Safe. A signed app also gets a baseline rule (Trusted by you)")
            }
            Button("Dismiss") { baseline.dismiss(group) }.buttonStyle(.glass)
                .help("Hide it here. Its patterns stay New")
            Menu {
                Button("Show in Patterns") { showKeys(group.app, group.keys) }
                Button("Mark Suspicious") { baseline.markSuspicious(group) }
            } label: { Image(systemName: "ellipsis") }
                .menuStyle(.button).buttonStyle(.glass).fixedSize()
                .help("Show in Patterns, or Mark Suspicious")
        }
        .controlSize(.small)
        .font(.system(size: 12))
        .padding(.vertical, 8)
    }
}

/// One pattern in an expanded review row: what kind, who, what, and how risky.
private struct ReviewPatternLine: View {
    let entry: SignatureEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: entry.kind == .exec ? "terminal" : entry.kind == .net ? "network" : "doc")
                .font(.system(size: 10)).foregroundStyle(.secondary).frame(width: 14)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.pattern).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).lineLimit(2)
                Text("\((entry.process as NSString).lastPathComponent) · seen \(entry.count)× · last \(entry.lastSeen.formatted(.relative(presentation: .named)))"
                     + (entry.note.map { " · \($0)" } ?? ""))
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let sug = entry.suggestion {
                HStack(spacing: 3) {
                    Image(systemName: sug.source == "claude" ? "asterisk" : "apple.intelligence")
                        .foregroundStyle(sug.source == "claude" ? Color.claude : Color.secondary)
                    Text(sug.status.title)
                }
                .font(.system(size: 10, weight: .semibold))
                .help("Suggested by \(sug.engineName)" + (sug.note.map { ": \($0)" } ?? ""))
            }
            if entry.risk == .high {
                Text("High risk").font(.system(size: 10, weight: .semibold)).foregroundStyle(.orange)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(Color.orange.opacity(0.14)))
            }
        }
        .help(entry.process)
    }
}

/// Who decided what: you, AI, your rules, the baseline. Grouped by app; AI and your decisions can be undone.
private struct DecidedView: View {
    let signatures: SignatureStore          // not observed: followed only on screen (`followsWhileShown`)
    let showKeys: (String, [String]) -> Void
    /// Protection ▸ Decision Log: the same decisions of yours over time, with answers, rules and modes.
    var openLog: (() -> Void)? = nil

    struct Group: Identifiable {
        let app: String
        var keys: [String]
        var statuses: [SignatureStatus: Int]
        var id: String { app }
    }

    enum Who: String, CaseIterable {
        case ai = "Patterns AI decided", you = "Patterns you decided", rules = "Patterns decided by learned rules",
             baseline = "Patterns decided by baseline rules"

        var detail: String {
            switch self {
            case .ai: return "one by one: on-device AI or Claude, accepted by you or automatically"
            case .you: return "one by one, each covers only itself (and apps you trusted)"
            case .rules: return "rules learned from your decisions"
            case .baseline: return "code signatures, no AI"
            }
        }
        var symbol: String {
            switch self { case .ai: return "asterisk"; case .you: return "person.fill"; case .rules: return "checklist"; case .baseline: return "checkmark.shield" }
        }
        var tint: Color {
            switch self { case .ai: return .claude; case .you: return .blue; case .rules: return .teal; case .baseline: return .green }
        }

        static func of(_ e: SignatureEntry) -> Who? {
            guard e.status != .unclassified else { return nil }
            switch e.source {
            case "claude", "on-device": return .ai
            case "you": return .you
            case "rule": return .rules
            case "baseline": return .baseline
            default: return nil   // "auto": routine activity, decided locally
            }
        }
    }

    @StateObject private var grouping = ViewMemo<[Who: [Group]]>()
    @Environment(\.tabOnScreen) private var onScreen
    @StateObject private var pulse = Pulse()

    var body: some View {
        let _ = pulse.beat
        return shownBody.followsWhileShown(pulse, [signatures.objectWillChange])
    }

    @ViewBuilder private var shownBody: some View {
        let groups = grouping.value(signatures.revision, live: onScreen) { grouped() }
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
                Text("Where every pattern stands now, and who decided it. What you did and when is in the Decision Log.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let openLog {
                    Button { openLog() } label: { Label("Decision Log", systemImage: "clock.arrow.circlepath") }
                        .buttonStyle(.glass).controlSize(.small)
                        .help("Open Protection ▸ Decision Log: your decisions over time")
                }
            }
            ForEach(Who.allCases, id: \.self) { who in
                let list = groups[who] ?? []
                let total = list.reduce(0) { $0 + $1.keys.count }
                GlassSection(symbol: who.symbol, tint: who.tint, title: who.rawValue,
                             subtitle: "\(total) pattern\(total == 1 ? "" : "s") · \(who.detail)") {
                    if list.isEmpty {
                        Text("None.").font(.callout).foregroundStyle(.tertiary)
                    } else {
                        InsetPanel {
                            VStack(spacing: 0) {
                                ForEach(Array(list.prefix(who == .baseline ? 12 : 50).enumerated()), id: \.element.id) { i, g in
                                    if i > 0 { Divider() }
                                    DecidedRow(group: g, who: who, signatures: signatures, showKeys: showKeys)
                                }
                                if list.count > (who == .baseline ? 12 : 50) {
                                    Text("and \(list.count - (who == .baseline ? 12 : 50)) more apps: see Patterns, Decided By column")
                                        .font(.system(size: 11)).foregroundStyle(.tertiary).padding(.vertical, 6)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func grouped() -> [Who: [Group]] {
        var out: [Who: [String: Group]] = [:]
        for e in signatures.allEntries {
            guard let who = Who.of(e) else { continue }
            let path = SignatureStore.subjectPath(e)
            let app = BaselinePolicy.appName(path.isEmpty ? SignatureBuilder.programPath(e.process) : path)
            var g = out[who]?[app] ?? Group(app: app, keys: [], statuses: [:])
            g.keys.append(e.id)
            g.statuses[e.status, default: 0] += 1
            out[who, default: [:]][app] = g
        }
        return out.mapValues { $0.values.sorted { $0.keys.count != $1.keys.count ? $0.keys.count > $1.keys.count : $0.app < $1.app } }
    }
}

private struct DecidedRow: View {
    let group: DecidedView.Group
    let who: DecidedView.Who
    let signatures: SignatureStore
    let showKeys: (String, [String]) -> Void
    @StateObject private var expand = ExpandState()

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(group.app).fontWeight(.semibold)
                    Text([SignatureStatus.dangerous, .suspicious, .safe].compactMap { s in
                        group.statuses[s].map { "\($0) \(s.title.lowercased())" } }.joined(separator: " · "))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    PatternsToggle(count: group.keys.count, expand: expand)
                }
                if expand.open {
                    InlinePatterns(keys: group.keys, signatures: signatures) {
                        showKeys("\(group.app) · \(who.rawValue.lowercased())", group.keys)
                    }
                }
            }
            Spacer()
            if who == .ai || who == .you {
                Button("Undo") { signatures.set(.unclassified, keys: group.keys) }.buttonStyle(.glass)
                    .help("Put these \(group.keys.count) patterns back to New (they appear in Needs You)")
            }
        }
        .controlSize(.small)
        .font(.system(size: 12))
        .padding(.vertical, 6)
    }
}

/// "Claude is suggesting rules from your 214 decisions… 0:12" with Cancel, while Suggest Rules runs.
private struct RuleProgressCard: View {
    @ObservedObject var book: RuleBook

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ProgressView().controlSize(.regular)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Claude is suggesting rules from your \(book.sentDecisions) decisions…")
                        .font(.system(size: 13, weight: .semibold))
                    if let start = book.startedAt {
                        TimelineView(.periodic(from: start, by: 1)) { context in
                            let s = max(0, Int(context.date.timeIntervalSince(start)))
                            Text(String(format: "%d:%02d", s / 60, s % 60))
                                .font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }
                Text("Proposals appear here when it's done, usually in 10–30 seconds. Only patterns you decided "
                     + "are sent, with secrets masked.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Cancel") { book.cancel() }.buttonStyle(.glass).controlSize(.small)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.045)))
    }
}

/// The Rules detail's visible height (no @State macro with the command line tools).
final class ViewportState: ObservableObject {
    @Published var height: CGFloat = 0
}
