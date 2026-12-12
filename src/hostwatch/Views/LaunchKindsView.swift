import SwiftUI

/// Protection ▸ Launches ▸ Kinds: what Ask does with each kind of new launch (ADR 0043).
struct LaunchKindsView: View {
    @ObservedObject var protection: ProtectionMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text("New Launches by Kind").font(.headline)
                Text("For a launch nothing decided yet. Your patterns, threat lists and high-risk launches come first.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: DS.Space.s) {
                Button("Ask Less") { protection.launchKinds.askLess() }
                    .help("Allow apps from identified developers, Apple's tools, package-manager tools, scripts in your folders and what your builds make")
                Button("Ask About All") { protection.launchKinds.askAll() }
                Spacer()
            }
            .controlSize(.small)
            section("Usually yours", LaunchKind.allCases.filter { $0.mayAllow && $0 != .other })
            section("Worth a question", LaunchKind.allCases.filter { !$0.mayAllow })
            section("The rest", [.other])
            Label("Threat lists, patterns you blocked and unsigned code from temp or Downloads are always stopped.",
                  systemImage: "lock.fill")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Space.l)
        .frame(width: 520)
    }

    private func section(_ title: String, _ kinds: [LaunchKind]) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            InsetPanel {
                VStack(spacing: 0) {
                    ForEach(Array(kinds.enumerated()), id: \.element) { i, kind in
                        if i > 0 { Divider() }
                        row(kind)
                    }
                }
            }
        }
    }

    private func row(_ kind: LaunchKind) -> some View {
        HStack(spacing: DS.Space.m) {
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.title)
                Text(kind.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: DS.Space.s)
            Picker(kind.title, selection: Binding(get: { protection.launchKinds[kind] },
                                                  set: { protection.launchKinds[kind] = $0 })) {
                ForEach(kind.choices, id: \.self) { Text(Self.word($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: kind.mayAllow ? 170 : 116)
        }
        .padding(.vertical, DS.Space.s)
    }

    static func word(_ v: ProtectionVerdict) -> String {
        switch v {
        case .allow: "Allow"
        case .ask: "Ask"
        case .block: "Block"
        }
    }
}
