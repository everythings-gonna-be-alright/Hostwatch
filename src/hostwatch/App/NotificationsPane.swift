import SwiftUI

/// Every macOS notification, each with its switch, and one switch for all of them.
struct NotificationsPane: View {
    @ObservedObject var alerts: CriticalAlerts
    @AppStorage(AlertSound.key) private var sounds = true

    private func isOn(_ kind: NotificationKind) -> Binding<Bool> {
        Binding(get: { alerts.choices.on.contains(kind) },
                set: { if $0 { alerts.choices.on.insert(kind) } else { alerts.choices.on.remove(kind) } })
    }

    var body: some View {
        Pane {
            Section {
                Toggle("Allow notifications", isOn: $alerts.choices.allowed).spotlight(.notifications).changedMark("notifications.allowed")
                if alerts.refusedByMacOS {
                    LabeledContent {
                        Button("Open System Settings…") { CriticalAlerts.openSystemSettings() }
                    } label: {
                        Label("macOS blocks Hostwatch's notifications", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
            } footer: {
                Footnote("Off, nothing below notifies you. Stories, the menu bar's red dot and everything Hostwatch records stay "
                         + "the same.")
            }
            Section {
                ForEach(NotificationKind.allCases) { kind in
                    Toggle(isOn: isOn(kind)) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.title)
                                Text(kind.detail).font(.callout).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        } icon: {
                            Image(systemName: kind.symbol).foregroundStyle(.secondary)
                        }
                    }
                    .changedMark("notifications.\(kind.key)")
                }
                .disabled(!alerts.choices.allowed)
            } header: {
                Text("Notify me about")
            }
            Section {
                Toggle("Play Hostwatch's own sounds", isOn: $sounds).changedMark("notifications.sounds")
            } header: {
                Text("Sounds")
            } footer: {
                Footnote("For a new story and for a question that waits for your answer. Questions always show. Urgent security "
                         + "notices are in General, and the AI's notices in Checks and Suggestions.")
            }
        }
        .onAppear { alerts.checkPermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            alerts.checkPermission()                  // back from System Settings
        }
    }
}
