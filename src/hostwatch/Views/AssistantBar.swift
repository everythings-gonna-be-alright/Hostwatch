import SwiftUI

/// The assistant's question field: the one place to ask or to say where to go. It floats over every page as glass,
/// fixed to the window (`AskBarSpace` keeps rows reachable under it), and gives way to the panel once that is open.
struct AssistantBar: View {
    @ObservedObject var assistant: Assistant
    @ObservedObject var panel: AssistantPanelState
    let page: AssistantPlace
    @FocusState private var typing: Bool
    @StateObject private var hover = AIGlowHover()

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Image(systemName: "sparkles").font(.title3).foregroundStyle(AIGlow.iconGradient).accessibilityHidden(true)
            TextField("Ask about this Mac", text: $assistant.draft, prompt: Text("Ask about this Mac, or say what to open"))
                .textFieldStyle(.plain)
                .focused($typing)
                .onSubmit { ask(nil) }
            if assistant.working {
                Text("Looking…").font(.callout).foregroundStyle(.secondary)
            } else if assistant.draft.isEmpty {
                if let first = page.starters.first {
                    Button { ask(first) } label: {
                        Text(first).font(.callout).lineLimit(1)
                            .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.xs)
                            .background(DS.insetFill, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Ask this")
                }
            }
            if !assistant.messages.isEmpty, assistant.draft.isEmpty {
                Button { open() } label: { Image(systemName: "bubble.left.and.text.bubble.right") }
                    .buttonStyle(.borderless).help("Show the chat (⌥⌘A)").accessibilityLabel("Show the chat")
            }
            if !assistant.draft.isEmpty {
                AIGlowButton(title: "Ask", systemImage: "arrow.up", iconOnly: true, lit: true) { ask(nil) }.controlSize(.small).help("Ask (↩)")
            }
        }
        .padding(.leading, DS.Space.l).padding(.trailing, DS.Space.s)
        .frame(maxWidth: 680).frame(height: AskBarSpace.height)
        .background { AIGlow(strength: typing || hover.on ? 0.22 : 0.10, moving: typing || hover.on).clipShape(Capsule()) }
        .glassEffect(.regular, in: Capsule())
        .overlay { if assistant.working { AIWorkingGlow(cornerRadius: .infinity).allowsHitTesting(false) } }
        // Two shadows lift it off the page: a tight one for its edge, a wide one for its height.
        .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
        .shadow(color: .black.opacity(0.28), radius: 20, y: 10)
        .contentShape(Capsule())                        // only the bar takes clicks, the rows beside it keep theirs
        .onHover { inside in withAnimation(.easeOut(duration: 0.25)) { hover.on = inside } }
        .padding(.horizontal, DS.Space.xl)
        .onExitCommand { typing = false }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Assistant")
    }

    /// The answer needs the panel. Opening a page doesn't: the page itself is the answer.
    private func ask(_ text: String?) {
        let words = text ?? assistant.draft
        guard !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return open() }
        let onlyOpens = AssistantPlace.asked(words) != nil
        assistant.send(text)
        if !onlyOpens { open() }
    }

    private func open() { panel.shown = true; panel.focus += 1 }
}

/// The toolbar's way in: the app's AI button as a circle the size of the buttons beside it, lit while the panel is
/// open, with a comet round it while it works.
struct AssistantToolbarButton: View {
    @ObservedObject var assistant: Assistant
    @ObservedObject var panel: AssistantPanelState

    var body: some View {
        AIGlowButton(title: "Ask", iconOnly: true, lit: panel.shown, side: DS.toolbarButton) {
            panel.shown.toggle()
            if panel.shown { panel.focus += 1 }
        }
        .overlay { if assistant.working { AIWorkingGlow(cornerRadius: .infinity).allowsHitTesting(false) } }
        .help("Ask about this Mac and open pages (⌥⌘A)")
        .spotlight(.ask, radius: .infinity, room: 0)
        .accessibilityLabel("Assistant")
        .accessibilityValue(assistant.working ? "Working" : panel.shown ? "Open" : "Closed")
    }
}
