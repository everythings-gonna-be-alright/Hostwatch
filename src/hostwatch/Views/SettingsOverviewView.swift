import AppKit
import SwiftUI

/// Settings ▸ Overview: one look says whether this Mac is protected. A ring and a sentence, then each check with
/// the button that fixes it. A fixed check turns green at the next look, the sidebar's badge with it.
struct SettingsOverviewPage: View {
    @ObservedObject var ui: SettingsState
    let context: SettingsContext

    var body: some View {
        let checks = ui.checks
        let head = SettingsChecks.headline(checks)
        let done = checks.filter(\.ok).count
        let tint: Color = head.title != "Ready" ? .red : done == checks.count ? .green : .orange
        let firstOpen = checks.first { !$0.ok }?.id
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                HStack(spacing: DS.Space.xl) {
                    ProtectionRing(done: done, total: checks.count, tint: tint)
                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                        Text(head.title).font(.title.weight(.semibold))
                        Text(head.sentence).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(DS.Space.hero)
                .cardSurface(DS.Radius.section, tint: tint.opacity(0.10))
                .accessibilityElement(children: .combine)

                VStack(spacing: 0) {
                    ForEach(Array(checks.enumerated()), id: \.element.id) { i, check in
                        if i > 0 { Divider().padding(.leading, 44) }
                        row(check, prominent: check.id == firstOpen)
                    }
                }
                .cardSurface()
            }
            .padding(.horizontal, DS.Space.xl + DS.Space.xs)
            .padding(.vertical, DS.Space.m)
            .animation(.snappy, value: checks)
        }
    }

    private func row(_ check: SettingsCheck, prominent: Bool) -> some View {
        HStack(spacing: DS.Space.m) {
            Image(systemName: check.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.title2).foregroundStyle(check.ok ? Color.green : DS.attention)
                .frame(width: 24)
                .accessibilityLabel(check.ok ? "Done" : "Needs you")
            VStack(alignment: .leading, spacing: 1) {
                Text(check.title)
                Text(check.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: DS.Space.s)
            if let fix = check.fix {
                if prominent {
                    Button(fix.title) { perform(fix) }.buttonStyle(.glassProminent).controlSize(.small)
                } else {
                    Button(fix.title) { perform(fix) }.buttonStyle(.glass).controlSize(.small)
                }
            }
        }
        .padding(.horizontal, DS.Space.l)
        .padding(.vertical, DS.Space.m)
    }

    private func perform(_ fix: SettingsCheck.Fix) {
        let c = context
        switch fix {
        case .startCollector: c.toggleCollector()
        case .fullDiskAccess: Collector.openFullDiskAccessSettings()
        case .notifications:
            if c.criticalAlerts.refusedByMacOS { CriticalAlerts.openSystemSettings() } else { c.criticalAlerts.choices.allowed = true }
        case .updateLists: Task { await c.intel.update() }
        case .openRelease: if let release = c.updates.available { NSWorkspace.shared.open(release.url) }
        case .page(let page): ui.open(page)
        }
    }
}

/// How many checks pass, as a ring that fills.
struct ProtectionRing: View {
    let done: Int
    let total: Int
    let tint: Color

    var body: some View {
        let part = total == 0 ? 0 : Double(done) / Double(total)
        ZStack {
            Circle().stroke(Color.primary.opacity(0.10), lineWidth: 8)
            Circle().trim(from: 0, to: part)
                .stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth(duration: 0.6), value: part)
            Text("\(done)/\(total)").font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
        }
        .frame(width: 72, height: 72)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(done) of \(total) checks pass")
    }
}
