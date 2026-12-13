import SwiftUI

/// The latest answer above the Ask field: read it where you asked, without the chat covering the page. The same
/// message view as the chat, so steps, results and cards work here too. Taller answers scroll inside it.
struct AssistantPeek: View {
    @ObservedObject var assistant: Assistant
    @ObservedObject var panel: AssistantPanelState
    @State private var height: CGFloat = 0
    /// Past this the answer scrolls: the page above stays in view.
    static let most: CGFloat = 360

    var body: some View {
        let shown = Self.latest(assistant.messages)
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: DS.Space.s) {
                    Text("Assistant").font(.headline)
                    Spacer(minLength: 0)
                    Button { panel.peek = false; panel.shown = true; panel.focus += 1 } label: {
                        Label("Open in Chat", systemImage: "bubble.left.and.text.bubble.right")
                    }
                    .buttonStyle(CapsuleActionStyle()).controlSize(.small)
                    .help("Open the whole conversation (⌥⌘A)")
                    Button { panel.peek = false } label: {
                        Image(systemName: "xmark").font(.callout).foregroundStyle(.secondary).frame(width: 24, height: 24).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Hide the answer. Open in Chat shows it again.")
                    .accessibilityLabel("Hide the answer")
                }
                .padding(.horizontal, DS.Space.l).padding(.top, DS.Space.m).padding(.bottom, DS.Space.s)
                ScrollViewReader { scroll in
                    ScrollView {
                        VStack(alignment: .leading, spacing: DS.Space.m) {
                            ForEach(shown) { message in
                                let last = message.id == shown.last?.id
                                AssistantMessageView(message: message, working: assistant.working && last, busy: assistant.working,
                                                     last: last, assistant: assistant)
                                    .equatable()
                            }
                            Color.clear.frame(height: 1).id("end")
                        }
                        .padding(.horizontal, DS.Space.l).padding(.bottom, DS.Space.m)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                    }
                    // As tall as the answer, up to `most`: a scroll view alone takes all the height it is offered.
                    .frame(height: min(max(height, 1), Self.most))
                    .onChange(of: shown.map { [$0.text.count, $0.steps.count, $0.cards.count] }) { scroll.scrollTo("end", anchor: .bottom) }
                }
            }
            .frame(maxWidth: 680)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: DS.Radius.section, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
            .shadow(color: .black.opacity(0.28), radius: 20, y: 10)
            .padding(.horizontal, DS.Space.xl)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("The assistant's answer")
        }
    }

    /// Your last question and what came after it.
    static func latest(_ messages: [Assistant.Message]) -> [Assistant.Message] {
        guard let i = messages.lastIndex(where: { $0.kind == .question }) else { return [] }
        let after = Array(messages[i...])
        return after.count > 1 ? after : []
    }
}
