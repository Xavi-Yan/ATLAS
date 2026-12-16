import SwiftUI

/// ATLAS visual tokens. Semantic system colors for surfaces and text; restrained category
/// accents for recognition.
enum Palette {
    static let flight = Color(red: 0.24, green: 0.56, blue: 1.00)
    static let train = Color(red: 0.22, green: 0.78, blue: 0.47)
    static let road = Color(red: 1.00, green: 0.71, blue: 0.22)
    static let ferry = Color(red: 0.52, green: 0.42, blue: 0.98)
    static let stay = Color(red: 0.91, green: 0.72, blue: 0.36)
    static let place = Color(red: 0.80, green: 0.62, blue: 1.00)
    static let dining = Color(red: 1.00, green: 0.47, blue: 0.42)
    static let footprints = Color(red: 0.56, green: 0.42, blue: 0.96)
    static let success = Color(red: 0.24, green: 0.78, blue: 0.45)

    // The map is always dark (light content panels float over a dark map).
    // Same colours as the street map, so zooming in feels continuous.
    static let mapOcean = Color(cgColor: StreetMapStyle.night.water)
    static let mapLand = Color(cgColor: StreetMapStyle.night.land)
    static let mapBorder = Color.white.opacity(0.09)
    static let mapLabel = Color.white.opacity(0.38)
    static let mapVisited = Color(red: 0.56, green: 0.42, blue: 0.96).opacity(0.42)

    static let friendColors: [Color] = [
        Color(red: 0.98, green: 0.45, blue: 0.55), Color(red: 0.30, green: 0.75, blue: 0.95),
        Color(red: 0.98, green: 0.70, blue: 0.25), Color(red: 0.45, green: 0.85, blue: 0.55),
        Color(red: 0.72, green: 0.55, blue: 1.00), Color(red: 1.00, green: 0.55, blue: 0.30),
    ]

    static func friend(_ index: Int) -> Color { friendColors[abs(index) % friendColors.count] }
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
    static let corner: CGFloat = 14
    static let rowCorner: CGFloat = 12
    static let sheetCorner: CGFloat = 28
    static let hPadding: CGFloat = 16
}

extension View {
    /// Flighty-style uppercase section label.
    func sectionLabelStyle() -> some View {
        self.font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .tracking(0.6)
    }

    /// A minimal rounded container on the panel's plain background.
    func cardBackground() -> some View {
        self.background(Color(.secondarySystemBackground), in: .rect(cornerRadius: Metrics.corner, style: .continuous))
    }
}
