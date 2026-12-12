import SwiftUI

/// The microphone beside a question field. Listening, it stands pushed in and a ring follows your voice.
struct VoiceButton: View {
    @ObservedObject var assistant: Assistant
    @ObservedObject var voice: VoiceInput
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.controlSize) private var size
    @StateObject private var hover = AIGlowHover()

    var body: some View {
        if voice.available {
            let on = voice.on
            Button { assistant.speak() } label: {
                Group {
                    if voice.state == .starting || voice.state == .finishing { ProgressView().controlSize(.small) }
                    else { Image(systemName: on ? "mic.fill" : "mic").foregroundStyle(on ? AnyShapeStyle(AIGlow.iconGradient) : AnyShapeStyle(.secondary)) }
                }
                .font(size == .small || size == .mini ? .callout : .body)
                // The size of Send beside it, with a faint circle under the pointer.
                .frame(width: size == .small || size == .mini ? 24 : 28, height: size == .small || size == .mini ? 24 : 28)
                .background {
                    if !on && hover.on { Circle().fill(Color.primary.opacity(0.08)) }
                    if on {
                        Circle().strokeBorder(AIGlow.iconGradient, lineWidth: 1.5)
                        Circle().fill(AIGlow.iconGradient).opacity(0.12 + 0.3 * voice.level).scaleEffect(still ? 1 : 1 + 0.35 * voice.level)
                    }
                }
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { inside in withAnimation(.easeOut(duration: 0.15)) { hover.on = inside } }
            .animation(still ? nil : .easeOut(duration: 0.12), value: voice.level)
            .disabled(assistant.working || voice.state == .finishing)
            .help(on ? "Stop, and keep the words (⌥⌘S). Esc drops them." : "Speak your question (⌥⌘S). \(voice.settings.spoken), on this Mac.")
            .accessibilityLabel(on ? "Stop listening" : "Speak")
            .accessibilityValue(voice.state == .listening ? "Listening" : "")
        }
    }
}

/// What the microphone says in words: that it listens, or why it can't.
struct VoiceLine: View {
    @ObservedObject var voice: VoiceInput
    /// Nothing heard yet.
    let empty: Bool

    static let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!

    var body: some View {
        if let problem = voice.problem {
            HStack(spacing: DS.Space.s) {
                Label(problem, systemImage: "mic.slash").lineLimit(2)
                if voice.denied { Button("Open System Settings…") { NSWorkspace.shared.open(Self.settings) }.buttonStyle(.glass).controlSize(.small).fixedSize() }
                Button { voice.dismiss() } label: { Image(systemName: "xmark").font(DS.Face.mark) }
                    .buttonStyle(.plain).help("Dismiss").accessibilityLabel("Dismiss")
            }
            .font(.callout).foregroundStyle(.secondary)
        } else if voice.state == .listening {
            Text(empty ? "Listening…" : voice.settings.sendAfterPause ? "Sent when you stop" : "Press the microphone when you finish").font(.callout).foregroundStyle(.secondary).lineLimit(1).fixedSize()
        }
    }
}
