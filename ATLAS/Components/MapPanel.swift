import SwiftUI

enum SheetDetent: CaseIterable { case compact, medium, large }

/// State of the trip itinerary sheet. A custom sheet is used (instead of a presented sheet with
/// detents) because the four-tab bar must stay visible underneath it.
@Observable
final class SheetState {
    var detent: SheetDetent = .medium
    var dragOffset: CGFloat = 0
    var heights: [SheetDetent: CGFloat] = [.compact: 200, .medium: 420, .large: 760]
    var reduceMotion = false

    func height(_ d: SheetDetent) -> CGFloat { heights[d] ?? 300 }

    var restingHeight: CGFloat { height(detent) }

    var currentHeight: CGFloat {
        let h = restingHeight - dragOffset
        let minH = height(.compact) - 40, maxH = height(.large) + 20
        if h < minH { return minH - (minH - h) * 0.2 }
        if h > maxH { return maxH + (h - maxH) * 0.2 }
        return h
    }

    func set(_ d: SheetDetent) {
        guard d != detent else { return }
        if reduceMotion { detent = d } else { withAnimation(.snappy(duration: 0.35)) { detent = d } }
    }

    func endDrag(translation: CGFloat, predicted: CGFloat) {
        let projected = restingHeight - (translation + (predicted - translation) * 0.35)
        let nearest = SheetDetent.allCases.min { abs(height($0) - projected) < abs(height($1) - projected) } ?? .medium
        if reduceMotion {
            detent = nearest; dragOffset = 0
        } else {
            withAnimation(.snappy(duration: 0.35)) { detent = nearest; dragOffset = 0 }
        }
    }

    func cycle() {
        set(detent == .compact ? .medium : (detent == .medium ? .large : .medium))
    }
}

/// Lets a sheet header resize the sheet by dragging. Scroll views inside the sheet keep their
/// own gestures, which avoids scroll/drag conflicts.
struct SheetDraggable: ViewModifier {
    @Environment(SheetState.self) private var sheet

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .onChanged { sheet.dragOffset = $0.translation.height }
                    .onEnded { sheet.endDrag(translation: $0.translation.height, predicted: $0.predictedEndTranslation.height) }
            )
    }
}

extension View {
    func sheetDraggable() -> some View { modifier(SheetDraggable()) }
}

struct SheetGrabber: View {
    @Environment(SheetState.self) private var sheet

    var body: some View {
        Capsule()
            .fill(Color.secondary.opacity(0.45))
            .frame(width: 38, height: 5)
            .frame(maxWidth: .infinity)
            .padding(.top, 7).padding(.bottom, 5)
            .sheetDraggable()
            .onTapGesture { sheet.cycle() }
            .accessibilityElement()
            .accessibilityLabel("Itinerary sheet")
            .accessibilityValue(sheet.detent == .compact ? "Collapsed" : sheet.detent == .medium ? "Half expanded" : "Expanded")
            .accessibilityHint("Adjust to resize")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: sheet.set(sheet.detent == .compact ? .medium : .large)
                case .decrement: sheet.set(sheet.detent == .large ? .medium : .compact)
                @unknown default: break
                }
            }
    }
}

/// Header bar for detail pages pushed inside the sheet.
struct SheetDetailBar<MenuContent: View>: View {
    let title: String
    let onBack: () -> Void
    @ViewBuilder var menu: MenuContent

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(Color(.tertiarySystemFill), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to itinerary")
            Text(title)
                .font(.headline)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
            Menu { menu } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(Color(.tertiarySystemFill), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("More actions")
        }
        .padding(.horizontal, Metrics.hPadding)
        .padding(.bottom, 8)
        .sheetDraggable()
    }
}
