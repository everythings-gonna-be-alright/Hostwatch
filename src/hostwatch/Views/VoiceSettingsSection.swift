import SwiftUI

/// Settings ▸ AI ▸ Voice: on or off, the languages to listen for, and whether a pause sends.
struct VoiceSettingsSection: View {
    @ObservedObject private var voice = VoiceSettings.shared
    @ObservedObject private var assistant = AssistantSettings.shared
    private let hasHelper = VoiceInput.helper() != nil

    var body: some View {
        if assistant.enabled, hasHelper {
            Section {
                Toggle("Speak to the assistant", isOn: $voice.enabled)
                if voice.enabled {
                    LabeledContent("Languages") {
                        HStack(spacing: DS.Space.m) {
                            ForEach(VoiceLanguage.allCases) { language in
                                let on = voice.listens(for: language)
                                Toggle(language.title, isOn: Binding(get: { on }, set: { voice.set(language, $0) }))
                                    .toggleStyle(.checkbox)
                                    .disabled(on && voice.languages.count == 1)
                            }
                        }
                    }
                    Toggle("Send after a pause", isOn: $voice.sendAfterPause)
                    Picker("Pause", selection: $voice.pause) {
                        ForEach(VoiceSettings.pauses, id: \.self) { Text(Self.seconds($0)).tag($0) }
                    }
                    .disabled(!voice.sendAfterPause)
                }
            } header: {
                Text("Voice")
            } footer: {
                Footnote("Your voice never leaves this Mac. A speech model built into Hostwatch Voice turns it into text here, with "
                         + "no network access, so no cloud provider hears it. Only the text goes to whoever answers.",
                         more: "Speak with the microphone beside the question or ⌥⌘S. It listens only for the languages you pick. "
                         + "With Send after a pause off, it listens until you press the microphone again, and you send the words "
                         + "yourself. Off takes the microphone out of the app.")
            }
        }
    }

    static func seconds(_ s: Double) -> String { s.formatted(.number.precision(.fractionLength(0...1))) + " s" }
}
