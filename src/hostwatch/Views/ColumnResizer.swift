import SwiftUI

/// The edge between a column and what follows it, dragged to resize the column, as a Finder or table column is. A
/// hairline shows while the pointer is on it or it is dragged, the pointer turns into the column-resize one, and a
/// double-click goes back to the standard width. Placed over the content at the column's edge.
struct ColumnResizer: View {
    @Binding var width: CGFloat
    let range: ClosedRange<CGFloat>
    let standard: CGFloat
    /// The coordinate space the column starts at 0 in: the drag reads the pointer's place there.
    let space: String
    @StateObject private var over = ExpandState()
    @StateObject private var dragging = ExpandState()

    /// How wide the grab area is: wider than the line, so it's easy to catch.
    static let grab: CGFloat = 9

    var body: some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: Self.grab)
            .overlay {
                Rectangle().fill(Color.primary.opacity(dragging.open ? 0.45 : 0.25))
                    .frame(width: dragging.open ? 2 : 1)
                    .opacity(over.open || dragging.open ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: over.open || dragging.open)
            }
            .contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .onHover { over.open = $0 }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named(space))
                    .onChanged { g in
                        dragging.open = true
                        width = min(max(g.location.x, range.lowerBound), range.upperBound).rounded()
                    }
                    .onEnded { _ in dragging.open = false }
            )
            .onTapGesture(count: 2) { withAnimation(.snappy(duration: 0.2)) { width = standard } }
            .help("Drag to resize the column. Double-click for its standard width")
            .accessibilityElement()
            .accessibilityLabel("Column width")
            .accessibilityValue("\(Int(width)) points")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: width = min(width + 20, range.upperBound)
                case .decrement: width = max(width - 20, range.lowerBound)
                @unknown default: break
                }
            }
    }
}
