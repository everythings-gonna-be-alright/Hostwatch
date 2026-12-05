import AppKit
import SwiftUI

/// A connection held in Ask mode, also answerable in the Network tab (its question window closes too).
struct FirewallWaitingRow: View {
    let prompt: FirewallPrompt
    @ObservedObject var firewall: FirewallMonitor

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: prompt.event.proc))
                .resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(prompt.who).font(.callout.weight(.semibold)).help(prompt.event.proc)
                    Text(prompt.event.extra).font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(Capsule().fill(Color.secondary.opacity(0.18)))
                    Text("\(prompt.destination):\(prompt.event.remotePort)").font(.system(size: 12, design: .monospaced))
                        .lineLimit(1).truncationMode(.middle)
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text("Waiting \(FirewallPromptView.waited(context.date.timeIntervalSince(prompt.since))) · \(prompt.reason)")
                        .font(.caption.monospacedDigit()).foregroundStyle(.orange).lineLimit(1)
                }
            }
            Spacer()
            Button("Block") { firewall.resolve(prompt.id, allow: false) }.buttonStyle(.glass)
            Button("Allow") { firewall.resolve(prompt.id, allow: true) }.buttonStyle(.glassProminent)
        }
        .controlSize(.small)
        .padding(.vertical, 3)
    }
}

/// A question window in the style of macOS's own permission alerts: centered, no title bar, the program's icon,
/// a bold question, two equal buttons (Allow is the default, Escape blocks). Non-activating: answering doesn't
/// bring Hostwatch's other windows forward.
/// A borderless panel that can still take Return and Escape (borderless windows refuse key status by default).
final class GlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor enum QuestionPanel {
    static let corner = DS.Radius.notice

    static func make<V: View>(_ view: V) -> NSPanel {
        // Liquid Glass, as macOS 26's own alerts: no window chrome, the content is a glass card the desktop shows
        // through, with clear room around it for the glass's edge (DS.floatingRoom).
        let glass = view
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))      // the banner's wash follows the corners
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
            .padding(DS.floatingRoom)
            .ignoresSafeArea()
        let host = NSHostingController(rootView: glass.hostwatchStyle())
        host.sizingOptions = [.preferredContentSize]
        let panel = window(host)
        // Sized before placing, so it's really centered. The content fills the whole frame (it draws under the
        // hidden title bar), so the frame is the content's size; setContentSize would add a title bar's height.
        panel.setFrame(NSRect(origin: .zero, size: host.view.fittingSize), display: false)
        // Growing (Claude's advice coming in) keeps the window where it was centred.
        NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak panel] _ in
            MainActor.assumeIsolated {
                guard let panel, let centre = centres[ObjectIdentifier(panel)] else { return }
                let f = panel.frame
                let origin = frame(f.size, centre: centre, in: screen()).origin
                if origin != f.origin { panel.setFrameOrigin(origin) }
            }
        }
        return panel
    }

    /// The clear, borderless, floating window a question's glass card is drawn in.
    static func window(_ host: NSViewController) -> NSPanel {
        let panel = GlassPanel(contentRect: NSRect(origin: .zero, size: host.view.fittingSize),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false                         // the glass draws its own: macOS's traced the window's rectangle
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentViewController = host
        return panel
    }

    /// In the middle of the screen you're working on; more questions step down and right from there.
    static func show(_ panel: NSPanel, slot: Int) {
        place(panel, slot: slot)
        // On top, never key: you may be typing elsewhere, and Return would answer the card's default button.
        // A click on the card makes it key (the panel doesn't activate Hostwatch either way).
        panel.orderFrontRegardless()
        // Text can settle to its final height a moment later: centre again once if it did.
        let shown = panel.frame.size
        DispatchQueue.main.async {
            if fitting(panel) != shown { place(panel, slot: slot) }
        }
    }

    private static func fitting(_ panel: NSPanel) -> NSSize {
        guard let view = panel.contentViewController?.view else { return panel.frame.size }
        view.layoutSubtreeIfNeeded()
        return view.fittingSize
    }

    /// Where each question window is centred (kept when it grows).
    private static var centres: [ObjectIdentifier: NSPoint] = [:]

    /// The visible part of the screen you're working on (under the pointer): where questions open.
    static func screen() -> NSRect {
        let mouse = NSEvent.mouseLocation
        return (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .zero
    }

    /// A window of this size centred on `centre`, moved as little as needed to stay whole on the screen: centred, a
    /// grown card went past the top and bottom, its answers out of reach.
    nonisolated static func frame(_ size: NSSize, centre: NSPoint, in screen: NSRect) -> NSRect {
        var x = (centre.x - size.width / 2).rounded(), y = (centre.y - size.height / 2).rounded()
        if screen.width > 0 {
            x = min(max(x, screen.minX), max(screen.minX, screen.maxX - size.width))
            y = min(max(y, screen.minY), max(screen.minY, screen.maxY - size.height))
            if size.height > screen.height { y = screen.maxY - size.height }    // the top (the question) stays in view
        }
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    private static func place(_ panel: NSPanel, slot: Int) {
        let size = fitting(panel)
        let screen = screen()
        let step = CGFloat(slot % 6)
        let centre = NSPoint(x: screen.midX + step * 22, y: screen.midY - step * 22)
        centres[ObjectIdentifier(panel)] = centre
        panel.setFrame(frame(size, centre: centre, in: screen), display: true)
    }
}

/// "curl wants to connect to example.com": the connection waits until you answer; Allow or Block decides the pattern.
struct FirewallPromptView: View {
    @ObservedObject var firewall: FirewallMonitor
    let id: UUID
    /// Who started the program ("python3.12, started by Claude Code"): the launch chain, rebuilt when the question came.
    var chain: LaunchChainReport? = nil

    var body: some View {
        if let prompt = firewall.prompts.first(where: { $0.id == id }) {
            let pattern = prompt.patternKey.split(separator: "|").last.map(String.init) ?? ""
            let gateway = SignatureBuilder.vmGateway(prompt.event.proc)
            // Always Block blocks only this destination (its domain, else its address), Always Allow the pattern.
            let blocks = FirewallMonitor.facts(prompt.event).flatMap { FirewallMonitor.destination(of: $0) } ?? pattern
            // The question card: the kind's band with the wait, the program and where it goes, what the answer
            // decides, who started it, and the answers as two pairs.
            VStack(alignment: .leading, spacing: 0) {
                QuestionBanner(kind: .net, title: "Network connection") {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Label("Waiting \(Self.waited(context.date.timeIntervalSince(prompt.since)))", systemImage: "timer")
                            .font(.callout.monospacedDigit()).foregroundStyle(.orange)
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    QuestionSubject(icon: ProcessIcons.icon(prompt.event.proc),
                                    title: gateway.map { "A \($0) wants to connect to \(prompt.destination)" }
                                        ?? (prompt.who == "Unknown program" ? "An unknown program wants to connect to \(prompt.destination)"
                                            : "\(prompt.event.name) wants to connect to \(prompt.destination)")) {
                        Text([prompt.event.extra, "port \(prompt.event.remotePort)",
                              prompt.destination == prompt.event.remoteHost ? nil : prompt.event.remoteHost,
                              prompt.event.hostSource == "ptr" && !prompt.event.host.isEmpty ? "server \(prompt.event.host)" : nil]
                                .compactMap { $0 }.joined(separator: " · "))
                            .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    QuestionMiddle {
                        if let context = prompt.context {
                            Label(context, systemImage: "checkmark.circle.fill")
                                .font(.callout.weight(.medium)).foregroundStyle(.green)
                        }
                        if let verdict = prompt.aiVerdict {
                            AIConclusion(verdict: verdict, limit: prompt.aiLimit, why: prompt.aiWhy)
                        } else if let note = prompt.aiNote {
                            Label(note, systemImage: "sparkles")                 // no answer, or no model: one quiet line
                                .font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let analysis = firewall.advice[prompt.id] {
                            FirewallAdviceView(analysis: analysis)
                        } else {
                            Button { firewall.askClaude(prompt.id) } label: { Label("Ask Claude", systemImage: "sparkles") }
                                .buttonStyle(.glass)
                                .keyboardShortcut("k", modifiers: .command)
                                .help("Claude explains the program, the destination and the risks, and suggests Allow or Block (⌘K)")
                        }
                        if let chain, gateway == nil {
                            LaunchChainStrip(report: chain)
                        } else {
                            Text(prompt.event.proc)
                                .font(.caption).foregroundStyle(.tertiary)
                                .lineLimit(1).truncationMode(.middle)
                                .help(prompt.event.proc)
                        }
                        if gateway != nil {
                            Text("It comes through \(prompt.event.name) from inside its virtual machine, so the program behind it can't be seen.")
                                .font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    QuestionAnswers(alwaysBlock: { firewall.resolve(prompt.id, allow: false) },
                                    blockOnce: { firewall.resolve(prompt.id, allow: false, once: true) },
                                    allowOnce: { firewall.resolve(prompt.id, allow: true, once: true) },
                                    alwaysAllow: { firewall.resolve(prompt.id, allow: true) },
                                    blockOnceIsCancel: true,
                                    help: ("Block \(blocks) for \(prompt.event.name) from now on. Its other destinations are asked about as usual",
                                           "Block this connection. Next time you're asked again",
                                           "Let this connection through. Next time you're asked again",
                                           "Allow it, and every connection of this pattern from now on"),
                                    scope: AnswerScope.lines(program: prompt.who, unknown: prompt.isUnknownProgram, pattern: pattern))
                        .padding(.top, 4)
                }
                .padding(.horizontal, 22)
                .padding(.top, 4)
                .padding(.bottom, 22)
            }
            .frame(width: QuestionCard.width)
            .frame(maxHeight: QuestionCard.maxHeight)
        }
    }

    static func waited(_ s: TimeInterval) -> String {
        let n = Int(s)
        return n < 60 ? "\(n) s" : "\(n / 60) min \(n % 60) s"
    }
}

/// Claude's advice inside a firewall question: verdict and risk, then the answer as it streams in.
struct FirewallAdviceView: View {
    @ObservedObject var analysis: AIAnalysis

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text("✱").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.claude)
                Text("Claude").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if let verdict = analysis.verdict {
                    // The status labels' style, not white on a bright fill: coloured words and icon on a light tint.
                    Label(verdict.rawValue.capitalized + (analysis.aiRisk.map { " · risk \($0)" } ?? ""),
                          systemImage: Self.symbol(verdict))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Self.color(verdict))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Self.color(verdict).opacity(0.18)))
                }
            }
            switch analysis.state {
            case .gathering, .ready:
                ProgressView("Collecting evidence…").controlSize(.small).frame(maxWidth: .infinity, alignment: .leading)
            case .failed(let why):
                Text(why).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            case .asking, .done:
                if body(of: analysis.answer).isEmpty {
                    ProgressView("Asking Claude…").controlSize(.small).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    // No scroll of its own: the question's middle scrolls (QuestionMiddle). A capped box here was
                    // undone by its fixed size and grew the card past the screen.
                    Text(rendered(body(of: analysis.answer)))
                        .font(.callout)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
    }

    /// The answer without its VERDICT / RISK lines (shown as the badge).
    private func body(of answer: String) -> String {
        answer.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { let u = $0.uppercased().replacingOccurrences(of: "*", with: ""); return !u.hasPrefix("VERDICT:") && !u.hasPrefix("RISK:") && !u.hasPrefix("CONFIDENCE:") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func rendered(_ markdown: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown)
    }

    static func symbol(_ v: Verdict) -> String {
        switch v {
        case .safe: "checkmark.shield"
        case .suspicious: "exclamationmark.triangle"
        case .dangerous: "xmark.octagon"
        case .unknown: "questionmark.circle"
        }
    }

    static func color(_ v: Verdict) -> Color {
        switch v {
        case .safe: .green
        case .suspicious: .orange
        case .dangerous: .red
        case .unknown: .gray
        }
    }
}

/// Above every tab of the window when the firewall turned itself to Watch: what happened, why, and the way back.
struct FirewallFallbackBanner: View {
    @ObservedObject var firewall: FirewallMonitor
    let openSettings: () -> Void

    var body: some View {
        if let f = firewall.fallback {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").font(.title3).foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text("The firewall turned itself to Watch").font(.callout.weight(.semibold))
                    Text(Self.reason(f) + " · \(f.at.formatted(date: .omitted, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                Button("Firewall Settings", action: openSettings).buttonStyle(.glass)
                Button("Turn \(f.from.short) Back On") { firewall.mode = f.from }.buttonStyle(.glassProminent)
                    .help("Try again: the relay restarts and runs its web check")
                Button { firewall.fallback = nil } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Hide (the firewall stays in Watch)")
            }
            .controlSize(.small)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Color.orange.opacity(0.10))
            .accessibilityElement(children: .contain)
        }
    }

    /// Why, in a sentence: the relay's own reason, or the usual one.
    static func reason(_ f: FirewallMonitor.Fallback) -> String {
        let why = f.why.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = "\(f.from.short) stopped blocking: "
        return base + (why.isEmpty ? "its web check through the relay failed twice, so nothing is blocked now." : why)
    }
}

/// "Allow anyway" for a destination on a threat list: always asked, with what the list says and why shared hosts
/// get listed. The answer is your exception for that program and destination (undo it in Network).
@MainActor enum ThreatException {
    static func confirm(_ e: FirewallEntry) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Let \(e.name) reach \(e.destination) anyway?"
        alert.informativeText = "\(e.destination) is on a threat list: \(e.facts.knownBad).\n\n"
            + "Shared hosts such as GitHub's raw files or cloud storage are often listed because of one bad file among "
            + "millions. Allow it only if you trust what \(e.name) fetches there. Other programs stay blocked, and you can "
            + "undo this in the Network tab."
        alert.addButton(withTitle: "Allow Anyway")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }
}
