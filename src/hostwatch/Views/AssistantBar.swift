import SwiftUI

/// The assistant's question field: the one place to ask or to say where to go. It floats over every page as glass,
/// fixed to the window (`AskBarSpace` keeps rows reachable under it), and gives way to the panel once that is open.
/// Closed, it goes into the toolbar's Chat button.
struct AssistantBar: View {
    @ObservedObject var assistant: Assistant
    @ObservedObject var panel: AssistantPanelState
    @ObservedObject var settings: AssistantSettings
    @ObservedObject var flight: AskBarFlight
    let page: AssistantPlace
    @ObservedObject var voice: VoiceInput
    @FocusState private var typing: Bool
    @StateObject private var hover = AIGlowHover()

    var body: some View {
        HStack(spacing: DS.Space.s) {
            // Blip in colour, as in the chat: it thinks while the assistant works and listens while you speak. A click
            // opens the chat beside the page.
            Button { panel.show(full: false) } label: { AssistantBlip(assistant: assistant, voice: voice, size: 26).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .help("Open the chat")
                .accessibilityLabel("Open the chat")
            TextField("Ask about this Mac", text: $assistant.draft, prompt: Text(settings.commandsOnly ? "Say what to open, filter or select" : "Ask about this Mac, or say what to open"))
                .textFieldStyle(.plain)
                .focused($typing)
                .onSubmit { ask(nil) }
            if voice.on || voice.problem != nil {
                VoiceLine(voice: voice, empty: assistant.draft.isEmpty)
            } else if assistant.working {
                Text("Looking…").font(.callout).foregroundStyle(.secondary)
            } else if assistant.draft.isEmpty {
                let offers = settings.commandsOnly ? page.actions.filter { UICommand.parse($0, on: page) != nil } : page.starters
                if !offers.isEmpty {
                    // A new idea every few seconds, held while the pointer is on the bar so the one you aim at stays.
                    TimelineView(.animation(minimumInterval: Self.turn, paused: hover.on || offers.count < 2)) { context in
                        let first = offers[Self.offer(at: context.date, of: offers.count)]
                        ZStack {
                            Button { ask(first) } label: {
                                Text(first).font(.callout).lineLimit(1)
                                    .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.xs)
                                    .background(DS.insetFill, in: Capsule())
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("Ask this")
                            .id(first)
                            .transition(.opacity)
                        }
                        .animation(.easeInOut(duration: 0.35), value: first)
                    }
                }
            }
            if !assistant.messages.isEmpty, assistant.draft.isEmpty, !panel.peek {
                // The last answer back above the field, the chat a click further.
                Button { panel.peek = true } label: { Image(systemName: "text.bubble") }
                    .buttonStyle(.borderless).help("Show the last answer").accessibilityLabel("Show the last answer")
            }
            VoiceButton(assistant: assistant, voice: voice)
            if !assistant.draft.isEmpty, !voice.on {
                AIGlowButton(title: "Ask", systemImage: "arrow.up", iconOnly: true, lit: true) { ask(nil) }.controlSize(.small).help("Ask (↩)")
            }
            Button { panel.show(full: true) } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right").font(.callout).foregroundStyle(.secondary).frame(width: 24, height: 24).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Open the assistant in the whole window (⇧⌥⌘A)")
            .accessibilityLabel("Open in the whole window")
            Button { flight.close(settings) } label: {
                Image(systemName: "xmark").font(.callout).foregroundStyle(.secondary).frame(width: 24, height: 24).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Close. Ask in the toolbar brings it back.")
            .accessibilityLabel("Close")
        }
        .padding(.leading, DS.Space.l).padding(.trailing, DS.Space.s)
        .frame(maxWidth: 680).frame(height: AskBarSpace.height)
        .background { AIGlow(strength: typing || hover.on ? 0.22 : 0.10, moving: typing || hover.on).clipShape(Capsule()) }
        .glassEffect(.regular, in: Capsule())
        .overlay { if assistant.working { AIWorkingGlow(cornerRadius: .infinity).allowsHitTesting(false) } }
        // Two shadows lift it off the page: a tight one for its edge, a wide one for its height.
        .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
        .shadow(color: .black.opacity(0.28), radius: 20, y: 10)
        .background(FlightAnchor { flight.bar = $0 })
        .spotlight(.ask, radius: .infinity, room: 0)
        .onChange(of: flight.landed) { typing = true }
        .contentShape(Capsule())                        // only the bar takes clicks, the rows beside it keep theirs
        .onHover { inside in withAnimation(.easeOut(duration: 0.25)) { hover.on = inside } }
        .padding(.horizontal, DS.Space.xl)
        .onExitCommand { if voice.on { assistant.unspeak() } else if panel.peek { panel.peek = false } else { typing = false } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Assistant")
    }

    /// Seconds each offered question stays.
    static let turn: TimeInterval = 8

    /// Which offered question shows at a moment: the same for everyone looking, one after another.
    static func offer(at date: Date, of count: Int) -> Int {
        count < 2 ? 0 : Int(date.timeIntervalSinceReferenceDate / turn) % count
    }

    /// The answer shows above the field. A UI command needs nothing: the page itself is the answer. Choosing who answers
    /// needs the chat.
    private func ask(_ text: String?) {
        let words = text ?? assistant.draft
        guard !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return open() }
        if assistant.send(text) { panel.peek = false } else if assistant.held != nil { open() } else { panel.peek = true }
    }

    private func open() { panel.peek = false; panel.shown = true; panel.focus += 1 }
}

/// The toolbar's way in while the bar is away: the app's AI button, as high as the buttons beside it. It opens the chat,
/// or stands pushed in while the chat is open and closes that. With the bar on screen its place is kept empty,
/// so nothing beside it moves and the bar has somewhere to go.
struct AssistantToolbarButton: View {
    @ObservedObject var assistant: Assistant
    @ObservedObject var panel: AssistantPanelState
    @ObservedObject var settings: AssistantSettings
    @ObservedObject var flight: AskBarFlight

    var body: some View {
        let here = (panel.shown || !settings.bar) && !flight.flying
        AIGlowButton(title: "Chat", on: panel.shown, main: true, side: DS.toolbarButton) {
            // The chat itself, not the field: pressing Chat to get a field at the bottom read as the button failing.
            // A double click's second press arrives after the first opened the side: it fills the window instead of closing.
            if (NSApp.currentEvent?.clickCount ?? 1) >= 2 { panel.peek = false; panel.shown = true; panel.full = true; panel.focus += 1 }
            else if panel.shown { panel.shown = false } else { panel.peek = false; panel.shown = true; panel.focus += 1 }
        }
        .background(FlightAnchor { flight.button = $0 })
        // No comet here while it works: the chat shows that, and a light circling the toolbar pulled the eye away.
        .help(panel.shown ? "Close the assistant (⌥⌘A)" : "Open the chat: ask about this Mac and open pages (⌥⌘A). Double-click to fill the window.")
        .spotlight(.ask, radius: .infinity, room: 0)
        .accessibilityLabel("Assistant")
        .accessibilityValue(assistant.working ? "Working" : panel.shown ? "Open" : "Closed")
        .opacity(here ? 1 : 0)
        .allowsHitTesting(here)
        .accessibilityHidden(!here)
    }
}
