import SwiftUI

/// Puts the assistant into the window: its question field floating over every page, and its panel at the trailing edge, beside
/// the page when both fit, over it in a smaller window. The page itself never gets smaller than the size every page
/// is made for. Turned off in Settings, nothing of it is here.
struct AssistantDock: ViewModifier {
    let assistant: Assistant
    @ObservedObject var panel: AssistantPanelState
    @ObservedObject var settings: AssistantSettings
    @ObservedObject var flight: AskBarFlight
    /// The page on screen, for what is worth asking there.
    let page: AssistantPlace
    @Environment(\.accessibilityReduceMotion) private var still
    @StateObject private var lifts = AskBarLifts()
    static let width: CGFloat = 400
    static let slide = 0.22

    func body(content: Content) -> some View {
        let beside = ActivityWindowView.minSize.width + Self.width
        let open = settings.enabled && panel.shown, full = open && panel.full, bar = settings.enabled && settings.bar && !panel.shown
        content
            // Still there under a chat that covers it, as hidden tabs are: coming back costs no new layout.
            .allowsHitTesting(!full).accessibilityHidden(full)
            .padding(.trailing, open && panel.settled && panel.beside ? Self.width : 0)
            // Steady while the chat opens and closes: a change reached every page, hidden tabs and sections too, and
            // each scroll view measured its whole content again (64 to 130 ms on every open and close).
            .environment(\.askBarRoom, settings.enabled && settings.bar ? AskBarSpace.room : 0)
            .environment(\.askBarLifts, lifts)
            .onAppear {
                lifts.changed = { [panel] lift in
                    if lift > panel.lift { panel.giveWay() }              // Time Travel's timeline came up: it would be under the chat
                    if panel.lift != lift { panel.lift = lift }
                }
                lifts.changed(lifts.total)                                // what reported before the dock was on screen
            }
            .overlay(alignment: .bottom) {
                if bar {
                    VStack(spacing: DS.Space.s) {
                        if panel.peek { AssistantPeek(assistant: assistant, panel: panel).transition(.opacity.combined(with: .move(edge: .bottom))) }
                        AssistantBar(assistant: assistant, panel: panel, settings: settings, flight: flight, page: page, voice: assistant.voice)
                    }
                    .animation(still ? nil : .snappy(duration: 0.22), value: panel.peek)
                        .padding(.bottom, AskBarSpace.gap + panel.lift)
                        .animation(still ? nil : .smooth(duration: 0.25), value: panel.lift)
                        .opacity(flight.flying ? 0 : 1)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .trailing) {
              ZStack(alignment: .trailing) {
                if open {
                    Group {
                        // Empty glass while it slides in: building the conversation in the slide's first frame stalled it.
                        if panel.settled { AssistantView(assistant: assistant, settings: settings, panel: panel, page: page) } else { Color.clear }
                    }
                        .frame(maxWidth: full ? .infinity : Self.width - DS.Space.m, maxHeight: .infinity)
                        // A page of its own: the window's ground, no glass over nothing.
                        .background {
                            if full { Color(nsColor: .windowBackgroundColor).overlay(PageBackdrop(accent: Color(nsColor: AIWorkingGlow.violet))) }
                        }
                        // One glass in both sizes, the page's ground covering it when full: switching the glass off and
                        // on made a new glass view each time (35 ms of the switch).
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: DS.Radius.section, style: .continuous))
                        .padding(.vertical, full ? 0 : DS.Space.m).padding(.trailing, full ? 0 : DS.Space.m)
                        // Side and whole window switch in one step: animating the width laid out the conversation
                        // again every frame (it stuttered), a settle-in scale crashed AppKit, and a keyframe fade left
                        // the side panel blank. Tests draw it after each switch.
                        .transition(still ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }
              }
              // Only the panel slides: on the whole content, the page's width animated with it, a layout per frame.
              .animation(.snappy(duration: Self.slide), value: open)
            }
            .onChange(of: open, initial: true) { _, on in
                guard panel.settled != on else { return }
                // A run-loop timer, not the main queue: it also fires while a test spins the run loop.
                let settle = Timer(timeInterval: still ? 0 : Self.slide + 0.02, repeats: false) { [panel, settings] _ in
                    MainActor.assumeIsolated {
                        let now = settings.enabled && panel.shown
                        if now == on, panel.settled != on { panel.settled = on }   // not switched back meanwhile
                    }
                }
                RunLoop.main.add(settle, forMode: .common)
            }
            .onGeometryChange(for: Bool.self) { $0.size.width >= beside } action: { panel.beside = $0 }
            .onGeometryChange(for: Bool.self) { $0.size.width >= ToolbarSearchField.roomyWindow } action: { panel.roomy = $0 }
    }
}

struct AssistantView: View {
    /// Lines longer than this are hard to read, however wide the window.
    static let column: CGFloat = 760
    @ObservedObject var assistant: Assistant
    @ObservedObject var settings: AssistantSettings
    @ObservedObject var panel: AssistantPanelState
    let page: AssistantPlace
    @FocusState private var typing: Bool
    @StateObject private var follow = ChatFollow()
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        VStack(spacing: 0) {
            header
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    conversation
                    composer
                }
                // Filling the window, the room beside the conversation says what it can do.
                if panel.full && settings.abilities {
                    HStack(spacing: 0) {
                        Divider()
                        AssistantAbilitiesView(assistant: assistant, settings: settings)
                    }
                    .transition(still ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }
            }
            // Only hiding and showing the column glides: filling the window still switches in one step (see AssistantDock).
            .animation(still ? .easeOut(duration: 0.15) : .smooth(duration: 0.3), value: settings.abilities)
        }
        .onAppear { typing = true }
        .onChange(of: panel.focus) { typing = true }
        // One step back at a time: to the side first, then away.
        .onExitCommand { if assistant.voice.on { assistant.unspeak() } else if panel.full { panel.full = false } else { panel.shown = false } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Assistant")
    }

    private var header: some View {
        HStack(spacing: DS.Space.s) {
            Text("Assistant").font(.headline)
            Spacer()
            // Hidden, the column comes back from here, apart from the buttons that move or close the chat.
            if panel.full && !settings.abilities {
                Button { settings.abilities = true } label: { Label("What It Can Do", systemImage: "sidebar.trailing") }
                    .help("Show what the assistant can do")
                Divider().frame(height: 16)
            }
            Menu {
                Picker("Model", selection: $settings.engine) {
                    ForEach(AssistantEngine.allCases, id: \.self) { e in
                        Label(e == .claude ? "Claude (Recommended)" : e.title, systemImage: e.symbol).tag(e)
                    }
                }
                .pickerStyle(.inline)
                Divider()
                Button("Assistant Settings…") { _ = assistant.open(.highlight(.element(.assistant))) }
            } label: { Label(settings.engine.title, systemImage: settings.engine.symbol) }
                .fixedSize()
                .disabled(assistant.working)
                .help("Who answers")
            Button { assistant.clear(); typing = true } label: { Image(systemName: "eraser") }
                .disabled(assistant.messages.isEmpty || assistant.working)
                .help("Clear the chat. It isn't kept.")
                .accessibilityLabel("Clear the chat")
            Button { panel.full.toggle(); typing = true } label: {
                Image(systemName: panel.full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            }
                .help(panel.full ? "Back to the side (⇧⌥⌘A)" : "Fill the window (⇧⌥⌘A)")
                .accessibilityLabel(panel.full ? "Back to the side" : "Fill the window")
            // Fold keeps the field at the bottom to go on from. Close leaves only Chat in the toolbar.
            Button { fold(bar: true) } label: { Image(systemName: "chevron.down") }
                .help("Fold into the field at the bottom (⌥⌘A). The chat stays until you quit.")
                .accessibilityLabel("Fold")
            Button { fold(bar: false) } label: { Image(systemName: "xmark") }
                .help("Close. Chat in the toolbar brings it back, the chat stays until you quit.")
                .accessibilityLabel("Close")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.m)
    }

    private func fold(bar: Bool) {
        panel.full = false
        panel.shown = false
        settings.bar = bar
    }

    /// The message you sent among new ones (a question or a UI command): the chat follows its answer again.
    nonisolated static func asked(_ new: some Sequence<Assistant.Message>) -> UUID? {
        new.first { $0.kind == .question || $0.kind == .command }?.id
    }

    /// Within a few lines of the end: a scroll that stops here keeps following the answer, one above it stops.
    nonisolated static func nearEnd(offset: CGFloat, visible: CGFloat, content: CGFloat) -> Bool {
        offset + visible >= content - 48
    }

    /// What grows while an answer arrives: each change brings its newest part into view.
    private var growth: [Int] {
        guard let m = assistant.messages.last else { return [] }
        return [assistant.messages.count, m.text.count, m.steps.count, m.cards.count, assistant.working ? 1 : 0]
    }

    private var conversation: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.l) {
                    if assistant.messages.isEmpty, assistant.held == nil { suggestions }
                    ForEach(assistant.messages) { message in
                        let last = message.id == assistant.messages.last?.id
                        AssistantMessageView(message: message, working: assistant.working && last, busy: assistant.working, last: last, assistant: assistant)
                            .equatable()
                            .id(message.id)
                    }
                    if let held = assistant.held { AssistantChoice(question: held.shown ?? held.text) { assistant.choose($0) } }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, DS.Space.l)
                .frame(maxWidth: panel.full ? Self.column : .infinity, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            // Opened (on the side or in the whole window), it shows the latest messages, not the start. Only the first
            // offset: a short chat still starts at the top.
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .onChange(of: panel.full) { Task { @MainActor in scroll.scrollTo("end", anchor: .bottom) } }
            // The answer is followed to its newest part as it arrives. Scroll up and it stops: what you read stays
            // put. Scroll back to the end, or send again, and it follows again.
            .onChange(of: assistant.messages.count) { old, new in
                if new > old, Self.asked(assistant.messages.suffix(new - old)) != nil { follow.on = true }
            }
            .onChange(of: growth) { if follow.on { scroll.scrollTo("end", anchor: .bottom) } }
            .onScrollPhaseChange { _, phase, context in
                if phase == .interacting { follow.moved = true }
                guard phase == .idle, follow.moved else { return }
                follow.moved = false
                let g = context.geometry
                follow.on = Self.nearEnd(offset: g.contentOffset.y, visible: g.containerSize.height, content: g.contentSize.height)
            }
            // Starting a new message: the end, where it will go.
            .onChange(of: assistant.draft.isEmpty) { _, empty in
                guard !empty else { return }
                follow.on = true
                withAnimation(.smooth(duration: 0.3)) { scroll.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: assistant.held) { scroll.scrollTo("end", anchor: .bottom) }
        }
        .frame(maxHeight: .infinity)
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.m) {
                BlipView(mood: .idle, size: 56, lively: true, pokeable: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hi, I'm Blip").font(.headline)
                    Text(settings.commandsOnly ? "I open, filter and select on this Mac. Say or type what to do."
                         : "I look things up in what Hostwatch recorded on this Mac, and open what I find.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            .padding(.bottom, DS.Space.s)
            if !settings.commandsOnly {
                Text("Ask about this Mac").foregroundStyle(.secondary)
                ForEach(page.starters, id: \.self) { text in
                    Button(text) { assistant.send(text) }.buttonStyle(.glass).controlSize(.small)
                }
            }
            Text(settings.commandsOnly ? "Say or type what to do" : "Or have something done").foregroundStyle(.secondary)
                .padding(.top, settings.commandsOnly ? 0 : DS.Space.s)
            ForEach(page.actions.filter { !settings.commandsOnly || UICommand.parse($0, on: page) != nil }, id: \.self) { text in
                // A UI command is done here at once. The rest goes to the assistant, which may ask you to confirm.
                let here = UICommand.parse(text, on: page) != nil
                Button { assistant.send(text) } label: { Label(text, systemImage: here ? "cursorarrow.click.2" : "sparkles") }
                    .buttonStyle(.glass).controlSize(.small)
                    .help(here ? "A UI command: done at once, no AI asked" : "Asks the assistant")
            }
        }
        .padding(.top, DS.Space.s)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .bottom, spacing: DS.Space.s) {
                TextField("Question", text: $assistant.draft, prompt: Text("Ask about this Mac"), axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...6)
                    .focused($typing)
                    .onSubmit { assistant.send() }
                    .padding(.vertical, DS.Space.xs)
                VoiceButton(assistant: assistant, voice: assistant.voice)
                if assistant.working {
                    // Where Send was, the same round button: a glass capsule here stood wider and lower than it.
                    AIGlowButton(title: "Stop", systemImage: "stop.fill", iconOnly: true, lit: true) { assistant.stop() }
                        .help("Stop")
                } else {
                    AIGlowButton(title: "Send", systemImage: "arrow.up", iconOnly: true, lit: true) { assistant.send() }
                        .disabled(assistant.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .help("Send (↩)")
                }
            }
            .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s)
            .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
            .overlay { if assistant.working { AIWorkingGlow(cornerRadius: DS.Radius.inset).allowsHitTesting(false) } }
            AssistantVoiceLine(assistant: assistant, voice: assistant.voice)
            AssistantPrivacyLine(settings: settings)
        }
        .padding(DS.Space.l)
        .frame(maxWidth: panel.full ? Self.column : .infinity)
        .frame(maxWidth: .infinity)
    }
}

private struct AssistantVoiceLine: View {
    @ObservedObject var assistant: Assistant
    @ObservedObject var voice: VoiceInput
    var body: some View { VoiceLine(voice: voice, empty: assistant.draft.isEmpty) }
}

/// Where what you ask goes, in view all the time.
private struct AssistantPrivacyLine: View {
    @ObservedObject var settings: AssistantSettings

    var body: some View {
        Text(settings.commandsOnly ? "Commands only: Hostwatch opens, filters and selects on this Mac. No AI is asked and nothing leaves it."
             : settings.engine.privacy(CustomAIConfig.address()) + " It can read and open pages. It changes nothing without you.")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct AssistantMessageView: View, @MainActor Equatable {      // an answer being written redraws itself, not the ones above
    let message: Assistant.Message
    let working: Bool
    let busy: Bool
    let last: Bool
    let assistant: Assistant

    static func == (a: Self, b: Self) -> Bool { a.message == b.message && a.working == b.working && a.busy == b.busy && a.last == b.last }
    private func open(_ target: AssistantTarget) { _ = assistant.open(target) }

    var body: some View {
        switch message.kind {
        case .question:
            Text(message.text)
                .textSelection(.enabled)
                .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s)
                .background(DS.selectionFill, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, DS.Space.xl * 2)
                .accessibilityLabel("You asked: \(message.text)")
        case .note:
            Text(message.text).font(.caption).foregroundStyle(.secondary)
        case .answer:
            // No Blip beside a finished answer: the header's, in the latest message's mood, is enough (one per answer crowded it).
            answer.frame(maxWidth: .infinity, alignment: .leading)
        case .command:
            UICommandLine(said: message.text, done: message.steps.first?.title ?? "")
        }
    }

    private var answer: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            ForEach(message.steps) { step in
                stepLine(step)
            }
            if !message.text.isEmpty {
                Text(AssistantText.styled(message.text))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } else if working, message.steps.allSatisfy({ $0.state != .running }) {
                // Blip thinking where the answer will be, at the size its thought dots show: the wait is its moment.
                HStack(spacing: DS.Space.s) {
                    BlipView(mood: .thinking, size: 40)
                    Text("Thinking…").font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            if let problem = message.problem {
                Label(problem, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !working {
                ForEach(message.steps.filter(\.open)) { step in
                    if let result = step.result {
                        AssistantResultView(result: result, busy: busy, open: open, ask: { assistant.ask(about: $0) }, quit: { assistant.askToQuit([$0], in: message.id) },
                                            range: { assistant.show(step.id, since: $0) }, loading: step.loading)
                    }
                }
            }
            if !working, let proposal = message.proposal {
                AssistantProposalCard(proposal: proposal, composer: assistant.composer)
            }
            if !working, let quit = message.quit {
                AssistantQuitCard(quit: quit, touchID: AssistantQuitCard.hasTouchID, go: { assistant.quit(message.id, force: $0) },
                                  dismiss: { assistant.dismissQuit(message.id) })
            }
            if !working, let noise = message.noise {
                AssistantNoiseCard(noise: noise, touchID: AssistantQuitCard.hasTouchID, toggle: { assistant.toggleNoise(message.id, $0.id) },
                                   toggleLaunch: { assistant.toggleNoise(message.id, $0.id) },
                                   allow: { assistant.quiet(message.id) }, undo: { assistant.undoQuiet(message.id) },
                                   dismiss: { assistant.dismissNoise(message.id) })
            }
            if !working, let forget = message.forget {
                AssistantForgetCard(forget: forget, touchID: AssistantQuitCard.hasTouchID, go: { assistant.forget(message.id) },
                                    dismiss: { assistant.dismissForget(message.id) })
            }
            ForEach(message.cards) { card in
                Button { open(card.target) } label: {
                    HStack(spacing: DS.Space.s) {
                        Image(systemName: card.symbol).foregroundStyle(.secondary).frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(card.title).lineLimit(1)
                            Text(card.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(DS.Face.mark).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s)
                    .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open \(card.title)")
                .accessibilityLabel("Open \(card.title), \(card.detail)")
            }
            if last, !busy, let next = message.steps.last(where: \.open)?.result?.next, !next.isEmpty {
                ForEach(next, id: \.self) { text in
                    Button(text) { assistant.send(text) }.buttonStyle(.glass).controlSize(.small)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What was looked up. With something to show, it is a button that unfolds it.
    @ViewBuilder private func stepLine(_ step: Assistant.Step) -> some View {
        if step.state == .done, step.call?.tool == AssistantTools.highlight, let target = step.call?.target {
            HighlightLine(title: step.title) { _ = assistant.open(target) }
        } else {
            plainStep(step)
        }
    }

    @ViewBuilder private func plainStep(_ step: Assistant.Step) -> some View {
        let line = HStack(spacing: 6) {
            switch step.state {
            case .running: ProgressView().controlSize(.mini)
            case .done: Image(systemName: "checkmark").font(DS.Face.mark)
            case .failed: Image(systemName: "xmark").font(DS.Face.mark)
            }
            Text(step.title).lineLimit(2)
            if step.result?.isEmpty == false, !working {
                Image(systemName: "chevron.right").font(DS.Face.mark).rotationEffect(.degrees(step.open ? 90 : 0))
            }
        }
        .font(.caption).foregroundStyle(.secondary)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(step.state == .running ? "Working" : step.state == .failed ? "Didn't work" : "Done")
        if step.result?.isEmpty == false, !working {
            Button { withAnimation(.snappy(duration: 0.2)) { assistant.toggle(step, in: message) } } label: { line }
                .buttonStyle(.plain)
                .help(step.open ? "Hide what it found" : "Show what it found")
        } else {
            line
        }
    }
}

/// Asked once, with the first question: who answers it, and what leaves this Mac with each.
private struct AssistantChoice: View {
    let question: String
    let choose: (AssistantEngine) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text("Who should answer?").font(.headline)
            Text("“\(question)” waits for your choice. You're asked once, and can change it above.")
                .foregroundStyle(.secondary).lineLimit(4).fixedSize(horizontal: false, vertical: true)
            ForEach(AssistantEngine.allCases, id: \.self) { e in
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    let words = Label(e == .claude ? "Claude (Recommended)" : e.title, systemImage: e.symbol)
                    if e == .claude {
                        Button { choose(e) } label: { words }.buttonStyle(.glassProminent)
                    } else {
                        Button { choose(e) } label: { words }.buttonStyle(.glass)
                    }
                    Text(e.help + " " + e.privacy(CustomAIConfig.address())).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(DS.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
    }
}

/// The three engines, the cloud model first and recommended, each with what it is good for. The cloud model is the
/// provider chosen in Settings ▸ Models: named here, changed there, so the two never differ.
struct AssistantEnginePicker: View {
    @ObservedObject var settings: AssistantSettings
    @EnvironmentObject private var ui: SettingsState
    @StateObject private var server = AIModelSettingsState()

    /// Rows of their own, not one stacked row: in a grouped form each gets its line and its room.
    @ViewBuilder var body: some View {
        Picker("Who answers", selection: $settings.engine) {
            ForEach(AssistantEngine.allCases, id: \.self) { e in
                Text(e == .claude ? "Cloud Model (recommended)" : e.title).tag(e)
            }
        }
        .radioChoices()
        if settings.engine == .claude {
            LabeledContent("Provider") {
                HStack(spacing: DS.Space.s) {
                    Text(AIProvider.current.title).foregroundStyle(.secondary)
                    Button("Change…") { ui.open(.models) }.controlSize(.small)
                        .help("The cloud model is chosen in Settings ▸ Models")
                }
            }
        }
        if settings.engine == .server { CustomServerRows(state: server) }
        Text(settings.engine.help + " " + settings.engine.privacy(server.config)
             + (settings.engine == .server ? " The same server as Custom Server in Settings ▸ Models."
                : settings.engine == .claude ? " The same provider as Settings ▸ Models." : ""))
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Settings ▸ AI ▸ Assistant.
struct AssistantSettingsSection: View {
    @ObservedObject var settings = AssistantSettings.shared

    var body: some View {
        Section {
            Toggle("Ask Hostwatch in words", isOn: $settings.enabled).spotlight(.assistant)
            if settings.enabled {
                Picker("Answers", selection: $settings.commandsOnly) {
                    Text("AI Assistant").tag(false)
                    Text("Commands Only, No AI").tag(true)
                }
                if !settings.commandsOnly { AssistantEnginePicker(settings: settings) }
            }
        } header: {
            Text("Assistant")
        } footer: {
            Footnote("Ask about this Mac in the field over every page or with ⌥⌘A. It reads what Hostwatch recorded and opens pages. It can "
                     + "propose patterns of your work to mark Safe, which only you approve. It can't change settings or run anything, and chats aren't saved. Off removes it from the app.")
        }
    }
}

/// A UI command in the chat: what you said, what Hostwatch did, and that no AI was asked for it.
struct UICommandLine: View {
    let said: String
    let done: String

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.s) {
            Image(systemName: "cursorarrow.click.2").foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(done).font(.callout.weight(.medium))
                Text("“\(said)”").font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: DS.Space.s)
            Text("UI Command")
                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(DS.insetFill, in: Capsule())
                .help("Done by Hostwatch on this Mac. No AI was asked.")
        }
        .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s)
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("UI command: \(said). \(done). No AI was asked.")
    }
}

/// "Highlighted Hostwatch in Running Now": what the assistant lit, in the light's own violet, with a way to light it
/// again once it has faded. A grey "Pointed at it" among the lookups didn't say anything happened on screen.
struct HighlightLine: View {
    static let symbol = "sparkle.magnifyingglass"
    let title: String
    let again: () -> Void

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Image(systemName: Self.symbol).foregroundStyle(Color(nsColor: AIWorkingGlow.violet))
            Text(title).font(.callout).lineLimit(2)
            Spacer(minLength: 0)
            Button("Show Again", action: again).buttonStyle(CapsuleActionStyle()).controlSize(.small).fixedSize()
                .help("Light it up again on its page")
        }
        .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s)
        .background(SpotlightGlow.wash, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Whether the chat follows the answer to its end. Not published: a change moves the list, never redraws it.
@MainActor final class ChatFollow: ObservableObject {
    var on = true
    /// You moved the list yourself since it last stopped.
    var moved = false
}
