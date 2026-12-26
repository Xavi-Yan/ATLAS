import SwiftUI

/// Round category icon: a thin ring in the category's colour, like a symbol in a map legend.
struct CategoryIcon: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 30
    var filled = true

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.08), in: .circle)
            .overlay(Circle().strokeBorder(color, lineWidth: filled ? 1.25 : 0))
            .accessibilityHidden(true)
    }
}

/// A small outlined label, like a rubber stamp.
struct StatusBadge: View {
    let text: String
    var color: Color = Palette.textSecondary

    var body: some View {
        Text(text)
            .font(.atlas(.caption2))
            .foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 2.5)
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(color.opacity(0.7), lineWidth: 1))
    }
}

struct InfoItem: Identifiable {
    let label: String
    let value: String
    var monospaced = false
    var id: String { label }
}

/// A dense grid of label/value pairs. Empty values are omitted, so optional
/// data never leaves blank cells.
struct InfoGrid: View {
    let items: [InfoItem]
    var columns = 3

    var body: some View {
        let visible = items.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
        if !visible.isEmpty {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading), count: columns), alignment: .leading, spacing: 14) {
                ForEach(visible) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.label)
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                        Text(item.value)
                            .font(item.monospaced ? .callout.weight(.semibold).monospaced() : .callout.weight(.semibold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBackground()
        }
    }
}

/// A titled section in detail sheets.
struct DetailSection<Content: View>: View {
    let title: String
    var trailing: AnyView? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).sectionLabelStyle()
                Spacer()
                if let trailing { trailing }
            }
            .padding(.horizontal, 4)
            content
        }
    }
}

/// A single label/value row inside a card.
struct InfoRow: View {
    let symbol: String
    let label: String
    let value: String
    var tint: Color = Palette.textSecondary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(label).foregroundStyle(Palette.textSecondary)
            Spacer(minLength: 12)
            Text(value)
                .fontWeight(.medium)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .padding(.horizontal, 14).padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }
}

struct FilterChips: View {
    @Binding var selection: MapFilter

    var body: some View {
        PanelChipRow(spacing: 20) {
            ForEach(MapFilter.allCases) { filter in
                PanelChip(title: filter.title, isSelected: filter == selection) { selection = filter }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

struct RatingView: View {
    let rating: Int
    var max = 5

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...max, id: \.self) { i in
                Image(systemName: i <= rating ? "star.fill" : "star")
                    .foregroundStyle(i <= rating ? Palette.dining : Palette.textSecondary.opacity(0.5))
            }
        }
        .font(.caption)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(rating) of \(max) stars")
    }
}

struct RatingPicker: View {
    @Binding var rating: Int?

    var body: some View {
        HStack(spacing: 10) {
            ForEach(1...5, id: \.self) { i in
                Button {
                    rating = rating == i ? nil : i
                } label: {
                    Image(systemName: i <= (rating ?? 0) ? "star.fill" : "star")
                        .font(.title3)
                        .foregroundStyle(i <= (rating ?? 0) ? Palette.dining : Palette.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(i) star\(i == 1 ? "" : "s")")
                .accessibilityAddTraits(i == rating ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: rating)
    }
}

/// Round paper button used over the map.
struct MapControlButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            MapControlLabel(symbol: symbol)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Looks of every control over the map, whether it is a button or a menu.
struct MapControlLabel: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Palette.text)
            .frame(width: 44, height: 44)
            .background(Palette.paper, in: .circle)
            .overlay(Circle().strokeBorder(Palette.rule, lineWidth: 1))
            .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
            .contentShape(.circle)
    }
}

/// Avatar for friends.
struct FriendAvatar: View {
    let friend: FriendProfile
    var size: CGFloat = 36

    var body: some View {
        Text(friend.initials)
            .font(.system(size: size * 0.38, weight: .semibold, design: .serif))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Palette.friend(friend.colorIndex), in: .circle)
            .accessibilityHidden(true)
    }
}

/// Large route header used by every transport detail: "IAH ——✈︎—— NRT".
struct RouteHeader: View {
    let originCode: String
    let originName: String
    let destinationCode: String
    let destinationName: String
    let symbol: String
    let color: Color

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            endpoint(originCode, originName, alignment: .leading)
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    line
                    Image(systemName: symbol).font(.footnote.weight(.bold)).foregroundStyle(color)
                    line
                }
            }
            .frame(maxWidth: .infinity)
            endpoint(destinationCode, destinationName, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("From \(originName) to \(destinationName)")
    }

    private var line: some View {
        RouteDashes().stroke(color.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])).frame(height: 2)
    }

    /// A straight dashed line, as routes are drawn in an atlas.
    private nonisolated struct RouteDashes: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
        }
    }

    private func endpoint(_ code: String, _ name: String, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(code)
                .font(.atlas(.title, .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(name)
                .font(.caption)
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(2)
                .multilineTextAlignment(alignment == .leading ? .leading : .trailing)
        }
        .frame(maxWidth: 130, alignment: alignment == .leading ? .leading : .trailing)
    }
}

/// A compact non-interactive map focused on given content (used inside detail sheets).
struct MiniMapView: View {
    let content: MapContent
    var selection: MapTarget? = nil
    var focusPoints: [CGPoint]
    var maxZoom: Double = 13
    var height: CGFloat = 170
    @State private var controller = MapController()

    var body: some View {
        AtlasMapView(controller: controller, content: content, selection: selection, interactive: false, showsCountryLabels: false)
            .frame(height: height)
            .clipShape(.rect(cornerRadius: Metrics.corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous).strokeBorder(Palette.rule, lineWidth: 0.75))
            .onAppear {
                controller.insets = EdgeInsets(top: 24, leading: 24, bottom: 24, trailing: 24)
                DispatchQueue.main.async { controller.fit(focusPoints, maxZoom: maxZoom, animated: false) }
            }
            .accessibilityHidden(true)
    }
}
