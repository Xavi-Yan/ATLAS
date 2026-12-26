import SwiftUI

/// The "Field Atlas" look: parchment, ink and thin rules, like a printed atlas. Every colour has a
/// light version (paper by day) and a dark one (paper by lamplight).
enum Palette {
    // Surfaces
    static let paper = ink(0xF7F1E3, dark: 0x1F211C)
    static let card = ink(0xFDF9EF, dark: 0x2A2C26)
    static let fill = ink(0xEBE2CC, dark: 0x383A32)
    static let rule = ink(0xD5C9AC, dark: 0x4A4B40)

    // Text
    static let text = ink(0x26312B, dark: 0xF0E8D8)
    static let textSecondary = ink(0x5C5E50, dark: 0xB9B2A1)
    static let textTertiary = ink(0x6E6B5A, dark: 0x9C9585)

    // Actions. `onColor` is for text and symbols on top of any strong colour.
    static let accent = ink(0xA63D2B, dark: 0xE8937A)
    static let onColor = ink(0xFFFFFF, dark: 0x1F211C)
    static let warning = ink(0xA85200, dark: 0xF0A35A)
    static let danger = ink(0x9B1C1C, dark: 0xF08C84)
    static let success = ink(0x2E6B4A, dark: 0x8CC4A2)

    // Categories
    static let flight = accent
    static let train = ink(0x2E6B4A, dark: 0x8CC4A2)
    static let road = ink(0x5B5348, dark: 0xC9BDA8)
    static let ferry = ink(0x1C666B, dark: 0x7FC2C4)
    static let stay = ink(0x7D5C14, dark: 0xDDB765)
    static let place = ink(0x2F5D7C, dark: 0x93BCD8)
    static let dining = ink(0x8F3560, dark: 0xE59BBC)
    static let footprints = ink(0x3F6B32, dark: 0xA3C78C)

    // The world map uses the street map's colours, so zooming in feels continuous.
    static let mapOcean = map(\.water)
    static let mapLand = map(\.land)
    static let mapBorder = map(\.border).opacity(0.55)
    static let mapGrid = map(\.border).opacity(0.28)
    static let mapVisited = footprints.opacity(0.42)

    /// Dark enough for white initials in both appearances.
    static let friendColors: [Color] = [
        ink(0xA8443B), ink(0x2F6F8F), ink(0x85610F), ink(0x3F7350), ink(0x6D4F91), ink(0x9C5426),
    ]

    static func friend(_ index: Int) -> Color { friendColors[abs(index) % friendColors.count] }

    private static func ink(_ light: Int, dark: Int? = nil) -> Color {
        Color(uiColor: .dynamic(light: StreetMapStyle.rgb(light), dark: StreetMapStyle.rgb(dark ?? light)))
    }

    private static func map(_ part: KeyPath<StreetMapStyle, CGColor>) -> Color {
        Color(uiColor: .dynamic(light: StreetMapStyle.day[keyPath: part], dark: StreetMapStyle.dusk[keyPath: part]))
    }
}

private extension UIColor {
    /// Not tied to the main thread, because the system may ask for the colour from any thread.
    nonisolated static func dynamic(light: CGColor, dark: CGColor) -> UIColor {
        UIColor { UIColor(cgColor: $0.userInterfaceStyle == .dark ? dark : light) }
    }
}

extension Font {
    /// Titles are set in a serif, like the names in an atlas. It still follows the text size setting.
    static func atlas(_ style: TextStyle, _ weight: Weight = .semibold) -> Font {
        .system(style, design: .serif, weight: weight)
    }
}

extension TravelMode {
    var color: Color {
        switch self {
        case .flight: Palette.flight
        case .train: Palette.train
        case .bus, .drive: Palette.road
        case .ferry: Palette.ferry
        }
    }
}

extension EventCategory {
    var color: Color {
        switch self {
        case .transport: Palette.flight
        case .stay: Palette.stay
        case .place: Palette.place
        case .dining: Palette.dining
        }
    }

    var symbol: String {
        switch self {
        case .transport: "airplane"
        case .stay: "bed.double.fill"
        case .place: "building.columns.fill"
        case .dining: "fork.knife"
        }
    }
}

extension ItineraryEntry {
    var color: Color { mode?.color ?? category.color }
}

enum Metrics {
    static let corner: CGFloat = 8
    static let rowCorner: CGFloat = 6
    static let sheetCorner: CGFloat = 14
    static let hPadding: CGFloat = 16
}

/// A hairline between rows, in ink instead of system gray.
struct RuleLine: View {
    var body: some View {
        Rectangle().fill(Palette.rule).frame(height: 0.75).accessibilityHidden(true)
    }
}

extension View {
    /// Section title inside a panel.
    func sectionLabelStyle() -> some View {
        self.font(.atlas(.subheadline))
            .foregroundStyle(Palette.text)
    }

    /// A lighter sheet of paper with a thin outline.
    func cardBackground() -> some View {
        self.background(Palette.card, in: .rect(cornerRadius: Metrics.corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous).strokeBorder(Palette.rule, lineWidth: 0.75))
    }

    /// Paper background for forms and lists. Their text keeps the system's own colours, which tell
    /// buttons, placeholders and disabled controls apart.
    func paperBackground() -> some View {
        self.tint(Palette.accent)
            .toggleStyle(SwitchToggleStyle(tint: Palette.success))
            .background(Palette.paper.ignoresSafeArea())
    }

    /// Paper background and ink text for a page made of cards.
    func atlasPage() -> some View {
        self.foregroundStyle(Palette.text).paperBackground()
    }
}

/// The navigation of a sheet. Its toolbar buttons stay neutral, because Cancel in brick red would
/// look like a destructive action; the page inside sets its own tint.
struct AtlasNavigationStack<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack { content }.tint(nil)
    }
}

/// A form on paper. Used everywhere instead of a plain `Form`.
struct AtlasForm<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Form { Group { content }.listRowBackground(Palette.card).listRowSeparatorTint(Palette.rule) }
            .scrollContentBackground(.hidden)
            .paperBackground()
    }
}

/// A list on paper. Used everywhere instead of a plain `List`.
struct AtlasList<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        List { Group { content }.listRowBackground(Palette.card).listRowSeparatorTint(Palette.rule) }
            .scrollContentBackground(.hidden)
            .paperBackground()
    }
}

/// The app's buttons: solid for the main action, outlined for the rest.
struct AtlasButtonStyle: ButtonStyle {
    var isProminent = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.rowCorner, style: .continuous)
        let isLarge = controlSize == .large || controlSize == .extraLarge
        configuration.label
            .foregroundStyle(!isProminent ? Palette.accent : isEnabled ? Palette.onColor : Palette.textSecondary)
            .padding(.horizontal, isLarge ? 18 : 12)
            .padding(.vertical, isLarge ? 13 : 8)
            .background {
                if isProminent {
                    shape.fill(isEnabled ? Palette.accent : Palette.fill)
                } else {
                    shape.fill(Palette.paper)
                }
            }
            .overlay { if !isProminent { shape.strokeBorder(Palette.accent.opacity(0.45), lineWidth: 1) } }
            .opacity(configuration.isPressed ? 0.7 : isEnabled || isProminent ? 1 : 0.5)
            .contentShape(shape)
    }
}

extension ButtonStyle where Self == AtlasButtonStyle {
    static var atlas: AtlasButtonStyle { AtlasButtonStyle() }
    static var atlasProminent: AtlasButtonStyle { AtlasButtonStyle(isProminent: true) }
}
