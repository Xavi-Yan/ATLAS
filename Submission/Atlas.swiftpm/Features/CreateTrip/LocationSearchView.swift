import SwiftUI
import SwiftData

/// A location chosen in a form: a catalog entry, an existing place, or a manual entry.
struct PlaceChoice: Equatable {
    var entry: CatalogEntry
    var existing: Place?
    var isManual = false

    static func == (a: PlaceChoice, b: PlaceChoice) -> Bool {
        a.entry == b.entry && a.existing?.id == b.existing?.id && a.isManual == b.isManual
    }

    init(entry: CatalogEntry, existing: Place? = nil, isManual: Bool = false) {
        self.entry = entry
        self.existing = existing
        self.isManual = isManual
    }

    init(place: Place) {
        self.init(entry: PlaceResolver.entry(for: place), existing: place)
    }

    var name: String { entry.name }
    var timeZone: TimeZone { TimeZone(identifier: entry.tz) ?? .current }
    var coordinate: GeoCoordinate { entry.coordinate }

    /// Returns a persistent, de-duplicated Place.
    func resolve(kind: PlaceKind, in context: ModelContext) -> Place {
        if let existing { return existing }
        if isManual {
            return PlaceResolver.manualPlace(name: entry.name, kind: kind, category: entry.category, city: entry,
                                             coordinate: entry.coordinate, cuisine: entry.cuisine, in: context)
        }
        return PlaceResolver.place(for: entry, in: context)
    }

    /// City-level entry for remembering "the current city" between additions.
    var cityEntry: CatalogEntry? {
        if entry.placeKind == .city { return entry }
        return PlaceCatalog.shared.search(entry.city, kinds: [.city], limit: 1).first
            ?? PlaceCatalog.shared.nearestCity(to: entry.coordinate)
    }
}

/// Searchable list over the bundled offline catalog, with suggestions and manual entry.
struct LocationSearchView: View {
    let title: String
    let kinds: Set<PlaceKind>?
    var near: GeoCoordinate? = nil
    var suggestions: [(title: String, entries: [CatalogEntry])] = []
    /// When set, "Add manually" creates a place of this kind.
    var manualKind: PlaceKind? = nil
    var manualCategories: [(id: String, title: String)] = []
    let onPick: (PlaceChoice) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        let results = PlaceCatalog.shared.search(query, kinds: kinds, near: near, limit: 50)
        AtlasList {
            if let manualKind {
                Section {
                    NavigationLink {
                        ManualPlaceView(kind: manualKind, initialName: query, categories: manualCategories, near: near) { choice in
                            onPick(choice)
                            dismiss()
                        }
                    } label: {
                        Label(query.isEmpty ? "Add a place manually" : "Add “\(query)” manually", systemImage: "square.and.pencil")
                    }
                }
            }
            if query.isEmpty {
                ForEach(Array(suggestions.enumerated()), id: \.offset) { _, section in
                    if !section.entries.isEmpty {
                        Section(section.title) {
                            ForEach(section.entries) { entry in row(entry) }
                        }
                    }
                }
                if suggestions.allSatisfy({ $0.entries.isEmpty }) {
                    Section(near == nil ? "Popular" : "Nearby") {
                        ForEach(near == nil ? diverse(results) : Array(results.prefix(20))) { entry in row(entry) }
                    }
                }
            } else if results.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                Section("Results") {
                    ForEach(results) { entry in row(entry) }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
        .searchFocused($searchFocused)
        .task {
            // Open straight into typing, like the system's own location pickers.
            try? await Task.sleep(for: .milliseconds(350))
            searchFocused = true
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ entry: CatalogEntry) -> some View {
        Button {
            onPick(PlaceChoice(entry: entry))
            dismiss()
        } label: {
            HStack(spacing: 12) {
                CategoryIcon(symbol: entry.symbol, color: color(for: entry), size: 30, filled: false)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.name).foregroundStyle(Palette.text)
                    Text(entry.subtitle).font(.caption).foregroundStyle(Palette.textSecondary)
                }
                Spacer()
                if entry.placeKind == .country || entry.placeKind == .city {
                    Text(Format.flag(entry.countryCode))
                }
            }
        }
        .tint(.primary)
        .accessibilityLabel("\(entry.name), \(entry.subtitle)")
    }

    /// One suggestion per country so "Popular" isn't twenty cities from the same place.
    private func diverse(_ entries: [CatalogEntry]) -> [CatalogEntry] {
        var seen = Set<String>()
        return Array(entries.filter { seen.insert($0.countryCode).inserted }.prefix(20))
    }

    private func color(for entry: CatalogEntry) -> Color {
        switch entry.placeKind {
        case .airport: Palette.flight
        case .station: Palette.train
        case .busStation: Palette.road
        case .port: Palette.ferry
        case .accommodation: Palette.stay
        case .attraction: Palette.place
        case .restaurant: Palette.dining
        default: Palette.accent
        }
    }
}

/// Manual entry for a place that isn't in the catalog. It is positioned at its city.
struct ManualPlaceView: View {
    let kind: PlaceKind
    let initialName: String
    let categories: [(id: String, title: String)]
    var near: GeoCoordinate?
    let onDone: (PlaceChoice) -> Void

    @State private var name = ""
    @State private var city: CatalogEntry?
    @State private var category = ""
    @State private var cuisine = ""

    var body: some View {
        AtlasForm {
            Section {
                TextField("Name", text: $name)
                    .textInputAutocapitalization(.words)
                NavigationLink {
                    LocationSearchView(title: "City", kinds: [.city], near: near) { city = $0.entry }
                } label: {
                    LabeledContent("City", value: city?.name ?? "Choose")
                }
                if !categories.isEmpty {
                    Picker("Category", selection: $category) {
                        ForEach(categories, id: \.id) { Text($0.title).tag($0.id) }
                    }
                }
                if kind == .restaurant {
                    TextField("Cuisine (optional)", text: $cuisine)
                }
            } footer: {
                Text("The place is shown at the centre of its city on the map. Offline mode can't look up exact addresses.")
            }
        }
        .navigationTitle("Manual Entry")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Use") {
                    guard let city else { return }
                    var entry = city
                    entry.id = "manual-\(UUID().uuidString)"
                    entry.kind = kind.rawValue
                    entry.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    entry.city = city.name
                    entry.category = category.isEmpty ? nil : category
                    entry.cuisine = cuisine.isEmpty ? nil : cuisine
                    entry.code = nil
                    onDone(PlaceChoice(entry: entry, isManual: true))
                }
                .disabled(city == nil || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onAppear {
            if name.isEmpty { name = initialName }
            if category.isEmpty { category = categories.first?.id ?? "" }
            if city == nil, let near { city = PlaceCatalog.shared.nearestCity(to: near) }
        }
    }
}

/// A form row that opens location search.
struct PlacePickerRow: View {
    let label: String
    let choice: PlaceChoice?
    let symbol: String
    let destination: () -> LocationSearchView

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).foregroundStyle(Palette.textSecondary).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.caption).foregroundStyle(Palette.textSecondary)
                    if let choice {
                        Text(choice.entry.code.map { "\($0) · \(choice.name)" } ?? choice.name)
                            .foregroundStyle(Palette.text)
                    } else {
                        Text("Choose").foregroundStyle(Palette.accent)
                    }
                }
            }
        }
    }
}
