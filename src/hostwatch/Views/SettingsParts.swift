import AppKit
import SwiftUI

// The pieces every Settings page is made of (DESIGN.md §11): the page's form, a short note with the rest behind ⓘ,
// the changed-from-default dot, the Danger Zone, the page's tile, where AI evidence goes, and the HUD's preview.

/// A Settings page's grouped form, scrolling under the page's header, on the window's backdrop.
struct Pane<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        SpotlightForm {
            Form { content }.formStyle(.grouped).labeledContentStyle(SettingsRow()).scrollContentBackground(.hidden)
        }
    }
}

/// A row's label and its control, both on the row's middle. macOS lines them up by text baseline, and a button reaches
/// lower than its text: every row with a button had its label riding high (Version, Start over).
struct SettingsRow: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: DS.Space.m) {
            VStack(alignment: .leading, spacing: 1) { configuration.label }
            Spacer(minLength: DS.Space.m)
            configuration.content.layoutPriority(1)            // a slider takes the room, not the gap
        }
    }
}

extension View {
    /// Radio buttons with the system's own layout: under `SettingsRow` each button became a row of its own, its label
    /// on the left and the button far right, all on one tall line.
    func radioChoices() -> some View { pickerStyle(.radioGroup).labeledContentStyle(.automatic) }
}

/// A field to type in on a Settings page: its name on the left, what you type on the right. It keeps the system's own
/// layout: under `SettingsRow` the field took the whole width, and its name was squeezed into a tall, empty row.
struct SettingsField: View {
    let title: String
    @Binding var text: String
    var prompt = ""
    /// A key or password: shown as dots.
    var secret = false
    /// An address or a name read letter by letter: monospaced, its title not.
    var data = false

    var body: some View {
        Group {
            if secret { SecureField(text: $text, prompt: Text(prompt)) { name } } else { TextField(text: $text, prompt: Text(prompt)) { name } }
        }
        .font(data ? .system(.body, design: .monospaced) : .body)
        .labeledContentStyle(.automatic)
    }

    private var name: some View { Text(title).font(.body) }
}

/// The line under a section: short, with the whole story behind an ⓘ when there is more.
struct Footnote: View {
    let text: String
    var more: String? = nil
    init(_ text: String, more: String? = nil) { self.text = text; self.more = more }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let more { InfoButton(text: more) }
        }
    }
}

/// ⓘ: the explanation in a popover, so the page stays calm.
struct InfoButton: View {
    let text: String
    @StateObject private var open = ExpandState()

    var body: some View {
        Button { open.open.toggle() } label: { Image(systemName: "info.circle") }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("More about this")
            .accessibilityLabel("More about this")
            .popover(isPresented: $open.open, arrowEdge: .bottom) {
                Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
                    .frame(width: 320, alignment: .leading).padding(DS.Space.l)
            }
    }
}

/// What erases: last on its page, in red, each action confirming what goes.
struct DangerZone<Content: View>: View {
    var footer: String
    @ViewBuilder var content: Content

    var body: some View {
        Section {
            content
        } header: {
            Label("Danger Zone", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
        } footer: {
            Footnote(footer)
        }
        .listRowBackground(Color.red.opacity(0.07))
    }
}

extension SettingsPage {
    /// The tile's colour, as System Settings colours its own. It names the page, never a state.
    var tint: Color {
        switch self {
        case .general: .gray
        case .notifications: .red
        case .hud: .indigo
        case .history: .cyan
        case .holding: .orange
        case .learning: .teal
        case .threats: .pink
        case .models: .purple
        case .assistant: .blue
        case .checks: .mint
        case .agents: .brown
        }
    }
}

/// A page's icon on a rounded tile with a soft light from above.
struct SettingsTile: View {
    let page: SettingsPage
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(LinearGradient(colors: [page.tint.opacity(0.85), page.tint], startPoint: .top, endPoint: .bottom))
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom), lineWidth: 0.5)
            }
            .overlay { Image(systemName: page.symbol).font(.system(size: size * 0.5, weight: .semibold)).foregroundStyle(.white) }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.18), radius: 1, y: 0.5)
            .accessibilityHidden(true)
    }
}

/// Where evidence goes when an AI looks at it: this Mac, the local model, the strong model. What leaves the Mac has
/// an orange edge and a globe.
struct AIFlowStrip: View {
    let nodes: [AIFlowNode]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DS.Space.s) { content }
            VStack(alignment: .leading, spacing: DS.Space.xs) { content }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var content: some View {
        ForEach(Array(nodes.enumerated()), id: \.offset) { i, node in
            if i > 0 { Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true) }
            HStack(spacing: 6) {
                Image(systemName: i == 0 ? "laptopcomputer" : node.leavesMac ? "globe" : "lock.fill")
                    .foregroundStyle(node.leavesMac ? DS.attention : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(node.title).font(.callout.weight(.medium)).lineLimit(1)
                    Text(node.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal, DS.Space.s).padding(.vertical, 6)
            .background(DS.insetFill, in: RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous))
            .overlay {
                if node.leavesMac {
                    RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).strokeBorder(DS.attention.opacity(0.7), lineWidth: 1)
                }
            }
            .fixedSize()
        }
    }
}

/// Settings ▸ HUD's preview: the HUD as you set it, over a desktop, with the latest rows. It reads them every two
/// seconds while it is on screen rather than at each batch.
/// The desktop a Settings preview draws over: a wallpaper-like gradient with a window on it, so glass has
/// something to bend.
struct PreviewWallpaper: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.17, green: 0.29, blue: 0.48), Color(red: 0.42, green: 0.24, blue: 0.48),
                                    Color(red: 0.76, green: 0.42, blue: 0.29)], startPoint: .topLeading, endPoint: .bottomTrailing)
            RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).fill(.white.opacity(0.16))
                .frame(width: 200, height: 110).padding(DS.Space.l)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct HUDPreview: View {
    @ObservedObject var model: HUDModel
    let signatures: SignatureStore

    var body: some View {
        let s = model.overlayScale
        ZStack(alignment: .topTrailing) {
            PreviewWallpaper()
            TimelineView(.periodic(from: .now, by: 2)) { _ in
                VStack(alignment: .leading, spacing: 4 * s) {
                    Text("Hostwatch").font(.system(size: 11 * s, weight: .semibold)).foregroundStyle(HUDInk.primary)
                    Rectangle().fill(HUDInk.hairline).frame(height: 0.5)
                    let items = model.overlayItems(rows: 4)
                    if items.isEmpty {
                        Text("New activity shows here").font(.system(size: 11 * s)).foregroundStyle(HUDInk.secondary)
                    }
                    VStack(alignment: .leading, spacing: rowGap(s)) {
                        ForEach(items) { item in
                            EventRow(event: item.event, status: signatures.status(for: item.event), s: s, count: item.count)
                        }
                    }
                    if model.overlayShowResources {
                        Text("CPU · memory · network · events per second")
                            .font(.system(size: 9.5 * s, design: .monospaced)).foregroundStyle(HUDInk.tertiary).lineLimit(1)
                    }
                }
                .padding(DS.Space.s * s)
                .frame(width: 280 * s, alignment: .leading)
                .modifier(HUDSurface(style: model.overlayBackground, tint: model.overlayOpacity, shape: RoundedRectangle(cornerRadius: 12, style: .continuous), asInactive: true))
                .padding(DS.Space.m)
                .opacity(model.overlayEnabled ? 1 : 0.55)
            }
            Text(model.overlayEnabled ? "Preview" : "Preview · the HUD is off")
                .font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.8))
                .padding(DS.Space.s)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .frame(height: 190)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.inset, style: .continuous))
        .animation(.snappy, value: model.overlayBackground)
        .animation(.snappy, value: model.overlayScale)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of the HUD")
    }
}
