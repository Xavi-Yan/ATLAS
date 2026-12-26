import SwiftUI
import SwiftData

/// Search restaurant → select → date/time → optional reservation → add to trip.
struct DiningFormView: View {
    let trip: Trip
    let existing: DiningVisit?
    let session: AddSession
    let onSaved: (ItineraryRef?) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var restaurant: PlaceChoice?
    @State private var day: DayKey
    @State private var hasTime: Bool
    @State private var time: Date
    @State private var status: VisitStatus
    @State private var hasParty: Bool
    @State private var partySize: Int
    @State private var reference: String
    @State private var priceLevel: Int
    @State private var rating: Int?
    @State private var dishes: String
    @State private var notes: String
    @State private var isFavorite: Bool
    @State private var addedCount = 0

    init(trip: Trip, existing: DiningVisit?, session: AddSession, onSaved: @escaping (ItineraryRef?) -> Void) {
        self.trip = trip
        self.existing = existing
        self.session = session
        self.onSaved = onSaved
        let d = existing
        let tz = d?.timeZone ?? (session.lastCity.flatMap { TimeZone(identifier: $0.tz) } ?? .current)
        _restaurant = State(initialValue: d?.place.map(PlaceChoice.init(place:)))
        _day = State(initialValue: d?.day ?? trip.defaultDay(session: session))
        _hasTime = State(initialValue: d == nil ? true : d?.time != nil)
        _time = State(initialValue: d?.time ?? TimeMath.clock(19, 0, in: tz))
        _status = State(initialValue: d?.status ?? .planned)
        _hasParty = State(initialValue: d?.partySize != nil)
        _partySize = State(initialValue: d?.partySize ?? 2)
        _reference = State(initialValue: d?.reservationReference ?? "")
        _priceLevel = State(initialValue: d?.priceLevel ?? 0)
        _rating = State(initialValue: d?.rating)
        _dishes = State(initialValue: d?.favoriteDishes.joined(separator: ", ") ?? "")
        _notes = State(initialValue: d?.notes ?? "")
        _isFavorite = State(initialValue: d?.isFavorite ?? false)
    }

    var body: some View {
        AtlasForm {
            Section {
                PlacePickerRow(label: "Restaurant", choice: restaurant, symbol: "fork.knife") {
                    LocationSearchView(title: "Find a Restaurant", kinds: [.restaurant], near: anchor,
                                       suggestions: suggestions, manualKind: .restaurant,
                                       manualCategories: DiningCategory.allCases.map { ($0.rawValue, $0.title) }) { restaurant = $0 }
                }
            } footer: {
                if addedCount > 0 {
                    Label("\(Format.count(addedCount, "restaurant")) added.", systemImage: "checkmark.circle.fill").foregroundStyle(Palette.success)
                } else {
                    Text("Search by name, cuisine or city, or pick from places near your stays.")
                }
            }

            Section("When") {
                DayKeyPicker(title: "Date", day: $day)
                OptionalTimeRow(title: "Time", isOn: $hasTime, time: $time, timeZone: restaurant?.timeZone ?? .current)
                Picker("Status", selection: $status) {
                    ForEach(VisitStatus.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Toggle("Party Size", isOn: $hasParty.animation())
                if hasParty {
                    Stepper("\(partySize) \(partySize == 1 ? "guest" : "guests")", value: $partySize, in: 1...30)
                }
                TextField("Reservation reference (private)", text: $reference)
                    .textInputAutocapitalization(.characters)
                Picker("Price", selection: $priceLevel) {
                    Text("Not set").tag(0)
                    ForEach(1...4, id: \.self) { Text(String(repeating: "$", count: $0)).tag($0) }
                }
            } header: {
                Text("Reservation (optional)")
            }

            Section("Experience") {
                if status == .visited {
                    LabeledContent("Rating") { RatingPicker(rating: $rating) }
                    Toggle("Favorite", isOn: $isFavorite)
                }
                TextField("Favorite dishes, separated by commas", text: $dishes, axis: .vertical).lineLimit(1...4)
                TextField("Notes", text: $notes, axis: .vertical).lineLimit(2...6)
            }

            ValidationRow(message: restaurant == nil ? "Choose a restaurant." : nil)

            if existing == nil {
                Section {
                    Button("Save & Add Another", systemImage: "plus.circle") { save(addAnother: true) }.disabled(restaurant == nil)
                }
            }
        }
        .navigationTitle(existing == nil ? "Add Restaurant" : "Edit Restaurant")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(addedCount > 0 ? "Done" : "Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(existing == nil ? "Add" : "Save") { save(addAnother: false) }.fontWeight(.semibold).disabled(restaurant == nil)
            }
        }
        .onChange(of: restaurant) { old, new in
            time = TimeMath.rezone(time, from: old?.timeZone ?? .current, to: new?.timeZone ?? .current)
        }
        .sensoryFeedback(.success, trigger: addedCount)
    }

    private var anchor: GeoCoordinate? { session.lastCity?.coordinate ?? trip.searchAnchor }

    /// Restaurants near saved accommodations and near planned places.
    private var suggestions: [(title: String, entries: [CatalogEntry])] {
        var result: [(title: String, entries: [CatalogEntry])] = []
        var seen = Set<String>()
        func add(_ title: String, _ entries: [CatalogEntry]) {
            let fresh = entries.filter { seen.insert($0.id).inserted }
            if !fresh.isEmpty { result.append((title: title, entries: fresh)) }
        }
        for stay in trip.stays.sorted(by: { $0.checkInDay < $1.checkInDay }) {
            guard let p = stay.place else { continue }
            add("Near \(p.name)", PlaceCatalog.shared.nearby(p.coordinate, kinds: [.restaurant], radiusKm: 4, limit: 8))
        }
        for visit in trip.visits.sorted(by: { $0.day < $1.day }).prefix(8) {
            guard let p = visit.place else { continue }
            add("Near \(p.name)", PlaceCatalog.shared.nearby(p.coordinate, kinds: [.restaurant], radiusKm: 2, limit: 5))
        }
        if let city = session.lastCity {
            add("In \(city.name)", PlaceCatalog.shared.nearby(city.coordinate, kinds: [.restaurant], radiusKm: 40))
        }
        for d in trip.destinations {
            add("In \(d.name)", PlaceCatalog.shared.nearby(d.coordinate, kinds: [.restaurant], radiusKm: d.kind == "country" ? 900 : 40))
        }
        return result
    }

    private func save(addAnother: Bool) {
        guard let restaurant else { return }
        let place = restaurant.resolve(kind: .restaurant, in: context)
        let dining: DiningVisit
        if let existing {
            dining = existing
        } else {
            dining = DiningVisit(place: place, day: day)
            context.insert(dining)
            dining.trip = trip
        }
        dining.place = place
        dining.day = day
        dining.time = hasTime ? TimeMath.combine(day, time: time, in: place.timeZone) : nil
        dining.status = status
        dining.partySize = hasParty ? partySize : nil
        dining.reservationReference = reference
        dining.priceLevel = priceLevel == 0 ? nil : priceLevel
        dining.rating = status == .visited ? rating : dining.rating
        dining.isFavorite = status == .visited ? isFavorite : dining.isFavorite
        dining.favoriteDishes = dishes.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        dining.notes = notes
        trip.touch()
        try? context.save()

        session.lastDay = day
        session.lastCity = restaurant.cityEntry
        onSaved(.dining(dining.id))
        if addAnother {
            addedCount += 1
            self.restaurant = nil
            reference = ""; dishes = ""; notes = ""; rating = nil; isFavorite = false
        } else {
            dismiss()
        }
    }
}
