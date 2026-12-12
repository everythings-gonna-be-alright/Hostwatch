import SwiftUI

/// The column beside the full-window chat: all the assistant can do, in groups, each with an example to press.
/// Commands only: what needs an AI stays listed, dimmed, so you know what turning it on adds.
struct AssistantAbilitiesView: View {
    static let width: CGFloat = 320
    @ObservedObject var assistant: Assistant
    @ObservedObject var settings: AssistantSettings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("What It Can Do").font(.title3.weight(.semibold))
                        Spacer()
                        // The column's own switch, as a sidebar has: the chat's header keeps only what moves or closes it.
                        Button { settings.abilities = false } label: { Image(systemName: "sidebar.trailing") }
                            .buttonStyle(.borderless)
                            .help("Hide what it can do")
                            .accessibilityLabel("Hide what it can do")
                    }
                    Text("Press an example to try it, or say it in your words.").font(.callout).foregroundStyle(.secondary)
                }
                ForEach(AssistantAbilities.groups) { group in
                    let off = settings.commandsOnly && group.items.allSatisfy(\.needsAI)
                    VStack(alignment: .leading, spacing: DS.Space.s) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(group.title).font(.headline)
                            Text(off ? "Needs the AI assistant. Settings ▸ Assistant and Voice turns it on." : group.caption)
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        VStack(spacing: 0) {
                            ForEach(group.items) { item in
                                AbilityRow(item: item, tint: tint(group)) { assistant.send(item.example) }
                                if item.id != group.items.last?.id { Divider().padding(.leading, 44) }
                            }
                        }
                        .cardSurface()
                        .disabled(off || assistant.working)
                        .opacity(off ? 0.5 : 1)
                    }
                }
            }
            .padding(DS.Space.l)
        }
        .frame(width: Self.width)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What the assistant can do")
    }

    private func tint(_ group: AssistantAbilityGroup) -> Color {
        group.items.first?.needsAI == false ? .teal : group.items.first?.tool == AssistantTools.highlight ? .indigo : .purple
    }
}

private struct AbilityRow: View {
    let item: AssistantAbility
    let tint: Color
    let run: () -> Void

    var body: some View {
        Button(action: run) {
            HStack(alignment: .top, spacing: DS.Space.m) {
                SymbolTile(symbol: item.symbol, color: tint, size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.callout.weight(.medium))
                    Text(item.text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Text(item.example).font(.caption).lineLimit(1)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(tint.opacity(0.14), in: Capsule())
                        .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(item.needsAI ? "Asks the assistant: “\(item.example)”" : "A UI command, done at once: “\(item.example)”")
        .accessibilityLabel("\(item.title). \(item.text)")
        .accessibilityHint("Tries “\(item.example)”")
    }
}
