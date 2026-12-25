import AppKit
import SwiftUI

/// The Full Disk Access setup window: why Hostwatch needs it and what macOS will warn about, then each press in System
/// Settings with where and why, and it notices the access by itself.
@MainActor
final class FullDiskAccessSetup: ObservableObject {
    @Published private(set) var granted = Collector.appearsToHaveFullDiskAccess
    enum Page { case why, guide, ready }
    /// `why` first, `guide` while you are in System Settings, `ready` once access is on.
    @Published private(set) var page = Page.why { didSet { if page != oldValue { turned(page) } } }
    /// The window follows the page: its size, its place, and whether it floats.
    var turned: (Page) -> Void = { _ in }
    /// macOS 27.3 and later: Hostwatch isn't in the list until you add it.
    let mustAdd: Bool
    @Published private(set) var names = FullDiskAccessGuide.Names()
    /// The collector already failed for lack of access (vs. asking before the first start).
    let afterFailure: Bool
    private var timer: Timer?

    /// `previewGranted`: fixed state for rendering previews (no polling).
    init(afterFailure: Bool, previewGranted: Bool? = nil, mustAdd: Bool = FullDiskAccessGuide.mustAdd()) {
        self.afterFailure = afterFailure
        self.mustAdd = mustAdd
        page = granted ? .ready : .why
        if let previewGranted { granted = previewGranted; page = previewGranted ? .ready : .why; return }
        #if DEMO
        // HOSTWATCH_DEMO_PAGE=opened: as after Open System Settings, for screenshots.
        if ProcessInfo.processInfo.environment["HOSTWATCH_DEMO_PAGE"] == "opened" { page = .guide }
        #endif
        if mustAdd {
            Task { [weak self] in
                let names = await Task.detached(priority: .userInitiated) { FullDiskAccessGuide.Names.onThisMac() }.value
                self?.names = names
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = Collector.appearsToHaveFullDiskAccess
                guard now != self.granted else { return }
                self.granted = now
                // Taken back while the window is open: the first page says why it is needed.
                self.page = now ? .ready : .why
            }
        }
    }

    /// A fixed page, for tests of the layout.
    func preview(_ page: Page, _ names: FullDiskAccessGuide.Names = .init()) { (self.names, self.page) = (names, page) }

    func stop() { timer?.invalidate(); timer = nil }

    func openSettings() {
        Collector.openFullDiskAccessSettings()
        page = .guide
    }

    func back() { page = .why }

    var steps: [FullDiskAccessGuide.Step] {
        FullDiskAccessGuide.steps(names, mustAdd: mustAdd, folder: FullDiskAccessGuide.folder(of: Bundle.main.bundlePath))
    }

    /// A build signed ad-hoc (built here) gets a new identity each time: its old list entry stops working.
    let isLocalBuild = FullDiskAccessSetup.signedAdHoc()

    /// Asked of the running program itself. The signing cache may not know it yet on a first launch, and guessing
    /// told people with a signed release that they had built it.
    private static func signedAdHoc() -> Bool {
        var me: SecCode?, file: SecStaticCode?, info: CFDictionary?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &file) == errSecSuccess, let file,
              SecCodeCopySigningInformation(file, [], &info) == errSecSuccess,
              let flags = (info as? [String: Any])?[kSecCodeInfoFlags as String] as? UInt32 else { return false }
        return flags & 0x2 != 0                                                          // kSecCodeSignatureAdhoc
    }

    /// macOS sometimes applies the grant only to a fresh process.
    func relaunch() {
        let path = Bundle.main.bundlePath
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", "sleep 1; /usr/bin/open -n \(ResetPlan.quote(path))"]
        try? helper.run()
        NSApp.terminate(nil)
    }
}

/// Two pages on one soft field of colour. The first says why, calmly and large. The guide is narrow, to stand beside
/// System Settings: a row for each press, the control drawn as it looks there. The one blue button is the way on.
struct FullDiskAccessView: View {
    @ObservedObject var setup: FullDiskAccessSetup
    let start: () -> Void
    let close: () -> Void
    var startAnyway: (() -> Void)?

    /// `mustAdd`: five steps, else two.
    static func size(_ page: FullDiskAccessSetup.Page, mustAdd: Bool) -> CGSize {
        page == .guide ? CGSize(width: 490, height: mustAdd ? 690 : 440) : CGSize(width: 620, height: 630)
    }

    /// The view in its window. The window sets the size, a page at a time. The pages leave the traffic lights their
    /// room themselves: the title bar's own on top of it pushed the buttons out.
    static func host(_ view: FullDiskAccessView) -> NSHostingView<some View> {
        let host = NSHostingView(rootView: view.hostwatchStyle())
        host.sizingOptions = []
        host.safeAreaRegions = []
        return host
    }

    /// Its window: the page runs under a clear title bar.
    static func window(size: CGSize, content: NSView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.title = "Full Disk Access"
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.hidesOnDeactivate = false
        window.contentView = content
        return window
    }

    private var accent: Color { setup.granted ? .teal : .blue }

    var body: some View {
        let size = Self.size(setup.page, mustAdd: setup.mustAdd)
        content
            .frame(width: size.width, height: size.height)
            .background { field }
    }

    /// As tall as it needs, for the test that it fits.
    @ViewBuilder var content: some View {
        if setup.page == .guide { guide } else { why }
    }

    /// Two soft pools of colour the glass refracts, fading into the window.
    private var field: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(colors: [accent.opacity(0.28), .clear], center: UnitPoint(x: 0.5, y: 0.12), startRadius: 0, endRadius: 300)
            RadialGradient(colors: [Color.cyan.opacity(0.14), .clear], center: UnitPoint(x: 0.1, y: 0.75), startRadius: 0, endRadius: 260)
            RadialGradient(colors: [Color.indigo.opacity(0.14), .clear], center: UnitPoint(x: 0.95, y: 0.7), startRadius: 0, endRadius: 260)
        }
        .ignoresSafeArea()
    }

    // MARK: Why

    private var why: some View {
        VStack(spacing: 0) {
            VStack(spacing: DS.Space.xl) {
                header
                VStack(spacing: DS.Space.m) {
                    Text("With Full Disk Access, Hostwatch sees").font(.callout).foregroundStyle(.secondary)
                    HStack(alignment: .top, spacing: DS.Space.m) {
                        ReasonCard(symbol: "terminal", title: "Programs", text: "Every program that starts, and who started it.")
                        ReasonCard(symbol: "key", title: "Password thieves", text: "An unknown program going after your saved passwords.")
                        ReasonCard(symbol: "arrow.clockwise", title: "Startup items", text: "Programs that set themselves to start on their own.")
                    }
                    .fixedSize(horizontal: false, vertical: true)   // as tall as the tallest card, no taller
                }
                if !setup.granted { warning }
            }
            .padding(.horizontal, 36)
            .padding(.top, 40)
            Spacer(minLength: DS.Space.l)
            HStack(spacing: DS.Space.s) {
                if let startAnyway, !setup.granted {
                    Button("Start Without Access", action: startAnyway).buttonStyle(.glass)
                        .help("Network activity still works. Programs and files stay invisible")
                }
                Spacer()
                Button(setup.granted ? "Later" : "Not Now", action: close).buttonStyle(.glass).keyboardShortcut(.cancelAction)
                Button(setup.granted ? "Start Watching" : "Open System Settings") { setup.granted ? start() : setup.openSettings() }
                    .buttonStyle(.glassProminent).tint(accent).keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .padding(.horizontal, 24).padding(.bottom, 22)
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            appIcon(84, badge: setup.granted ? "checkmark" : "lock.fill")
            Text(setup.granted ? "Hostwatch is ready" : setup.afterFailure ? "Hostwatch can't see activity yet" : "Let Hostwatch watch over your Mac")
                .font(.largeTitle.weight(.bold))
                .padding(.top, DS.Space.l)
            Text(setup.granted ? "Full Disk Access is on. Start watching whenever you're ready."
                 : "macOS shows what programs do only to apps with Full Disk Access.")
                .font(.title3).foregroundStyle(.secondary)
                .padding(.top, DS.Space.xs)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Said before macOS says it: its words are stern, and right about what the access allows.
    private var warning: some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            Image(systemName: "exclamationmark.shield").font(.title2).foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("macOS will warn you").font(.headline)
                Text("This access would let an app read and change all your data. Hostwatch uses it to see which program opens what, not to read your documents. You can take it back at any time.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DS.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(DS.Radius.card)
        .accessibilityElement(children: .combine)
    }

    private func appIcon(_ size: CGFloat, badge: String?) -> some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)).resizable().frame(width: size, height: size)
            .cornerMark(.bottomTrailing) {
                if let badge {
                    Image(systemName: badge).font(.callout.weight(.bold)).foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(setup.granted ? Color.green : Color.blue, in: Circle())
                }
            }
            .accessibilityHidden(true)
    }

    // MARK: Guide

    private var guide: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            HStack(spacing: DS.Space.m) {
                appIcon(44, badge: nil)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Turn on Full Disk Access").font(.title2.weight(.semibold))
                    Text("Do this in System Settings. The steps stay in view.").font(.callout).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            VStack(alignment: .leading, spacing: 0) {
                let steps = setup.steps
                ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                    AccessStepRow(number: i + 1, step: step)
                    if i < steps.count - 1 { Divider().padding(.leading, DS.Space.m * 2 + AccessStepRow.mark) }
                }
            }
            .cardSurface(DS.Radius.card)
            VStack(alignment: .leading, spacing: DS.Space.s) {
                HStack(spacing: DS.Space.s) {
                    ProgressView().controlSize(.small)
                    Text("Waiting for access. This window notices it by itself.")
                }
                .accessibilityElement(children: .combine)
                Text(FullDiskAccessGuide.ifAskedToQuit(setup.names, mustAdd: setup.mustAdd))
                if setup.isLocalBuild { Text("Built Hostwatch yourself? Remove the old entry first: each build is a new app to macOS.") }
            }
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: DS.Space.s) {
                Button("Back") { setup.back() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Quit & Reopen") { setup.relaunch() }.help("macOS sometimes applies the access only after Hostwatch reopens")
                Button("System Settings") { setup.openSettings() }.help("Opens Privacy & Security again")
            }
            .buttonStyle(.glass).controlSize(.large)
        }
        .padding(.horizontal, DS.Space.xl).padding(.top, 32).padding(.bottom, DS.Space.l)
    }
}

/// One press: its number, the control as System Settings draws it, where it is, and why.
private struct AccessStepRow: View {
    static let mark: CGFloat = 22
    let number: Int
    let step: FullDiskAccessGuide.Step

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            Text("\(number)").font(.callout.weight(.bold)).monospacedDigit()
                .frame(width: Self.mark, height: Self.mark)
                .background(Color.primary.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                HStack(spacing: DS.Space.s) {
                    Text(step.verb).fontWeight(.medium)
                    control
                }
                .frame(minHeight: Self.mark)
                Text(step.place).font(.callout)
                Text(step.why).font(.caption).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(number). \(step.title). \(step.place) \(step.why)")
    }

    /// A picture of it, not a button: square-cornered and still, unlike Hostwatch's own capsules.
    private var control: some View {
        HStack(spacing: DS.Space.xs) {
            switch step.control {
            case .row(let name):
                Image(systemName: "internaldrive").foregroundStyle(.secondary)
                Text(name)
                Image(systemName: "chevron.right").font(DS.Face.mark).foregroundStyle(.secondary)
            case .add: Image(systemName: "plus").frame(height: 14)
            case .button(let name): Text(name)
            case .toggle(let name):
                Text(name)
                Image(systemName: "switch.2").foregroundStyle(.secondary)
            }
        }
        .font(.callout.weight(.semibold))
        // A short name never breaks ("O" over "K"), a long one may take a second line.
        .fixedSize(horizontal: step.title.count < 40, vertical: true)
        .padding(.horizontal, DS.Space.s).padding(.vertical, 3)
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(0.25)))
    }
}

/// One thing the access lets Hostwatch see: a symbol in the text colour, a name and one line.
private struct ReasonCard: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs + 2) {
            Image(systemName: symbol).font(.title2.weight(.medium)).frame(height: 26).accessibilityHidden(true)
            Text(title).font(.headline)
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(DS.Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cardSurface(DS.Radius.card)
        .accessibilityElement(children: .combine)
    }
}
