import SwiftUI

enum SheetDetent: CaseIterable { case compact, medium, large }

/// Height of the content panel. One instance is shared by Trip, Friends and Footprints, so the
/// panel keeps its size and position when the user switches tabs. A custom panel is used (instead
/// of a presented sheet with detents) because the tab bar must stay visible underneath it.
@Observable
final class SheetState {
    var detent: SheetDetent = .medium
    var dragOffset: CGFloat = 0
    var heights: [SheetDetent: CGFloat] = [.compact: 200, .medium: 420, .large: 760]
    var reduceMotion = false

    /// Same rule for every page, so their panels always line up.
    func configure(fullHeight: CGFloat, safeTop: CGFloat, safeBottom: CGFloat) {
        let compact = 150 + safeBottom
        let new: [SheetDetent: CGFloat] = [
            .compact: compact,
            .medium: max(compact + 140, fullHeight * 0.5),
            .large: max(compact + 280, fullHeight - safeTop - safeBottom),
        ]
        if new != heights { heights = new }
    }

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

    // MARK: Dragging the panel's content

    /// Handles a vertical drag that started on the scrolling content. Returns true if the panel
    /// used the movement, and false if the content should scroll instead.
    func contentDragged(by delta: CGFloat, contentIsAtTop: Bool) -> Bool {
        let height = restingHeight - dragOffset, tallest = self.height(.large)
        if delta < 0 {
            guard height < tallest else { return false }
            if height - delta >= tallest {
                // Fully raised: from here on the same drag scrolls the content.
                detent = .large
                dragOffset = 0
            } else {
                dragOffset += delta
            }
            return true
        }
        guard contentIsAtTop else { return false }
        dragOffset += delta
        return true
    }

    /// A flick moves to the next height in its direction; a slow release snaps to the nearest one.
    /// `velocity` is in points per second, positive when moving down.
    func endContentDrag(velocity: CGFloat) {
        guard dragOffset != 0 else { return }
        guard abs(velocity) > 350 else { return settle() }
        let current = restingHeight - dragOffset
        let target = velocity < 0
            ? SheetDetent.allCases.first { height($0) > current } ?? .large
            : SheetDetent.allCases.last { height($0) < current } ?? .compact
        if reduceMotion {
            detent = target; dragOffset = 0
        } else {
            withAnimation(.snappy(duration: 0.35)) { detent = target; dragOffset = 0 }
        }
    }

    /// Snaps to the nearest height after an interrupted drag; does nothing if already at rest.
    func settle() {
        if dragOffset != 0 { endDrag(translation: dragOffset, predicted: dragOffset) }
    }

    func cycle() {
        set(detent == .compact ? .medium : (detent == .medium ? .large : .medium))
    }
}

/// Lets a panel header resize the panel by dragging. Scrolling content does the same through
/// `movesPanelWhenScrolled()`.
struct SheetDraggable: ViewModifier {
    @Environment(SheetState.self) private var sheet
    /// Resets by itself even when the system cancels the drag, which never calls `onEnded`.
    @GestureState private var isDragging = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .updating($isDragging) { _, state, _ in state = true }
                    .onChanged { sheet.dragOffset = $0.translation.height }
                    .onEnded { sheet.endDrag(translation: $0.translation.height, predicted: $0.predictedEndTranslation.height) }
            )
            .onChange(of: isDragging) { _, dragging in
                // After `onEnded` has had its turn, so a normal drag is already settled.
                if !dragging { DispatchQueue.main.async { sheet.settle() } }
            }
            // The page can also close while its header is being dragged.
            .onDisappear { sheet.settle() }
    }
}

extension View {
    func sheetDraggable() -> some View { modifier(SheetDraggable()) }
}

struct SheetGrabber: View {
    @Environment(SheetState.self) private var sheet

    var body: some View {
        Capsule()
            .fill(Palette.textTertiary.opacity(0.7))
            .frame(width: 38, height: 5)
            .frame(maxWidth: .infinity)
            .padding(.top, 7).padding(.bottom, 5)
            .sheetDraggable()
            .onTapGesture { sheet.cycle() }
            .accessibilityElement()
            .accessibilityLabel("Content panel")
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
                PanelIcon(symbol: "chevron.left")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to itinerary")
            Text(title)
                .font(.atlas(.headline))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
            Menu { menu } label: {
                PanelIcon(symbol: "ellipsis")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("More actions")
        }
        .padding(.horizontal, Metrics.hPadding)
        .padding(.bottom, 8)
        .sheetDraggable()
    }
}

// MARK: - Shared page layout

/// The layout shared by every page: a full-screen map with a draggable content panel in front.
/// Pages supply only their content; the frame, corners, controls and camera insets live here.
struct MapPanelScreen<MapView: View, Controls: View, Callout: View, Panel: View>: View {
    let map: MapController
    /// Called once, as soon as the map knows its size, to position the camera.
    let onReady: () -> Void
    @ViewBuilder var mapView: MapView
    @ViewBuilder var controls: Controls
    /// Card shown just above the panel, usually for an item selected on the map.
    @ViewBuilder var callout: Callout
    /// Receives the space to leave below scrolling content so it clears the tab bar.
    @ViewBuilder var panel: (_ bottomInset: CGFloat) -> Panel

    @Environment(SheetState.self) private var sheet
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isReady = false

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            ZStack(alignment: .bottom) {
                mapView.ignoresSafeArea()

                MapControlsColumn { controls }
                    .padding(.top, safe.top + 8)
                    .padding(.trailing, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .ignoresSafeArea()

                AbovePanel(bottomInset: safe.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        StreetMapCredit(map: map)
                        callout
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                PanelSurface { panel(safe.bottom + 16) }
                    .offset(y: safe.bottom)
            }
            // Keeps the panel's bottom edge fixed even while it is stretched past its full height.
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
            .onAppear {
                layout(geo)
                guard !isReady else { return }
                isReady = true
                map.reduceMotion = reduceMotion
                map.viewSize = CGSize(width: geo.size.width + safe.leading + safe.trailing,
                                      height: geo.size.height + safe.top + safe.bottom)
                onReady()
            }
            .onChange(of: geo.size) { _, _ in layout(geo) }
            .onChange(of: sheet.detent) { _, _ in layout(geo) }
        }
    }

    private func layout(_ geo: GeometryProxy) {
        let safe = geo.safeAreaInsets
        sheet.reduceMotion = reduceMotion
        sheet.configure(fullHeight: geo.size.height + safe.top + safe.bottom, safeTop: safe.top, safeBottom: safe.bottom)
        map.insets = EdgeInsets(top: safe.top + 24, leading: 36,
                                bottom: min(sheet.restingHeight, sheet.height(.medium)) + 24, trailing: 66)
    }
}

// These read the panel height in their own bodies, so dragging doesn't redraw the map.

private struct PanelSurface<Content: View>: View {
    @Environment(SheetState.self) private var sheet
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            SheetGrabber()
            content
        }
        .frame(height: sheet.currentHeight, alignment: .top)
        .frame(maxWidth: .infinity)
        .foregroundStyle(Palette.text)
        .background(Palette.paper)
        .clipShape(edge)
        .overlay(alignment: .top) { doubleRule }
        .shadow(color: .black.opacity(0.18), radius: 10, y: -1)
    }
}

private extension PanelSurface {
    var edge: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: Metrics.sheetCorner, topTrailingRadius: Metrics.sheetCorner, style: .continuous)
    }

    /// The thick-and-thin border around a printed map, along the panel's top edge.
    var doubleRule: some View {
        ZStack {
            edge.strokeBorder(Palette.rule, lineWidth: 1.5)
            UnevenRoundedRectangle(topLeadingRadius: Metrics.sheetCorner - 3, topTrailingRadius: Metrics.sheetCorner - 3, style: .continuous)
                .inset(by: 3.5)
                .strokeBorder(Palette.rule, lineWidth: 0.75)
        }
        .frame(height: 60)
        .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.45)))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct AbovePanel<Content: View>: View {
    let bottomInset: CGFloat
    @Environment(SheetState.self) private var sheet
    @ViewBuilder var content: Content

    var body: some View {
        if sheet.detent != .large {
            content
                .padding(.horizontal, 14)
                .padding(.bottom, sheet.currentHeight - bottomInset + 10)
        }
    }
}

/// Credit required by OpenStreetMap's licence, shown while its data is on screen.
private struct StreetMapCredit: View {
    let map: MapController

    var body: some View {
        if StreetTileStore.shared.showsStreets(at: map.camera) {
            Text("© OpenStreetMap")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Palette.textSecondary)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Palette.mapLand.opacity(0.9), in: .rect(cornerRadius: 4))
                .allowsHitTesting(false)
                .accessibilityLabel("Map data by OpenStreetMap contributors")
        }
    }
}

private struct MapControlsColumn<Content: View>: View {
    @Environment(SheetState.self) private var sheet
    @ViewBuilder var content: Content

    var body: some View {
        let hidden = sheet.detent == .large
        VStack(spacing: 10) { content }
            .opacity(hidden ? 0 : 1)
            .animation(.easeOut(duration: 0.2), value: hidden)
            .accessibilityHidden(hidden)
    }
}

// MARK: - Pages opened inside a tab

/// Opens pages on top of a tab's root without moving the panel: only the content cross-fades.
/// The root stays alive underneath, so its map and scroll position are kept.
struct PanelStack<Route: Hashable, Root: View, Page: View>: View {
    @Binding var path: [Route]
    @ViewBuilder var root: Root
    @ViewBuilder var page: (Route) -> Page

    var body: some View {
        ZStack {
            root
                .allowsHitTesting(path.isEmpty)
                .accessibilityHidden(!path.isEmpty)
            ForEach(Array(path.enumerated()), id: \.element) { index, route in
                let isTop = index == path.count - 1
                page(route)
                    .allowsHitTesting(isTop)
                    .accessibilityHidden(!isTop)
                    .accessibilityAction(.escape) { path.goBack() }
                    .simultaneousGesture(edgeSwipe)
                    .transition(.opacity)
                    .zIndex(Double(index + 1))
            }
        }
    }

    /// Swiping from the left edge goes back, as in a navigation stack.
    private var edgeSwipe: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .global)
            .onEnded { value in
                guard value.startLocation.x < 24, value.translation.width > 80,
                      value.translation.width > abs(value.translation.height) * 2 else { return }
                path.goBack()
            }
    }
}

extension Array where Element: Hashable {
    /// Opens a page in a `PanelStack`.
    mutating func open(_ route: Element) {
        guard !contains(route) else { return }
        withAnimation(.easeInOut(duration: 0.22)) { append(route) }
    }

    mutating func goBack() {
        guard !isEmpty else { return }
        withAnimation(.easeInOut(duration: 0.22)) { _ = removeLast() }
    }

    mutating func goToRoot() {
        guard !isEmpty else { return }
        withAnimation(.easeInOut(duration: 0.22)) { removeAll() }
    }
}

// MARK: - Panel content

/// Title area at the top of every panel. Dragging it resizes the panel.
struct PanelHeader<Trailing: View, Chips: View>: View {
    let eyebrow: String
    var eyebrowColor: Color = Palette.textSecondary
    let title: String
    let subtitle: String
    var detail: String? = nil
    var onBack: (() -> Void)? = nil
    /// Makes the title a menu-style button (Trip uses it to choose another trip).
    var onTitleTap: (() -> Void)? = nil
    var titleHint = ""
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var chips: Chips

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    if let onBack {
                        Button(action: onBack) { PanelIcon(symbol: "chevron.left") }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Back")
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(eyebrow)
                            .font(.atlas(.footnote, .medium).italic())
                            .foregroundStyle(eyebrowColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        titleView
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(Palette.textSecondary)
                            .lineLimit(1)
                        if let detail {
                            Text(detail)
                                .font(.footnote.weight(.medium).monospacedDigit())
                                .foregroundStyle(Palette.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 8) { trailing }
                }
                chips
            }
            .padding(.horizontal, Metrics.hPadding)
            .padding(.bottom, 10)
            .sheetDraggable()
            RuleLine()
        }
        // Text keeps its size when the panel is low instead of shrinking to fit.
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var titleView: some View {
        if let onTitleTap {
            Button(action: onTitleTap) {
                HStack(spacing: 5) {
                    titleText
                    Image(systemName: "chevron.down.circle.fill")
                        .font(.body)
                        .foregroundStyle(Palette.textSecondary, Palette.fill)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint(titleHint)
        } else {
            titleText.accessibilityAddTraits(.isHeader)
        }
    }

    private var titleText: some View {
        Text(title)
            .font(.atlas(.title2, .bold))
            .foregroundStyle(Palette.text)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// Round icon used for buttons in a panel header.
struct PanelIcon: View {
    let symbol: String
    var isProminent = false

    var body: some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)  // The circle doesn't grow, so the symbol mustn't outgrow it.
            .foregroundStyle(isProminent ? Palette.onColor : Palette.text)
            .frame(width: 34, height: 34)
            .background(isProminent ? Palette.accent : Palette.card, in: .circle)
            .overlay(Circle().strokeBorder(isProminent ? .clear : Palette.rule, lineWidth: 1))
            .contentShape(.circle)
    }
}

/// Horizontal row of chips under a panel title.
struct PanelChipRow<Content: View>: View {
    var spacing: CGFloat = 6
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: spacing) { content }
        }
        .scrollIndicators(.hidden)
    }
}

/// A choice in a row, underlined when selected, like the index tabs of a book.
struct PanelChip<Leading: View>: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder var leading: Leading

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                leading
                Text(title).font(.footnote.weight(isSelected ? .bold : .medium))
            }
            .padding(.vertical, 7)
            .foregroundStyle(isSelected ? Palette.text : Palette.textSecondary)
            .overlay(alignment: .bottom) {
                Capsule().fill(.tint).frame(height: 2).opacity(isSelected ? 1 : 0)
            }
            .contentShape(.rect.inset(by: -8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension PanelChip where Leading == EmptyView {
    init(title: String, isSelected: Bool, action: @escaping () -> Void) {
        self.init(title: title, isSelected: isSelected, action: action) { EmptyView() }
    }
}

/// Scrolling body of a panel made of sections and cards.
struct PanelScroll<Content: View>: View {
    let bottomInset: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Metrics.hPadding)
                .padding(.top, 14)
                .movesPanelWhenScrolled()
        }
        .contentMargins(.bottom, bottomInset, for: .scrollContent)
        .scrollIndicators(.hidden)
    }
}

/// Tappable rows in one card, separated by dividers.
struct PanelRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    var dividerInset: CGFloat = 66
    let onSelect: (Item) -> Void
    @ViewBuilder var row: (Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                Button { onSelect(item) } label: {
                    HStack {
                        row(item)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.textTertiary)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                if index < items.count - 1 { RuleLine().padding(.leading, dividerInset) }
            }
        }
        .cardBackground()
    }
}

/// Compact card above the panel for an item selected on the map.
struct MapCallout: View {
    let symbol: String
    let color: Color
    let title: String
    let subtitle: String
    let onOpen: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CategoryIcon(symbol: symbol, color: color, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.atlas(.subheadline)).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(Palette.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button("Details", action: onOpen)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.atlasProminent)
            Button(action: onClose) {
                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(Palette.textSecondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear selection")
        }
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 10)
        .foregroundStyle(Palette.text)
        .cardBackground()
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
