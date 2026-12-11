import SwiftUI

/// How you talk to Hostwatch: the AI assistant (recommended, not needed), commands only on this Mac, or neither.
/// Settings ▸ AI ▸ Assistant holds the same choice.
struct WelcomeAssistantPage: View {
    let theme: WelcomeTheme
    @ObservedObject private var settings = AssistantSettings.shared
    @ObservedObject private var voice = VoiceSettings.shared
    private let hasVoice = VoiceInput.helper() != nil

    enum Mode: CaseIterable { case assistant, commands, off }

    private var mode: Mode { !settings.enabled ? .off : settings.commandsOnly ? .commands : .assistant }

    private func choose(_ m: Mode) {
        settings.enabled = m != .off
        if m != .off { settings.commandsOnly = m == .commands }
    }

    var body: some View {
        WelcomeLayout(theme: theme, title: "Meet Blip, your assistant",
                      subtitle: "Recommended by Hostwatch for the best experience, but not needed. Settings ▸ AI changes it any time.") {
            ZStack {
                Circle().fill(RadialGradient(colors: [theme.top.opacity(0.35), .clear], center: .center, startRadius: 0, endRadius: 85))
                    .frame(width: 170, height: 170)
                BlipView(mood: .happy, size: 124, lively: true)
            }
            .accessibilityHidden(true)
        } content: {
            HStack(alignment: .top, spacing: 10) {
                card(.assistant, "sparkles", .purple, "AI Assistant",
                     "Ask about this Mac in your words. It looks things up and opens pages. Questions go to the AI you choose.")
                card(.commands, "lock.laptopcomputer", .teal, "Commands Only",
                     "Open, filter and select by voice or typing. No AI, nothing leaves this Mac.")
                card(.off, "xmark.circle", .gray, "Off", "No assistant. Everything else works as before.")
            }
            if hasVoice, mode != .off {
                WelcomeGroup {
                    WelcomeGroupRow(symbol: "mic.fill", color: .pink, title: "Speak to it",
                                    text: "⌥⌘S. Your voice becomes text on this Mac, in a program with no network access.") {
                        Toggle("Speak to it", isOn: $voice.enabled).labelsHidden().toggleStyle(.switch)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private func card(_ m: Mode, _ symbol: String, _ color: Color, _ title: String, _ text: String) -> some View {
        let selected = mode == m
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button { choose(m) } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .top) {
                    WelcomeTile(symbol: symbol, color: color)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 17))
                        .foregroundStyle(selected ? AnyShapeStyle(color.gradient) : AnyShapeStyle(Color.primary.opacity(0.25)))
                }
                .padding(.bottom, 6)
                HStack(spacing: 6) {
                    Text(title).font(.headline)
                    if m == .assistant {
                        Text("Recommended").font(.caption2.weight(.semibold)).foregroundStyle(color)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(color.opacity(0.15), in: Capsule())
                    }
                }
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: 150, alignment: .topLeading)
            .background(selected ? AnyShapeStyle(color.opacity(0.12)) : AnyShapeStyle(.quaternary.opacity(0.5)), in: shape)
            .overlay(shape.strokeBorder(selected ? color.opacity(0.8) : .clear, lineWidth: 1.5))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
