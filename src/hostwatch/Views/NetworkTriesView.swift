import SwiftUI

/// The open list of who tried to connect. It keeps its order while open: a device that tries again would otherwise
/// jump to the top under the pointer.
@MainActor
final class NetworkTriesState: ObservableObject {
    @Published var open = false { didSet { if open != oldValue { order = [] } } }
    private var order: [String] = []

    func stable(_ callers: [MapCaller]) -> [MapCaller] {
        let known = Set(order)
        order = callers.map(\.id).filter { !known.contains($0) } + order
        let byID = Dictionary(callers.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return order.compactMap { byID[$0] }
    }
}

/// The map's Tried to Connect button: pressed, it says who tried, at what, and when. Choosing one shows it on the map.
struct NetworkTriesButton: View {
    @ObservedObject var store: NetworkMapStore
    @ObservedObject var state: NetworkMapViewState
    @ObservedObject var tries: NetworkTriesState

    var body: some View {
        let unseen = store.badge.count
        if !store.inbound.isEmpty || tries.open {
            // The bar's capsule in the text colour, the warning in the icon alone: an orange fill shouted louder than
            // anything else on the page for what is often a printer saying hello.
            Button { tries.open.toggle() } label: {
                Label {
                    Text(unseen > 0 ? "\(unseen) Tried to Connect" : "Incoming Tries")
                } icon: {
                    Image(systemName: unseen > 0 ? "exclamationmark.circle.fill" : "arrow.down.left.circle")
                        .foregroundStyle(unseen > 0 ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary))
                }
            }
            .buttonStyle(CapsuleActionStyle())
            .fixedSize()
            .help(unseen > 0 ? "Show who tried to connect to this Mac since you last looked" : "Show who tried to connect to this Mac")
            .popover(isPresented: $tries.open, arrowEdge: .bottom) { list(unseen).hostwatchStyle() }
        }
    }

    private func list(_ unseen: Int) -> some View {
        let callers = tries.stable(store.callers)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: DS.Space.hairline) {
                Text("Who Tried to Connect").font(.headline)
                Text(unseen > 0 ? "\(unseen) new since you last looked" : "Nobody new since you last looked")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(DS.Space.l)
            Divider()
            if callers.isEmpty {
                Text("No tries on this network.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(DS.Space.xl)
            } else if callers.count > 4 {
                ScrollView { LazyVStack(spacing: 0) { rows(callers) }.padding(DS.Space.s) }.frame(height: 360)
            } else {
                VStack(spacing: 0) { rows(callers) }.padding(DS.Space.s)
            }
            Divider()
            HStack(spacing: DS.Space.s) {
                Menu("Clear") {
                    Button("Clear Refused Tries") { store.clearTries(refusedOnly: true) }
                    Button("Clear All Incoming Tries") { store.clearTries(refusedOnly: false) }
                }
                .menuStyle(.button).buttonStyle(.glass).fixedSize()
                .disabled(store.inbound.isEmpty)
                .help("Forget the tries the map remembers")
                Spacer()
                Button("Mark as Seen") { store.markTriesSeen() }
                    .buttonStyle(.glass).disabled(unseen == 0)
                    .help("Keep the tries, clear the count")
            }
            .padding(DS.Space.m)
        }
        .frame(width: 400)
    }

    private func rows(_ callers: [MapCaller]) -> some View {
        ForEach(callers) { caller in
            NetworkCallerRow(caller: caller) {
                tries.open = false
                state.show(caller)
            }
            .disabled(state.travel != nil)      // Time Travel's moment may not have it
            .help(state.travel == nil ? "Show \(caller.title) on the map" : "Leave Time Travel to show it on the map")
        }
    }
}

private struct NetworkCallerRow: View {
    let caller: MapCaller
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: DS.Space.m) {
                Image(systemName: caller.symbol)
                    .font(.title3)
                    .foregroundStyle(caller.blocked ? Color.red : caller.isNew ? Color.orange : Color.secondary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: DS.Space.hairline) {
                    HStack(spacing: DS.Space.s) {
                        Text(caller.title)
                            .font(caller.isAddress ? .body.monospaced().weight(.semibold) : .body.weight(.semibold))
                            .lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: DS.Space.xs)
                        if caller.isNew { MapBadgeView(badge: .new) }
                        if caller.blocked { MapBadgeView(badge: .blocked) } else if caller.refused { MapBadgeView(badge: .refused) }
                    }
                    HStack(spacing: DS.Space.s) {
                        Text(caller.place).lineLimit(1)
                        if !caller.isAddress {
                            Text(caller.addresses[0]).monospaced().lineLimit(1).truncationMode(.middle)
                        }
                    }
                    .font(.callout).foregroundStyle(.secondary)
                    Text(caller.what).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Text("\(caller.count) \(caller.count == 1 ? "try" : "tries"), last \(caller.lastSeen.formatted(.relative(presentation: .named)))")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .multilineTextAlignment(.leading)
            .padding(DS.Space.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
