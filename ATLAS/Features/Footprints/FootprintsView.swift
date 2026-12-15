import SwiftUI
import SwiftData

enum FootprintsRoute: Hashable {
    case trip(UUID)
}

/// Lifetime travel history and statistics, all computed from persisted records.
struct FootprintsView: View {
    @Environment(AppState.self) private var app
    @Query(sort: \Trip.startDayKey) private var allTrips: [Trip]
    @State private var year: Int?
    @State private var showingMap = false
    @State private var showingAbout = false

    private var myTrips: [Trip] { allTrips.filter(\.isMine) }

    var body: some View {
        let stats = FootprintsCalculator.compute(trips: myTrips, year: year, today: app.today)
        let years = FootprintsCalculator.compute(trips: myTrips, today: app.today).availableYears
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    yearPicker(years)
                    FootprintsMapCard(stats: stats) { showingMap = true }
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
                    TripsByYearSection(trips: stats.completedTrips)
                    Text("Counts include only items you've marked Completed, Stayed or Visited. Connections are listed as transit stops, not visits.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.bottom, 30)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("ATLAS Footprints")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("About ATLAS", systemImage: "info.circle") { showingAbout = true }
                }
            }
            .navigationDestination(for: FootprintsRoute.self) { route in
                switch route {
                case .trip(let id):
                    if let trip = allTrips.first(where: { $0.id == id }) {
                        TripOverviewScreen(trip: trip, mode: .pushed)
                    }
                }
            }
            .fullScreenCover(isPresented: $showingMap) {
                FootprintsFullMap(stats: stats)
            }
            .sheet(isPresented: $showingAbout) { AboutView() }
        }
        .tint(Palette.footprints)
    }

    private func yearPicker(_ years: [Int]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                yearChip("All Time", value: nil)
                ForEach(years, id: \.self) { yearChip(String($0), value: $0) }
            }
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: year)
    }

    private func yearChip(_ title: String, value: Int?) -> some View {
        let selected = year == value
        return Button { withAnimation(.snappy) { year = value } } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .foregroundStyle(selected ? .white : .primary)
                .background(selected ? AnyShapeStyle(Palette.footprints) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Map

struct FootprintsMapCard: View {
    let stats: FootprintsStats
    let onExpand: () -> Void
    @State private var controller = MapController()

    var body: some View {
        let content = MapContent(routes: MapContentBuilder.routes(for: stats.journeys), markers: [])
        ZStack(alignment: .bottomTrailing) {
            AtlasMapView(controller: controller, content: content, highlightedCountries: stats.visitedCountryCodes,
                         interactive: false, showsCountryLabels: false)
                .frame(height: 230)
                .allowsHitTesting(false)
            Button(action: onExpand) {
                Label("Explore", systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(10)
        }
        .clipShape(.rect(cornerRadius: 20, style: .continuous))
        .contentShape(.rect)
        .onTapGesture(perform: onExpand)
        .onAppear { fit(content) }
        .onChange(of: stats.journeyCount) { _, _ in fit(content) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("World map. \(stats.countryCount) countries visited.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onExpand() }
    }

    private func fit(_ content: MapContent) {
        controller.insets = EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        DispatchQueue.main.async {
            let points = content.allPoints + stats.visitedCountryCodes.flatMap { WorldAtlas.shared.shapes(for: $0).map(\.labelPoint) }
            if points.isEmpty { controller.setCamera(MapCamera(center: CGPoint(x: 0.5, y: 0.42), zoom: 0.4), animated: false) }
            else { controller.fit(points, maxZoom: 3.5, animated: false) }
        }
    }
}

struct FootprintsFullMap: View {
    let stats: FootprintsStats
    @Environment(\.dismiss) private var dismiss
    @State private var controller = MapController()
    @State private var selection: MapTarget?

    var body: some View {
        let content = MapContent(routes: MapContentBuilder.routes(for: stats.journeys), markers: [])
        ZStack(alignment: .topTrailing) {
            AtlasMapView(controller: controller, content: content, selection: selection, highlightedCountries: stats.visitedCountryCodes) { selection = $0 }
                .ignoresSafeArea()
            MapControlButton(symbol: "xmark", label: "Close") { dismiss() }
                .padding()
            if case .item(.journey(let id)) = selection, let j = stats.journeys.first(where: { $0.id == id }) {
                HStack(spacing: 12) {
                    CategoryIcon(symbol: j.mode.symbol, color: j.mode.color, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(j.title).font(.subheadline.weight(.semibold))
                        Text("\(j.routeText) · \(j.departureDay.mediumText)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(12)
                .glassEffect(.regular, in: .rect(cornerRadius: 20, style: .continuous))
                .padding()
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .onAppear {
            controller.insets = EdgeInsets(top: 80, leading: 30, bottom: 80, trailing: 30)
            DispatchQueue.main.async {
                let pts = content.allPoints + stats.visitedCountryCodes.flatMap { WorldAtlas.shared.shapes(for: $0).map(\.labelPoint) }
                if !pts.isEmpty { controller.fit(pts, maxZoom: 4, animated: false) }
            }
        }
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
                    Text(item.1)
                        .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                    Text(item.0).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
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
            Text(value).font(.title3.weight(.bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Text(valueText).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.14))
                    Capsule().fill(color.gradient).frame(width: max(6, geo.size.width * (maxValue > 0 ? value / maxValue : 0)))
                }
            }
            .frame(height: 6)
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
                    Text("\(index + 1)").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(.tertiary).frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(.subheadline.weight(.medium))
                        if let subtitle = item.subtitle, !subtitle.isEmpty, !subtitle.contains(".") {
                            Text(subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text(unit(item.count)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .accessibilityElement(children: .combine)
                if index < min(limit, items.count) - 1 { Divider().padding(.leading, 42) }
            }
        }
        .cardBackground()
    }
}

struct EmptyStatNote: View {
    let text: String
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(.secondary)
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
                            BarRow(title: "\(mode.title)s · \(count)", symbol: mode.symbol, value: stats.distanceByMode[mode] ?? 0,
                                   maxValue: maxDistance, valueText: Format.distance(km: stats.distanceByMode[mode] ?? 0), color: mode.color)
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
                                    Text(item.title).font(.subheadline.weight(.medium))
                                    Text(item.subtitle ?? "").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if item.value > 0 { RatingView(rating: Int(item.value)) }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .accessibilityElement(children: .combine)
                            if i < min(5, stats.favoriteRestaurants.count) - 1 { Divider().padding(.leading, 36) }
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
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if !stats.transitStops.isEmpty {
                        Label("Transit only: \(stats.transitStops.map(\.title).joined(separator: ", "))", systemImage: "arrow.triangle.swap")
                            .font(.caption).foregroundStyle(.secondary)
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
                    Text(item.title).font(.subheadline.weight(.medium)).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct TripsByYearSection: View {
    let trips: [Trip]

    var body: some View {
        DetailSection(title: "Trip History") {
            if trips.isEmpty {
                EmptyStatNote(text: "Completed trips will be collected here.")
            } else {
                let byYear = Dictionary(grouping: trips, by: { $0.startDay.year })
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(byYear.keys.sorted(by: >), id: \.self) { year in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(String(year)).font(.headline).padding(.horizontal, 4)
                            VStack(spacing: 0) {
                                let list = byYear[year]!.sorted { $0.startDay > $1.startDay }
                                ForEach(Array(list.enumerated()), id: \.element.id) { i, trip in
                                    NavigationLink(value: FootprintsRoute.trip(trip.id)) {
                                        HStack {
                                            TripListRow(trip: trip)
                                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                                        }
                                        .padding(.horizontal, 14).padding(.vertical, 8)
                                    }
                                    .buttonStyle(.plain)
                                    if i < list.count - 1 { Divider().padding(.leading, 66) }
                                }
                            }
                            .cardBackground()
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
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("ATLAS").font(.largeTitle.weight(.heavy)).tracking(4)
                        Text("Your World, Your Story.").font(.system(.title3, design: .serif)).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }
                Section("Works Offline") {
                    Label("Maps are drawn on-device from bundled Natural Earth data (public domain). No map tiles or network are needed.", systemImage: "map")
                    Label("Search uses a bundled sample catalog of cities, airports, stations, hotels, places and restaurants.", systemImage: "magnifyingglass")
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
