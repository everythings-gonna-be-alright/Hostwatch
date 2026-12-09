import AppKit
import SwiftUI

/// What is being typed in Project Limits (no @State macro with the command line tools).
@MainActor
private final class LimitDrafts: ObservableObject {
    @Published var blocked = ""
    @Published var only = ""
    @Published var refused: String?
}

/// Project Limits: what coding agents working in one project may not open, and where they may connect.
struct AgentLimitsView: View {
    let project: String
    @ObservedObject var store: AgentLimitsStore
    @ObservedObject var sessions: AgentSessions
    @ObservedObject var claudeGuard: ClaudeGuard
    @ObservedObject var firewall: FirewallMonitor
    @StateObject private var drafts = LimitDrafts()

    private var limits: AgentLimits { store.limits(project: project) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                header
                places
                sites
                held
                fine
            }
            .padding(DS.Space.xl)
        }
        .background(PageBackdrop(accent: DS.attention))
    }

    private var header: some View {
        HStack(alignment: .center, spacing: DS.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(limits.name).font(.title2.weight(.semibold)).lineLimit(1)
                Text(AgentActivity.shortPath(project)).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                Text("For every coding agent that works in this folder or one of its worktrees, and everything it starts. Your own "
                     + "commands are not affected.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: DS.Space.m)
            Toggle("Limits on", isOn: Binding(get: { limits.on }, set: { on in store.edit(project) { $0.on = on } }))
                .labelsHidden().toggleStyle(.switch)
                .disabled(limits.isEmpty)
                .help(limits.on ? "Turn this project's limits off, and keep the list" : "Turn this project's limits on")
        }
    }

    // MARK: Places

    private var places: some View {
        GlassSection(symbol: "folder.fill", tint: .orange, title: "May Not Open", subtitle: "Places and files") {
            if limits.places.isEmpty {
                Text("Nothing yet. Agents here open whatever you can open.").font(.callout).foregroundStyle(.secondary)
            } else {
                InsetPanel {
                    VStack(spacing: 0) {
                        ForEach(Array(limits.places.enumerated()), id: \.element.id) { i, p in
                            if i > 0 { Divider() }
                            placeRow(p)
                        }
                    }
                }
            }
            if let why = drafts.refused { Label(why, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(DS.attention) }
            Menu {
                ForEach(AgentLimits.groups) { g in
                    Button(g.title, systemImage: g.symbol) { drafts.refused = nil; store.blockPlace(AppPlace.group(g.id), in: project) }
                        .disabled(limits.places.contains { $0.place == AppPlace.group(g.id) })
                }
                Divider()
                Button("Folder or File…", action: chooseFolder)
            } label: { Label("Add Place", systemImage: "plus") }
                .menuStyle(.button).buttonStyle(.glass).controlSize(.small).fixedSize()
        }
    }

    private func placeRow(_ p: AppPlace) -> some View {
        HStack(spacing: DS.Space.s) {
            if let g = p.group {
                Image(systemName: g.symbol).foregroundStyle(.secondary).frame(width: 18)
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: p.place)).resizable().frame(width: 18, height: 18)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(p.title).font(.callout)
                // Not a detail: a limit on SSH keys means no git push over ssh.
                Text(p.group.map { ($0.writesOnly ? "Changes only. " : "") + "Also stops \($0.expected) when an agent runs them" }
                     ?? AgentActivity.shortPath(p.place) + (p.isFolder ? " and everything inside" : ""))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: DS.Space.s)
            remove(p.title) { store.edit(project) { $0.places.removeAll { $0.id == p.id } } }
        }
        .padding(.vertical, 6)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.showsHiddenFiles = true
        panel.prompt = "Block"
        panel.message = "Choose folders or files that agents in \(limits.name) may not open"
        guard panel.runModal() == .OK else { return }
        drafts.refused = nil
        for url in panel.urls {
            let path = url.standardizedFileURL.resolvingSymlinksInPath().path
            if let why = AgentLimitPolicy.refusal(adding: path, project: project) { drafts.refused = why; continue }
            store.blockPlace(path, isFolder: url.hasDirectoryPath, in: project)
        }
    }

    // MARK: Sites

    private var sites: some View {
        GlassSection(symbol: "network", tint: .blue, title: "May Not Reach", subtitle: "Domains with their subdomains, or addresses") {
            if !limits.blockedSites.isEmpty {
                siteList(limits.blockedSites) { site in store.edit(project) { $0.blockedSites.removeAll { $0 == site } } }
            }
            adder($drafts.blocked, prompt: "Block example.com") { store.blockSite($0, in: project) }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Only these sites").font(.callout.weight(.medium))
                    Text("Everything else is blocked, but your local network and the agent's own connections to its AI service.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: DS.Space.m)
                Toggle("Only these sites", isOn: Binding(get: { limits.onlySites }, set: { on in store.edit(project) { $0.onlySites = on; $0.on = true } }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            if limits.onlySites {
                if limits.sites.isEmpty {
                    Text("None yet, so commands can reach nothing on the internet. Package managers and git need theirs, such as "
                         + "registry.npmjs.org and github.com.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    siteList(limits.sites) { site in store.edit(project) { $0.sites.removeAll { $0 == site } } }
                }
                adder($drafts.only, prompt: "Allow example.com") { site in
                    store.edit(project) { l in if !l.sites.contains(site) { l.sites.append(site) } }
                }
            }
        }
    }

    private func siteList(_ list: [String], remove drop: @escaping (String) -> Void) -> some View {
        InsetPanel {
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element) { i, site in
                    if i > 0 { Divider() }
                    HStack {
                        Text(site).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                        Spacer(minLength: DS.Space.s)
                        remove(site) { drop(site) }
                    }
                    .padding(.vertical, 5)
                }
            }
        }
    }

    private func adder(_ text: Binding<String>, prompt: String, add: @escaping (String) -> Void) -> some View {
        let problem = text.wrappedValue.isEmpty ? nil : Destinations.refusal(text.wrappedValue)
        let submit = {
            let site = text.wrappedValue.trimmingCharacters(in: .whitespaces).lowercased()
            guard Destinations.refusal(site) == nil else { return }
            add(site)
            text.wrappedValue = ""
        }
        return VStack(alignment: .leading, spacing: DS.Space.xs) {
            HStack {
                TextField(prompt, text: text).textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced)).onSubmit(submit)
                Button("Add", action: submit).buttonStyle(.glass).controlSize(.small).disabled(text.wrappedValue.isEmpty || problem != nil)
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(DS.attention) }
        }
    }

    private func remove(_ what: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
            .help("Remove \(what)").accessibilityLabel("Remove \(what)")
    }

    // MARK: How it holds

    /// Says which stops come before and which right after: a limit is not a wall without them.
    private var held: some View {
        let hook = claudeGuard.status == .active
        let relay = (firewall.mode == .ask || firewall.mode == .strict) && firewall.fallback == nil
        return GlassSection(symbol: "hand.raised.fill", tint: .green, title: "How Limits Hold") {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                fact(hook, hook ? "Claude Code's tool calls are refused before they run."
                     : "Claude Code's tool calls aren't checked first. Turn on the Claude Code guard in Settings to refuse them before they run.")
                fact(relay, relay ? "Connections are refused before they open."
                     : "A command is stopped right after it connects. With the Network Firewall in Ask or Strict, the connection never opens.")
                Text("What gets past those is stopped a few milliseconds late: a command that opened a blocked file may have read it. An agent "
                     + "that opens one by itself is paused. While protection is paused, limits are too.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func fact(_ on: Bool, _ words: String) -> some View {
        Label {
            Text(words).font(.callout).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: on ? "checkmark.circle.fill" : "circle.dashed").foregroundStyle(on ? Color.green : Color.secondary)
        }
    }

    // MARK: Fine

    @ViewBuilder private var fine: some View {
        let n = sessions.fine.count(project)
        if n > 0 {
            HStack {
                Text("You called \(n) thing\(n == 1 ? "" : "s") fine in this project. \(n == 1 ? "It stays" : "They stay") out of Needs a Look.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: DS.Space.m)
                Button("Show Them Again") { sessions.forgetFine(project: project) }.buttonStyle(.glass).controlSize(.small)
                    .help("They are listed again the next time they happen")
            }
            .padding(.horizontal, DS.Space.hero)
        }
    }
}
