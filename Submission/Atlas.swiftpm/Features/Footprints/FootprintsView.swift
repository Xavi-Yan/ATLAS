import SwiftUI
import SwiftData

nonisolated enum FootprintsRoute: Hashable {
    case trip(UUID, item: ItineraryRef? = nil)
}

/// Lifetime travel history and statistics, on the same map-and-panel layout as the Trip page.
struct FootprintsView: View {
    @Environment(AppState.self) private var app
    @Query(sort: \Trip.startDayKey) private var allTrips: [Trip]

    var body: some View {
        @Bindable var app = app
        PanelStack(path: $app.footprintsPath) {
            FootprintsHomeView(trips: allTrips.filter(\.isMine))
                .tint(Palette.footprints)
        } page: { route in
            switch route {
            case .trip(let id, let item):
                if let trip = allTrips.first(where: { $0.id == id }) {
                    TripOverviewScreen(trip: trip, mode: .pushed, initialItem: item) { app.footprintsPath.goBack() }
                }
            }
        }
        // Close pages whose trip was deleted (for example by Reset Sample Data).
        .onChange(of: allTrips.map(\.id)) { _, ids in
            let existing = Set(ids)
            app.footprintsPath.removeAll {
                switch $0 {
                case .trip(let id, _): !existing.contains(id)
                }
            }
        }
    }
}

/// Everything here is computed from persisted records.
private struct FootprintsHomeView: View {
    let trips: [Trip]

    @Environment(AppState.self) private var app
    @State private var map = MapController()
    @State private var year: Int?
    @State private var selection: MapTarget?
    @State private var showingAbout = false

    private var stats: FootprintsStats { FootprintsCalculator.compute(trips: trips, year: year, today: app.today) }

    var body: some View {
        let stats = stats
        let years = year == nil ? stats.availableYears : FootprintsCalculator.compute(trips: trips, today: app.today).availableYears
        MapPanelScreen(map: map, onReady: { fit(animated: false) }) {
            AtlasMapView(controller: map, content: stats.mapContent, selection: selection,
                         highlightedCountries: stats.visitedCountryCodes) { target in
                withAnimation(.snappy) { selection = target }
            }
        } controls: {
            MapControlButton(symbol: "arrow.up.left.and.down.right.magnifyingglass", label: "Show everywhere I've been") {
                selection = nil
                fit(animated: true)
            }
        } callout: {
            if case .item(.journey(let id)) = selection, let journey = stats.journeys.first(where: { $0.id == id }) {
                MapCallout(symbol: journey.mode.symbol, color: journey.mode.color, title: journey.title,
                           subtitle: "\(journey.departureDay.mediumText) · \(journey.routeText)",
                           onOpen: { if let trip = journey.trip { app.footprintsPath.open(.trip(trip.id, item: .journey(id))) } },
                           onClose: { withAnimation(.snappy) { selection = nil } })
            }
        } panel: { bottomInset in
            header(stats: stats, years: years)
            PanelScroll(bottomInset: bottomInset) {
                HeadlineGrid(items: [
                    ("Countries", "\(stats.countryCount)", "globe"),
                    ("Cities", "\(stats.cityCount)", "building.2"),
                    ("Trips", "\(stats.completedTrips.count)", "suitcase.rolling"),
                    ("Journeys", "\(stats.journeyCount)", "point.topleft.down.to.point.bottomright.curvepath"),
                ])
                TransportStatsSection(stats: stats)
                StayStatsSection(stats: stats)
                PlaceStatsSection(stats: stats)
                DiningStatsSection(stats: stats)
                CountriesSection(stats: stats)
                TripsByYearSection(trips: stats.completedTrips) { app.footprintsPath.open(.trip($0.id)) }
                Text("Counts include only items you've marked Completed, Stayed or Visited. Connections are listed as transit stops, not visits.")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .onChange(of: year) { _, _ in
            selection = nil
            fit(animated: true)
        }
        .onChange(of: years) { _, years in
            // The last trip of the selected year was deleted or reopened.
            if let year, !years.contains(year) { select(year: nil) }
        }
        .onChange(of: stats.journeyCount) { _, _ in fit(animated: true) }
        .sheet(isPresented: $showingAbout) { AboutView() }
    }

    private func header(stats: FootprintsStats, years: [Int]) -> some View {
        let tripCount = stats.completedTrips.count
        return PanelHeader(eyebrow: year.map { "In \($0)" } ?? "All time", eyebrowColor: Palette.footprints, title: "Footprints",
                           subtitle: tripCount == 0 ? "No completed trips yet"
                               : "\(Format.count(tripCount, "trip")) · \(Format.distance(km: stats.totalDistanceKm))",
                           detail: "Only travel you've marked done") {
            Button { showingAbout = true } label: { PanelIcon(symbol: "info") }
                .buttonStyle(.plain)
                .accessibilityLabel("About ATLAS")
        } chips: {
            if !years.isEmpty {
                PanelChipRow(spacing: 20) {
                    PanelChip(title: "All Time", isSelected: year == nil) { select(year: nil) }
                    ForEach(years, id: \.self) { y in
                        PanelChip(title: String(y), isSelected: year == y) { select(year: y) }
                    }
                }
                .sensoryFeedback(.selection, trigger: year)
            }
        }
    }

    private func select(year newYear: Int?) {
        withAnimation(.snappy) { year = newYear }
    }

    private func fit(animated: Bool) {
        let points = stats.mapPoints
        if points.isEmpty { map.showWorld(animated: animated) }
        else { map.fit(points, maxZoom: 4, animated: animated) }
    }
}

extension FootprintsStats {
    /// Routes travelled, for the map behind the panel.
    var mapContent: MapContent { MapContent(routes: MapContentBuilder.routes(for: journeys), markers: []) }

    /// Points the camera should include: every route and every visited country.
    var mapPoints: [CGPoint] {
        mapContent.allPoints + visitedCountryCodes.flatMap { WorldAtlas.shared.shapes(for: $0).map(\.labelPoint) }
    }
}

// MARK: - Building blocks

struct HeadlineGrid: View {
    let items: [(String, String, String)]

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            ForEach(items, id: \.0) { item in
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: item.2).font(.footnote.weight(.semibold)).foregroundStyle(Palette.footprints)
                        .frame(height: 18)
                    Text(item.1)
                        .font(.atlas(.largeTitle, .semibold).monospacedDigit())
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(item.0).font(.footnote.weight(.semibold)).foregroundStyle(Palette.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .cardBackground()
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct StatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.atlas(.title3).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(Palette.textSecondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct StatTileRow: View {
    let tiles: [(String, String)]

    var body: some View {
        HStack(alignment: .top) {
            ForEach(tiles, id: \.1) { StatTile(value: $0.0, label: $0.1) }
        }
        .padding(14)
        .cardBackground()
    }
}

struct BarRow: View {
    let title: String
    var symbol: String? = nil
    let value: Double
    let maxValue: Double
    let valueText: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                if let symbol { Image(systemName: symbol).foregroundStyle(color).frame(width: 20) }
                Text(title).font(.atlas(.subheadline))
                Spacer()
                Text(valueText).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Palette.textSecondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.14))
                    Capsule().fill(color).frame(width: max(6, geo.size.width * (maxValue > 0 ? value / maxValue : 0)))
                }
            }
            .frame(height: 5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(valueText)")
    }
}

struct RankedList: View {
    let items: [RankedItem]
    var limit = 5
    var unit: (Int) -> String = { "\($0)" }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.prefix(limit).enumerated()), id: \.element.id) { index, item in
                HStack(spacing: 10) {
                    Text("\(index + 1)").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(Palette.textTertiary).frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(.atlas(.subheadline))
                        if let subtitle = item.subtitle, !subtitle.isEmpty, !subtitle.contains(".") {
                            Text(subtitle).font(.caption).foregroundStyle(Palette.textSecondary)
                        }
                    }
                    Spacer()
                    Text(unit(item.count)).font(.subheadline.monospacedDigit()).foregroundStyle(Palette.textSecondary)
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .accessibilityElement(children: .combine)
                if index < min(limit, items.count) - 1 { RuleLine().padding(.leading, 42) }
            }
        }
        .cardBackground()
    }
}

struct EmptyStatNote: View {
    let text: String
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(Palette.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14).cardBackground()
    }
}

// MARK: - Sections

struct TransportStatsSection: View {
    let stats: FootprintsStats

    var body: some View {
        DetailSection(title: "Transportation") {
            VStack(spacing: 10) {
                StatTileRow(tiles: [
                    (Format.distance(km: stats.totalDistanceKm), "Total distance"),
                    (String(format: "%.1f×", stats.totalDistanceKm / 40_075), "Around Earth"),
                    (stats.timeInTransit > 0 ? Format.duration(stats.timeInTransit) : "—", "In transit"),
                ])
                if stats.journeyCount == 0 {
                    EmptyStatNote(text: "Completed journeys will appear here.")
                } else {
                    let maxDistance = TravelMode.allCases.map { stats.distanceByMode[$0] ?? 0 }.max() ?? 0
                    VStack(spacing: 14) {
                        ForEach(TravelMode.allCases) { mode in
                            let count = stats.journeysByMode[mode] ?? 0
                            BarRow(title: "\(mode.pluralTitle) · \(count)", symbol: mode.symbol, value: stats.distanceByMode[mode] ?? 0,
                                   maxValue: maxDistance, valueText: count == 0 ? "None yet" : Format.distance(km: stats.distanceByMode[mode] ?? 0), color: mode.color)
                                .opacity(count == 0 ? 0.45 : 1)
                        }
                    }
                    .padding(14)
                    .cardBackground()
                }
                if !stats.topOperators.isEmpty {
                    Text("Favorite Airlines & Operators").sectionLabelStyle().frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4).padding(.top, 6)
                    RankedList(items: stats.topOperators, unit: { Format.count($0, "trip") })
                }
                if !stats.topAirports.isEmpty {
                    Text("Most-Used Airports").sectionLabelStyle().frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4).padding(.top, 6)
                    RankedList(items: stats.topAirports, unit: { Format.count($0, "flight") })
                }
                if !stats.topStations.isEmpty {
                    Text("Most-Used Stations").sectionLabelStyle().frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4).padding(.top, 6)
                    RankedList(items: stats.topStations, unit: { Format.count($0, "train") })
                }
            }
        }
    }
}

struct StayStatsSection: View {
    let stats: FootprintsStats

    var body: some View {
        DetailSection(title: "Stays") {
            VStack(spacing: 10) {
                StatTileRow(tiles: [("\(stats.stayCount)", "Stays"), ("\(stats.uniqueStays)", "Unique"),
                                    ("\(stats.totalNights)", "Nights"), ("\(stats.stayCities)", "Cities")])
                if !stats.topBrands.isEmpty {
                    RankedList(items: stats.topBrands, limit: 3, unit: { Format.count($0, "stay") })
                }
                if !stats.stayCategories.isEmpty {
                    let maxCount = Double(stats.stayCategories.map(\.count).max() ?? 1)
                    VStack(spacing: 12) {
                        ForEach(stats.stayCategories) { item in
                            BarRow(title: item.title, value: Double(item.count), maxValue: maxCount, valueText: "\(item.count)", color: Palette.stay)
                        }
                    }
                    .padding(14).cardBackground()
                }
            }
        }
    }
}

struct PlaceStatsSection: View {
    let stats: FootprintsStats

    var body: some View {
        DetailSection(title: "Places") {
            VStack(spacing: 10) {
                StatTileRow(tiles: [("\(stats.visitCount)", "Visited"), ("\(stats.uniquePlaces)", "Unique"),
                                    ("\(stats.placeCities)", "Cities"), ("\(stats.placeCountries)", "Countries")])
                if !stats.placeCategories.isEmpty {
                    let maxCount = Double(stats.placeCategories.map(\.count).max() ?? 1)
                    VStack(spacing: 12) {
                        ForEach(stats.placeCategories) { item in
                            BarRow(title: item.title, symbol: item.subtitle, value: Double(item.count), maxValue: maxCount, valueText: "\(item.count)", color: Palette.place)
                        }
                    }
                    .padding(14).cardBackground()
                }
            }
        }
    }
}

struct DiningStatsSection: View {
    let stats: FootprintsStats

    var body: some View {
        DetailSection(title: "Dining") {
            VStack(spacing: 10) {
                StatTileRow(tiles: [("\(stats.diningCount)", "Restaurants"), ("\(stats.uniqueRestaurants)", "Unique"),
                                    ("\(stats.diningCities)", "Cities"), ("\(stats.diningCountries)", "Countries")])
                if stats.diningCount == 0 {
                    EmptyStatNote(text: "Restaurants you mark as Visited will appear here.")
                }
                if !stats.cuisines.isEmpty {
                    let maxCount = Double(stats.cuisines.map(\.count).max() ?? 1)
                    VStack(spacing: 12) {
                        ForEach(stats.cuisines.prefix(6)) { item in
                            BarRow(title: item.title, value: Double(item.count), maxValue: maxCount, valueText: "\(item.count)", color: Palette.dining)
                        }
                    }
                    .padding(14).cardBackground()
                }
                if stats.diningByYear.count > 1 {
                    let maxCount = Double(stats.diningByYear.map(\.count).max() ?? 1)
                    VStack(spacing: 12) {
                        ForEach(stats.diningByYear) { item in
                            BarRow(title: item.title, value: Double(item.count), maxValue: maxCount, valueText: Format.count(item.count, "meal"), color: Palette.dining)
                        }
                    }
                    .padding(14).cardBackground()
                }
                if !stats.favoriteRestaurants.isEmpty {
                    Text("Favorite Restaurants").sectionLabelStyle().frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4).padding(.top, 6)
                    VStack(spacing: 0) {
                        ForEach(Array(stats.favoriteRestaurants.prefix(5).enumerated()), id: \.element.id) { i, item in
                            HStack {
                                Image(systemName: "heart.fill").foregroundStyle(Palette.dining).font(.caption)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title).font(.atlas(.subheadline))
                                    Text(item.subtitle ?? "").font(.caption).foregroundStyle(Palette.textSecondary)
                                }
                                Spacer()
                                if item.value > 0 { RatingView(rating: Int(item.value)) }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .accessibilityElement(children: .combine)
                            if i < min(5, stats.favoriteRestaurants.count) - 1 { RuleLine().padding(.leading, 36) }
                        }
                    }
                    .cardBackground()
                }
            }
        }
    }
}

struct CountriesSection: View {
    let stats: FootprintsStats

    var body: some View {
        if !stats.countries.isEmpty {
            DetailSection(title: "Countries & Cities") {
                VStack(alignment: .leading, spacing: 10) {
                    FlowFlags(items: stats.countries)
                    if !stats.cities.isEmpty {
                        Text(stats.cities.map(\.title).sorted().joined(separator: " · "))
                            .font(.footnote).foregroundStyle(Palette.textSecondary)
                    }
                    if !stats.transitStops.isEmpty {
                        Label("Transit only: \(stats.transitStops.map(\.title).joined(separator: ", "))", systemImage: "arrow.triangle.swap")
                            .font(.caption).foregroundStyle(Palette.textSecondary)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardBackground()
            }
        }
    }
}

struct FlowFlags: View {
    let items: [RankedItem]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading, spacing: 8) {
            ForEach(items) { item in
                HStack(spacing: 6) {
                    Text(item.subtitle ?? "")
                    Text(item.title).font(.atlas(.subheadline)).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct TripsByYearSection: View {
    let trips: [Trip]
    let onSelect: (Trip) -> Void

    var body: some View {
        DetailSection(title: "Trip History") {
            if trips.isEmpty {
                EmptyStatNote(text: "Completed trips will be collected here.")
            } else {
                let byYear = Dictionary(grouping: trips, by: { $0.startDay.year })
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(byYear.keys.sorted(by: >), id: \.self) { year in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(String(year)).font(.atlas(.headline)).padding(.horizontal, 4)
                            PanelRows(items: byYear[year]!.sorted { $0.startDay > $1.startDay }, onSelect: onSelect) { TripListRow(trip: $0) }
                        }
                    }
                }
            }
        }
    }
}

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var confirmReset = false

    var body: some View {
        AtlasNavigationStack {
            AtlasList {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("ATLAS").font(.atlas(.largeTitle, .bold)).tracking(5)
                        Text("Your World, Your Story.").font(.system(.title3, design: .serif)).foregroundStyle(Palette.textSecondary)
                    }
                    .padding(.vertical, 6)
                }
                Section("Works Offline") {
                    Label("Maps are drawn on this device from data inside the app. Nothing is downloaded.", systemImage: "map")
                    Label("Search uses a bundled sample catalog of cities, airports, stations, hotels, places and restaurants.", systemImage: "magnifyingglass")
                }
                Section {
                    Link(destination: URL(string: "https://www.openstreetmap.org/copyright")!) {
                        Label("Streets: © OpenStreetMap contributors, available under the Open Database License", systemImage: "road.lanes")
                    }
                    Label("World map: made with Natural Earth", systemImage: "globe")
                } header: {
                    Text("Map Data")
                } footer: {
                    Text("Street data was prepared with the Protomaps basemap.")
                }
                Section("Sample Data") {
                    Label("Trips, friends, flight numbers and schedules included with ATLAS are illustrative sample data, not live or verified travel information.", systemImage: "info.circle")
                    Button("Reset Sample Data", role: .destructive) { confirmReset = true }
                }
                Section("Privacy") {
                    Label("Everything stays on this device. Nothing is shared unless you choose to share a trip.", systemImage: "lock")
                }
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Reset sample data?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Remove and Restore Samples", role: .destructive) {
                    SampleDataSeeder.removeSampleData(context: context)
                    SampleDataSeeder.seedIfNeeded(context: context)
                    dismiss()
                }
            } message: {
                Text("Sample trips and friends are recreated as new. Trips you created yourself are kept.")
            }
        }
    }
}
