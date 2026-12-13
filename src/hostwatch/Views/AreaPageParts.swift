import SwiftUI

/// One area's state, coloured as the Overview colours the whole: grey off, purple watching, green protecting, orange
/// paused. The Files and Network Firewall pages open with it.
enum AreaState: Equatable {
    case off, watching, protecting, paused

    init(paused: Bool, off: Bool, enforces: Bool) {
        self = paused ? .paused : off ? .off : enforces ? .protecting : .watching
    }

    var tint: Color {
        switch self {
        case .off: .secondary
        case .watching: .purple
        case .protecting: .green
        case .paused: .orange
        }
    }

    var word: String {
        switch self {
        case .off: "Off"
        case .watching: "Watching"
        case .protecting: "Protecting"
        case .paused: "Paused"
        }
    }
}

/// Each area page's own colour: who the page is about, never a status (DESIGN.md ▸ Colour). Indigo and teal are
/// colours no status uses. The state shows as a pill in its status colour.
enum AreaAccent {
    static let launches = EventKind.exec.color
    static let files = Color.indigo
    static let network = Color.teal
    /// Found is all attention, so it wears the attention colour itself.
    static let found = Color.orange
    /// A calm slate blue: the pink read as red, an alarm on a page you spend long on.
    static let patterns = Color(red: 0.42, green: 0.52, blue: 0.82)
}

/// A page's pools of colour behind its glass, as the Protection pages have them: the page's own colour at the top,
/// the same cool pools elsewhere, so every tab reads as one app.
struct PageBackdrop: View {
    let accent: Color
    var pools: [Color] = [.cyan, .indigo]

    /// The main page's: grey pools only, so the lists and their status colours stand out on a quiet ground.
    static let grey = PageBackdrop(accent: .gray, pools: [.gray, .gray])

    var body: some View {
        ZStack {
            RadialGradient(colors: [accent.opacity(0.16), .clear], center: UnitPoint(x: 0.3, y: 0), startRadius: 0, endRadius: 520)
            RadialGradient(colors: [pools[0].opacity(0.10), .clear], center: UnitPoint(x: 1, y: 0.35), startRadius: 0, endRadius: 480)
            RadialGradient(colors: [pools[1].opacity(0.10), .clear], center: UnitPoint(x: 0.1, y: 1), startRadius: 0, endRadius: 520)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A tab's page in the moment after you choose it, before its lists are on screen: the page's shape, one quiet card,
/// solid so the old page can stay under it. Plain shapes on purpose: a material and a spinner made this frame 10 ms
/// slower, and a spinner shown for a frame or two is only a flicker.
struct PagePlaceholder: View {
    /// The page's margins: a whole tab has them, a page inside a tab gets them from it.
    var inset = true

    var body: some View {
        RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .fill(Color(nsColor: RowBand.ground))
            .padding(.horizontal, inset ? 12 : 0).padding(.top, inset ? 10 : 0).padding(.bottom, inset ? 12 : 0)
            .background(Color(nsColor: .windowBackgroundColor))
            .accessibilityLabel("Loading")
    }
}

/// A list on a page: a card with rounded corners, the list inside clipped to it, as Network's map sits.
struct ListCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
            .cardSurface(DS.Radius.card)
    }
}

/// A detail beside a list: a card, as Network's inspector is.
struct SidePanel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxHeight: .infinity, alignment: .top)
            .cardSurface(DS.Radius.card)
    }
}

extension View {
    func listCard() -> some View { modifier(ListCard()) }
    func sidePanel() -> some View { modifier(SidePanel()) }
}

/// An area page's header, unlike the Overview's on purpose: the area's tile in its own colour, its name with the state
/// as a pill, one sentence and the mode, over a wash of the area's colour, then its facts as one divided strip.
struct AreaHero<Controls: View, Notice: View>: View {
    let symbol: String
    let title: String
    let accent: Color
    let state: AreaState
    let sentence: String
    let facts: [StatusFact]
    @ViewBuilder let controls: () -> Controls
    @ViewBuilder let notice: () -> Notice

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                AreaTile(symbol: symbol, accent: accent)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        Text(title).font(.title2.weight(.semibold))
                        StatePill(state: state)
                    }
                    Text(sentence).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: DS.Space.m)
                HeaderActions { controls() }
            }
            notice()
            FactStrip(facts: facts)
        }
        .padding(DS.Space.hero)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            // The wash: the area's colour from the leading edge, fading before the middle.
            LinearGradient(colors: [accent.opacity(0.20), accent.opacity(0.04), .clear],
                           startPoint: .topLeading, endPoint: UnitPoint(x: 0.7, y: 1))
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.hero, style: .continuous))
        }
        .cardSurface(DS.Radius.hero)
        .overlay {
            // A hairline of the area's colour around the leading edge, fading out.
            RoundedRectangle(cornerRadius: DS.Radius.hero, style: .continuous)
                .strokeBorder(LinearGradient(colors: [accent.opacity(0.55), accent.opacity(0)],
                                             startPoint: .leading, endPoint: .trailing), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
    }
}

/// The area's symbol on a squircle of its colour, as System Settings draws a pane's icon.
private struct AreaTile: View {
    let symbol: String
    let accent: Color
    var size: CGFloat = 52

    var body: some View {
        let radius = size * 0.27
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(accent.gradient))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
            .shadow(color: accent.opacity(0.35), radius: size / 5, y: size / 13)
            .accessibilityHidden(true)
    }
}

/// The state in its status colour: a dot and the word, on a soft capsule.
private struct StatePill: View {
    let state: AreaState

    var body: some View {
        let tint = state == .off ? Color.secondary : state.tint
        HStack(spacing: 5) {
            Circle().fill(tint).frame(width: 7, height: 7)
            Text(state.word).font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 9).padding(.vertical, 3)
        .background(Capsule().fill(tint.opacity(0.16)))
        .foregroundStyle(state == .off ? Color.secondary : Color.primary)
        .accessibilityLabel("State: \(state.word)")
    }
}

/// The facts side by side with hairlines between, the way a stats bar reads, or a grid when the window is narrow.
private struct FactStrip: View {
    let facts: [StatusFact]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(facts.indices, id: \.self) { i in
                    if i > 0 { Divider().frame(height: 46).padding(.horizontal, 14) }
                    fact(facts[i]).frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], alignment: .leading, spacing: 12) {
                ForEach(facts, id: \.title) { fact($0) }
            }
        }
        .padding(.top, 12)
        .overlay(alignment: .top) { Divider() }
    }

    private func fact(_ f: StatusFact) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(f.title, systemImage: f.symbol).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(f.value).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
                .lineLimit(1).truncationMode(.middle).help(f.value)
            Text(f.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail).help(f.detail)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The mode switch of an area page's header, as wide as the Overview's cards make it.
struct AreaModePicker<Mode: Hashable>: View {
    let title: String
    @Binding var mode: Mode
    let modes: [(Mode, String)]

    var body: some View {
        Picker(title, selection: $mode) {
            ForEach(modes.indices, id: \.self) { i in Text(modes[i].1).tag(modes[i].0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}

/// An area page's header controls, the same on Launches, Files and Network: its mode, how it decides behind "?", and
/// the page's other actions in "…". One order and one look, so a page reads like its siblings.
struct AreaControls<Mode: Hashable, Help: View>: View {
    @Binding var mode: Mode
    let modes: [(Mode, String)]
    let helpTitle: String
    @ViewBuilder let help: () -> Help
    @StateObject private var popover = ExpandState()

    var body: some View {
        AreaModePicker(title: "Mode", mode: $mode, modes: modes)
        HelpLink { popover.open.toggle() }
            .popover(isPresented: $popover.open, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(helpTitle).font(.headline)
                    help().foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout)
                .padding(DS.Space.l)
                .frame(width: 360)
            }
    }
}

/// An area's activity: its two numbers and chart over the chosen range, beside what it found most, and the way to
/// Found. Side by side when the window is wide, one above the other when it isn't.
struct AreaActivity<Item: Identifiable, Row: View>: View {
    @Binding var rangeRaw: String
    let buckets: [ProtectionTimeline.Bucket]
    let stopLabel: String
    let askLabel: String
    let off: Bool
    let turnOn: () -> Void
    let offText: String
    let topTitle: String
    let topEmpty: String
    let items: [Item]
    let footer: String
    let footerCount: Int
    let action: () -> Void
    @ViewBuilder let row: (Item) -> Row

    private var range: ProtectionTimeline.Range { ProtectionTimeline.Range(rawValue: rangeRaw) ?? .day }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Activity in \(range.phrase)").font(.headline)
                Spacer()
                Picker("Range", selection: $rangeRaw) {
                    ForEach(ProtectionTimeline.Range.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 20) {
                    chart.frame(minWidth: 380)
                    Divider()
                    top.frame(width: 330)
                }
                VStack(alignment: .leading, spacing: 14) {
                    chart
                    Divider()
                    top
                }
            }
            CardFooter(title: footer, count: footerCount, action: action)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(20)
    }

    @ViewBuilder private var chart: some View {
        if off {
            OffHint(text: offText, turnOn: turnOn).frame(minHeight: 170)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 24) {
                    OverviewFigure(n: buckets.reduce(0) { $0 + $1.block }, label: stopLabel, alarming: true)
                    OverviewFigure(n: buckets.reduce(0) { $0 + $1.ask }, label: askLabel, alarming: false)
                }
                ProtectionChart(buckets: buckets, range: range, stopLabel: stopLabel, askLabel: askLabel,
                                yMax: ProtectionTimeline.sharedMax([buckets]), height: 140)
            }
        }
    }

    private var top: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(topTitle).font(.subheadline.weight(.semibold))
            if items.isEmpty {
                Text(topEmpty).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(items) { row($0) }
        }
    }
}

/// One line of what an area found most: the program's icon and name, what it touched, what happens and how often.
struct ActivityTopRow: View {
    let program: String
    let name: String
    let detail: String
    let verdict: String
    let blocks: Bool
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: ProcessIcons.icon(program)).resizable().frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.callout.weight(.medium)).lineLimit(1)
                Text(detail).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).help(detail)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                Text(verdict).font(.caption.weight(.semibold)).foregroundStyle(blocks ? Color.red : Color.orange)
                Text("\(count.formatted())×").font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}
