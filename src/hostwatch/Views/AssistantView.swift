import SwiftUI

/// Puts the assistant at the window's trailing edge: beside the page when both fit, over it in a smaller window. The
/// page itself never gets narrower than the width every page is made for.
struct AssistantDock: ViewModifier {
    let assistant: Assistant
    @ObservedObject var panel: AssistantPanelState
    @Environment(\.accessibilityReduceMotion) private var still
    static let width: CGFloat = 380

    func body(content: Content) -> some View {
        let room = ActivityWindowView.minSize.width + Self.width
        return content
            .padding(.trailing, panel.shown && panel.beside ? Self.width : 0)
            .overlay(alignment: .trailing) {
                if panel.shown {
                    AssistantView(assistant: assistant, settings: assistant.settings, panel: panel)
                        .frame(width: Self.width - DS.Space.m)
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: DS.Radius.section, style: .continuous))
                        .padding(.vertical, DS.Space.m).padding(.trailing, DS.Space.m)
                        .transition(still ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.22), value: panel.shown)
            .onGeometryChange(for: Bool.self) { $0.size.width >= room } action: { panel.beside = $0 }
    }
}

struct AssistantView: View {
    @ObservedObject var assistant: Assistant
    @ObservedObject var settings: AssistantSettings
    @ObservedObject var panel: AssistantPanelState
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            if settings.enabled {
                conversation
                composer
            } else {
                AssistantIntro(settings: settings) { panel.focus += 1 }
            }
        }
        .onAppear { typing = true }
        .onChange(of: panel.focus) { typing = true }
        .onExitCommand { panel.shown = false }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Assistant")
    }

    private var header: some View {
        HStack(spacing: DS.Space.s) {
            Text("Assistant").font(.headline)
            Spacer()
            if settings.enabled {
                Menu {
                    Picker("Model", selection: $settings.engine) {
                        ForEach(AssistantEngine.allCases, id: \.self) { e in
                            Label(e == .claude ? "Claude (Recommended)" : e.title, systemImage: e.symbol).tag(e)
                        }
                    }
                    .pickerStyle(.inline)
                    Divider()
                    Button("AI Settings…") { _ = assistant.open(.place(.settingsAI, search: "")) }
                    Button("Turn Off") { settings.enabled = false }
                } label: { Label(settings.engine.title, systemImage: settings.engine.symbol) }
                    .fixedSize()
                    .disabled(assistant.working)
                    .help("Who answers")
                Button { assistant.clear(); typing = true } label: { Image(systemName: "square.and.pencil") }
                    .disabled(assistant.messages.isEmpty)
                    .help("New chat. This one isn't kept.")
                    .accessibilityLabel("New chat")
            }
            Button { panel.shown = false } label: { Image(systemName: "xmark") }
                .help("Close (⌥⌘A). The chat stays until you quit.")
                .accessibilityLabel("Close")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.m)
    }

    private var conversation: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.l) {
                    if assistant.messages.isEmpty { suggestions }
                    ForEach(assistant.messages) { message in
                        AssistantMessageView(message: message, working: assistant.working && message.id == assistant.messages.last?.id) {
                            _ = assistant.open($0)
                        }
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, DS.Space.l)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: assistant.messages) { scroll.scrollTo("end", anchor: .bottom) }
        }
        .frame(maxHeight: .infinity)
    }

    static let starters = ["What needs a look today?", "Which new domains were contacted, and by what?",
                           "What did my coding agents do today?", "Open the firewall"]

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Text("Ask about this Mac, or say what to open.").foregroundStyle(.secondary)
            ForEach(Self.starters, id: \.self) { text in
                Button(text) { assistant.send(text) }.buttonStyle(.glass).controlSize(.small)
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
                if assistant.working {
                    Button { assistant.stop() } label: { Image(systemName: "stop.fill") }
                        .buttonStyle(.glass).help("Stop").accessibilityLabel("Stop")
                } else {
                    Button { assistant.send() } label: { Image(systemName: "arrow.up") }
                        .buttonStyle(.glassProminent)
                        .disabled(assistant.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .help("Send (↩)").accessibilityLabel("Send")
                }
            }
            .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s)
            .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
            AssistantPrivacyLine(settings: settings)
        }
        .padding(DS.Space.l)
    }
}

/// Where what you ask goes, in view all the time.
private struct AssistantPrivacyLine: View {
    @ObservedObject var settings: AssistantSettings

    var body: some View {
        Text(settings.engine.privacy(CustomAIConfig.address()) + " It can read and open pages, not change anything.")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct AssistantMessageView: View {
    let message: Assistant.Message
    let working: Bool
    let open: (AssistantTarget) -> Void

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
            answer
        }
    }

    private var answer: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            ForEach(message.steps) { step in
                HStack(spacing: 6) {
                    switch step.state {
                    case .running: ProgressView().controlSize(.mini)
                    case .done: Image(systemName: "checkmark").font(DS.Face.mark)
                    case .failed: Image(systemName: "xmark").font(DS.Face.mark)
                    }
                    Text(step.title).lineLimit(2)
                }
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
                .accessibilityValue(step.state == .running ? "Working" : step.state == .failed ? "Didn't work" : "Done")
            }
            if !message.text.isEmpty {
                Text(AssistantText.styled(message.text))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } else if working, message.steps.allSatisfy({ $0.state != .running }) {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Thinking…").font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            if let problem = message.problem {
                Label(problem, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Before it is on: what it does, who answers, and what leaves this Mac with each choice.
private struct AssistantIntro: View {
    @ObservedObject var settings: AssistantSettings
    let done: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                Text("Ask about what happened on this Mac in your own words. It looks things up, explains them and opens the right page. It can't change anything.")
                    .fixedSize(horizontal: false, vertical: true)
                AssistantEnginePicker(settings: settings)
                Button("Turn On Assistant") { settings.enabled = true; done() }
                    .buttonStyle(.glassProminent).controlSize(.large)
                Text("Off until you turn it on. Chats aren't saved.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, DS.Space.l).padding(.bottom, DS.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The three engines, Claude first and recommended, each with what it is good for.
struct AssistantEnginePicker: View {
    @ObservedObject var settings: AssistantSettings

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Picker("Who answers", selection: $settings.engine) {
                ForEach(AssistantEngine.allCases, id: \.self) { e in
                    Text(e == .claude ? "Claude (recommended)" : e.title).tag(e)
                }
            }
            .pickerStyle(.radioGroup)
            Text(settings.engine.help + " " + settings.engine.privacy(CustomAIConfig.address())
                 + (settings.engine == .server ? " Set its address in Settings ▸ AI." : ""))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Settings ▸ AI ▸ Assistant.
struct AssistantSettingsSection: View {
    @ObservedObject private var settings = AssistantSettings.shared

    var body: some View {
        Section {
            Toggle("Assistant in the main window", isOn: $settings.enabled)
            if settings.enabled { AssistantEnginePicker(settings: settings) }
        } header: {
            Text("Assistant")
        } footer: {
            Footnote("A chat about this Mac (⌥⌘A). It reads what Hostwatch recorded and opens pages. It can't change settings, "
                     + "decide patterns or run anything. Chats aren't saved.")
        }
    }
}
