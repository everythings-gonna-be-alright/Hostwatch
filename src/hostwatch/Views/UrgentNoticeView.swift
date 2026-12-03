import AppKit
import SwiftUI

/// An urgent notice from Hostwatch's developer (ADR 0027), in the update window's style. The words are shown verbatim:
/// no Markdown, no links, nothing to click but the two buttons.
struct UrgentNoticeView: View {
    let notice: UrgentNotice
    let later: () -> Void
    let read: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(RadialGradient(colors: [Color.orange.opacity(0.35), .clear], center: .center,
                                             startRadius: 0, endRadius: 70))
                    .frame(width: 140, height: 140)
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 54)).symbolRenderingMode(.palette).foregroundStyle(.white, .orange)
            }
            .frame(height: 100)
            .accessibilityHidden(true)
            Text("Important Notice from Hostwatch").font(.callout).foregroundStyle(.secondary).padding(.top, 4)
            Text(verbatim: notice.title)
                .font(.system(size: 22, weight: .bold)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled).padding(.top, 6)
            if !notice.body.isEmpty {
                ScrollView {
                    Text(verbatim: notice.body)
                        .foregroundStyle(.secondary).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(18)
                }
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.top, 18)
            } else {
                Spacer(minLength: 0)
            }
            Text("From Hostwatch's developer, checked by its signature. Shown as plain text, it can't open links or run anything.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 12)
            HStack {
                Spacer()
                Button("Remind Me Later", action: later).buttonStyle(.glass).keyboardShortcut(.cancelAction)
                Button("I've Read It", action: read)
                    .buttonStyle(.glassProminent).tint(.orange).keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .padding(.top, 16)
        }
        .padding(.horizontal, 32)
        .padding(.top, 36)
        .padding(.bottom, 22)
        .frame(width: 520, height: notice.body.isEmpty ? 360 : 520)
        .background {
            LinearGradient(colors: [Color.orange.opacity(0.14), Color.orange.opacity(0.03), .clear],
                           startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.6))
                .ignoresSafeArea()
        }
    }
}

/// The notice window: opens at once over other apps, one at a time (a newer notice replaces the one on screen).
@MainActor
enum UrgentNoticeWindow {
    private static var window: NSWindow?

    static func show(_ notice: UrgentNotice, read: @escaping (UrgentNotice) -> Void) {
        window?.close()
        let height: CGFloat = notice.body.isEmpty ? 360 : 520
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: height),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.level = .floating                              // urgent: above other apps until answered
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.title = "Important Notice from Hostwatch"
        let close: () -> Void = { [weak window] in window?.close() }
        window.contentView = NSHostingView(rootView: UrgentNoticeView(notice: notice, later: close,
                                                                      read: { read(notice); close() }).hostwatchStyle())
        window.center()
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak window] _ in
            MainActor.assumeIsolated { if Self.window === window { Self.window = nil } }   // not a newer one
        }
        Self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }
}
