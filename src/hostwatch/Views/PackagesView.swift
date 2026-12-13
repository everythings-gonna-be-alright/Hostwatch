import AppKit
import SwiftUI

/// Protection ▸ Packages: malicious packages in your projects' lockfiles, the lists they are checked against, and the
/// folders you added. source: docs/adr/0024-package-guard.md
struct PackagesPage: View {
    let packages: PackageGuard          // not observed: followed only on screen (`followsWhileShown`)
    @StateObject private var pulse = Pulse()

    var body: some View {
        let _ = pulse.beat
        return shownBody.followsWhileShown(pulse, [packages.objectWillChange])
    }

    @ViewBuilder private var shownBody: some View {
        VStack(alignment: .leading, spacing: 18) {
            AreaHero(symbol: "shippingbox.fill", title: "Packages", accent: AreaAccent.found,
                     state: AreaState(paused: false, off: !packages.enabled, enforces: packages.mode.enforces),
                     sentence: sentence, facts: facts) {
                AreaModePicker(title: "Packages", mode: ProtectionConfirm.mode("Packages", get: { packages.mode }, isOff: { $0 == .off },
                                                                               set: { packages.mode = $0 }), modes: ProtectionMode.allCases.map { ($0, $0.short) })
                    .help(packages.mode.packagesHelp)
                HeaderButton(title: "Check Now", symbol: "arrow.clockwise", busyTitle: "Checking…",
                             busy: !packages.busy.isEmpty,
                             help: "Check your projects against the lists again") { packages.scanNow() }
                    .disabled(!packages.enabled)
            } notice: {
                if !packages.busy.isEmpty {
                    Text(packages.busy + "…").font(.caption).foregroundStyle(.secondary)
                } else if !packages.lastError.isEmpty {
                    Label(packages.lastError, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary)
                }
            }
            if !packages.stops.isEmpty { stopped }
            findings
            if !packages.watches.isEmpty { watches }
            if !packages.quarantined.isEmpty { quarantine }
            containment
            lists
            folders
        }
    }

    private var sentence: String {
        guard packages.enabled else { return "Your projects aren't checked for malicious packages." }
        if packages.lists.isEmpty { return "Your projects are checked once the lists for their languages are downloaded." }
        if !packages.findings.isEmpty {
            return "Malicious packages are installed in your projects. Remove or upgrade them, then change any keys this Mac holds."
        }
        return packages.mode.enforces
            ? "No known malicious package in your projects. Listed packages are stopped and install scripts contained."
            : "No known malicious package in your projects. They are checked again when a lockfile changes or a list grows."
    }

    private var facts: [StatusFact] {
        let records = packages.lists.values.reduce(0) { $0 + $1.count }
        let updated = packages.lists.values.map(\.updated).max()
        return [
            StatusFact(symbol: "exclamationmark.octagon", title: "Found", value: "\(packages.findings.count)",
                       detail: packages.findings.isEmpty ? "None installed" : "In \(Set(packages.findings.map(\.project)).count) projects"),
            StatusFact(symbol: "folder", title: "Projects", value: "\(packages.projectCount)", detail: "Found by Spotlight and your folders"),
            StatusFact(symbol: "list.bullet.rectangle", title: "Known malicious", value: records.formatted(),
                       detail: updated.map { "Updated \($0.formatted(.relative(presentation: .named)))" } ?? "Not downloaded yet"),
        ]
    }

    // MARK: Found

    private var findings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Found").font(.headline)
            if packages.findings.isEmpty {
                Text("Nothing found. A package version on the list shows here, and as a story, as soon as it is in a lockfile.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(packages.findings) { f in row(f) }
        }
    }

    private func row(_ f: PackageFinding) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "shippingbox").foregroundStyle(.red).frame(width: 22)
                .accessibilityLabel("Malicious package")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(f.package.label).font(.body.monospaced()).fontWeight(.medium)
                    Text(f.package.ecosystem.title).font(.caption).foregroundStyle(.secondary)
                }
                Text("In \(f.project), found \(f.found.formatted(.relative(presentation: .named)))")
                    .font(.caption).foregroundStyle(.secondary)
                Text(f.lockfile).font(.caption.monospaced()).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).help(f.lockfile)
            }
            Spacer()
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: f.lockfile)]) }
                .controlSize(.small)
            if let url = f.advisory {
                Button("Advisory") { NSWorkspace.shared.open(url) }.controlSize(.small)
                    .help("What OSV.dev knows about \(f.malwareID)")
            }
            Button("Dismiss") { packages.dismiss(f) }.controlSize(.small)
                .help("Hide it. The same package in this lockfile isn't reported again.")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .cardSurface(14)
    }

    // MARK: Compromised versions of packages you use

    private var watches: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Compromised versions of packages you use").font(.headline)
            Text("A malicious release of a package your projects depend on. The versions you have aren't affected: don't "
                 + "update to the listed ones until a clean release is out.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(packages.watches) { w in watchRow(w) }
        }
    }

    private func watchRow(_ w: PackageWatch) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DS.attention).frame(width: 22)
                .accessibilityLabel("Compromised version published")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(w.name).font(.body.monospaced()).fontWeight(.medium)
                    Text(w.ecosystem.title).font(.caption).foregroundStyle(.secondary)
                }
                Text("Malicious: \(w.listed). You have \(w.installed.joined(separator: ", ")) in \(w.projects.joined(separator: ", ")).")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("Listed \(w.found.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.tertiary)
            }
            Spacer()
            if let url = w.advisory {
                Button("Advisory") { NSWorkspace.shared.open(url) }.controlSize(.small)
                    .help("What OSV.dev knows about \(w.malwareID)")
            }
            Button("Dismiss") { packages.dismissWatch(w) }.controlSize(.small)
                .help("Hide it. This listing isn't shown again.")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .cardSurface(14)
    }

    // MARK: Stopped and quarantined

    private var stopped: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Stopped and contained").font(.headline)
            ForEach(packages.stops.prefix(20)) { stop in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: stop.enforced == false ? "eye" : "hand.raised.fill")
                        .foregroundStyle(stop.enforced == false ? Color.secondary : Color.red).frame(width: 22)
                        .accessibilityLabel(stop.enforced == false ? "Recorded" : "Stopped")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(stop.sentence).fontWeight(.medium)
                        Text("\(stop.package.ecosystem.title), \(stop.date.formatted(.relative(presentation: .named)))")
                            .font(.caption).foregroundStyle(.secondary)
                        if !stop.args.isEmpty {
                            Text(stop.args).font(.caption.monospaced()).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle).help(stop.args)
                        }
                    }
                    Spacer()
                    if let url = stop.advisory {
                        Button("Advisory") { NSWorkspace.shared.open(url) }.controlSize(.small)
                    }
                    Button("Dismiss") { packages.dismissStop(stop) }.controlSize(.small)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .cardSurface(14)
            }
        }
    }

    private var quarantine: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Quarantined").font(.headline)
            Text("Strict moved these out of your projects. Restore one only if the advisory was withdrawn.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(packages.quarantined) { q in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "archivebox.fill").foregroundStyle(.secondary).frame(width: 22)
                        .accessibilityLabel("Quarantined")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(q.package.label).font(.body.monospaced()).fontWeight(.medium)
                        Text(q.original).font(.caption.monospaced()).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle).help(q.original)
                    }
                    Spacer()
                    Button("Restore") { packages.restore(q) }.controlSize(.small)
                        .help("Put it back in \(PackageScan.projectName(q.original))")
                    Button("Delete") { packages.deleteQuarantined(q) }.controlSize(.small)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .cardSurface(14)
            }
        }
    }

    // MARK: Containment and name checks

    private var containment: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Install scripts").font(.headline)
            Text(packages.mode == .off ? "Off."
                 : packages.mode == .watch ? "Recorded. What Ask would stop is listed above, and nothing is stopped."
                 : "Contained. A package's install scripts, and what npx, uvx or pnpm dlx runs, can't read your keys, "
                    + "tokens or browser passwords, change login items or shell startup files, or start AI assistants "
                    + "and secret scanners. With the firewall on, they reach only the package registries.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text("Names").font(.headline).padding(.top, 4)
            Text("An install whose name is one letter off a well-known package, or off one your projects use, is a story. "
                 + "Claude Code is asked first. Strict refuses it.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: Binding { packages.ageCheck } set: { packages.ageCheck = $0 }) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Check how new a package is")
                    Text("Asks the public registry when a package installed by name was first published. Only the name "
                         + "is sent. Scoped npm names are never sent. A package less than a week old is a story, and "
                         + "Claude Code is asked first.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch).controlSize(.small).disabled(!packages.enabled)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(14)
    }

    // MARK: Lists and folders

    private var lists: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Lists").font(.headline)
            Text("From OSV.dev, fed by the OpenSSF malicious-packages project. A list is downloaded only for the languages "
                 + "your projects use, then updated daily with what changed. Nothing about your projects leaves this Mac.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(PackageEcosystem.allCases, id: \.self) { eco in
                if let s = packages.lists[eco.osv] {
                    HStack {
                        Text(eco.title)
                        Spacer()
                        Text("\(s.count.formatted()) packages").monospacedDigit().foregroundStyle(.secondary)
                        Text(s.updated.formatted(.relative(presentation: .named))).foregroundStyle(.secondary)
                            .frame(minWidth: 90, alignment: .trailing)
                    }
                    .font(.callout)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(14)
    }

    private var folders: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Your folders").font(.headline)
                Spacer()
                Button { addFolder() } label: { Label("Add Folder…", systemImage: "plus") }
                    .buttonStyle(.glass).controlSize(.small)
            }
            Text("Spotlight finds most projects. Add folders it doesn't index, such as an external disk.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(packages.folders, id: \.self) { path in
                HStack {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 18, height: 18)
                    Text(path).lineLimit(1).truncationMode(.middle).help(path)
                    Spacer()
                    Button { packages.removeFolder(path) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).help("Stop checking \((path as NSString).lastPathComponent)")
                        .accessibilityLabel("Remove \((path as NSString).lastPathComponent)")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(14)
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Check"
        panel.message = "Choose folders with projects to check"
        if panel.runModal() == .OK { for url in panel.urls { packages.addFolder(url.path) } }
    }
}

/// The Packages row of the Protection sidebar, with a badge while something is found.
struct PackagesSidebarRow: View {
    @ObservedObject var packages: PackageGuard

    var body: some View {
        Label("Packages", systemImage: "shippingbox").badge(packages.findings.count).tag(RulesSegment.packages)
    }
}

struct PackagesRailButton: View {
    @ObservedObject var packages: PackageGuard
    let page: RulesSegment
    let open: (RulesSegment) -> Void

    var body: some View {
        RailButton(symbol: "shippingbox", title: "Packages", badge: packages.findings.count, selected: page == .packages) {
            open(.packages)
        }
    }
}

extension ProtectionMode {
    /// What each mode does on the Packages page.
    var packagesHelp: String {
        switch self {
        case .off: "Off: projects aren't checked"
        case .watch: "Watch: find malicious packages in your projects, stop nothing"
        case .ask: "Ask: also stop installing a listed package and its install scripts"
        case .strict: "Strict: also move a listed package that arrived anyway to quarantine"
        }
    }
}
