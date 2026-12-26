import SwiftUI
import SwiftData

/// Search → select place → date → optional time → save.
struct VisitFormView: View {
    let trip: Trip
    let existing: Visit?
    let session: AddSession
    let onSaved: (ItineraryRef?) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var place: PlaceChoice?
    @State private var day: DayKey
    @State private var hasTime: Bool
    @State private var time: Date
    @State private var status: VisitStatus
    @State private var notes: String
    @State private var addedCount = 0

    init(trip: Trip, existing: Visit?, session: AddSession, onSaved: @escaping (ItineraryRef?) -> Void) {
        self.trip = trip
        self.existing = existing
        self.session = session
        self.onSaved = onSaved
        let v = existing
        let tz = v?.timeZone ?? (session.lastCity.flatMap { TimeZone(identifier: $0.tz) } ?? .current)
        _place = State(initialValue: v?.place.map(PlaceChoice.init(place:)))
        _day = State(initialValue: v?.day ?? trip.defaultDay(session: session))
        _hasTime = State(initialValue: v?.time != nil)
        _time = State(initialValue: v?.time ?? TimeMath.clock(10, 0, in: tz))
        _status = State(initialValue: v?.status ?? .planned)
        _notes = State(initialValue: v?.notes ?? "")
    }

    var body: some View {
        AtlasForm {
            Section {
                PlacePickerRow(label: "Place", choice: place, symbol: "building.columns") {
                    LocationSearchView(title: "Find a Place", kinds: [.attraction], near: anchor,
                                       suggestions: suggestions, manualKind: .attraction,
                                       manualCategories: AttractionCategory.allCases.map { ($0.rawValue, $0.title) }) { place = $0 }
                }
            } footer: {
                if addedCount > 0 {
                    Label("\(Format.count(addedCount, "place")) added.", systemImage: "checkmark.circle.fill").foregroundStyle(Palette.success)
                }
            }
            Section("When") {
                DayKeyPicker(title: "Date", day: $day)
                OptionalTimeRow(title: "Specific Time", isOn: $hasTime, time: $time, timeZone: place?.timeZone ?? .current)
            }
            Section {
                Picker("Status", selection: $status) {
                    ForEach(VisitStatus.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                TextField("Notes", text: $notes, axis: .vertical).lineLimit(2...6)
            }
            ValidationRow(message: place == nil ? "Choose a place." : nil)
            if existing == nil {
                Section {
                    Button("Save & Add Another", systemImage: "plus.circle") { save(addAnother: true) }.disabled(place == nil)
                }
            }
        }
        .navigationTitle(existing == nil ? "Add Place" : "Edit Place")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(addedCount > 0 ? "Done" : "Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save(addAnother: false) }.fontWeight(.semibold).disabled(place == nil)
            }
        }
        .onChange(of: place) { old, new in
            time = TimeMath.rezone(time, from: old?.timeZone ?? .current, to: new?.timeZone ?? .current)
        }
        .sensoryFeedback(.success, trigger: addedCount)
    }

    private var anchor: GeoCoordinate? { session.lastCity?.coordinate ?? trip.searchAnchor }

    private var suggestions: [(title: String, entries: [CatalogEntry])] {
        var result: [(title: String, entries: [CatalogEntry])] = []
        if let city = session.lastCity {
            result.append((title: "In \(city.name)", entries: PlaceCatalog.shared.nearby(city.coordinate, kinds: [.attraction], radiusKm: 50)))
        }
        for stay in trip.stays {
            guard let p = stay.place, p.city != session.lastCity?.name else { continue }
            if result.contains(where: { $0.title == "Near \(p.city)" }) { continue }
            result.append((title: "Near \(p.city)", entries: PlaceCatalog.shared.nearby(p.coordinate, kinds: [.attraction], radiusKm: 50)))
        }
        return result
    }

    private func save(addAnother: Bool) {
        guard let place else { return }
        let resolved = place.resolve(kind: .attraction, in: context)
        let visit: Visit
        if let existing {
            visit = existing
        } else {
            visit = Visit(place: resolved, day: day)
            context.insert(visit)
            visit.trip = trip
        }
        visit.place = resolved
        visit.day = day
        visit.time = hasTime ? TimeMath.combine(day, time: time, in: resolved.timeZone) : nil
        visit.status = status
        visit.notes = notes
        trip.touch()
        try? context.save()

        session.lastDay = day
        session.lastCity = place.cityEntry
        onSaved(.visit(visit.id))
        if addAnother {
            addedCount += 1
            self.place = nil
            notes = ""
            hasTime = false
        } else {
            dismiss()
        }
    }
}
