import SwiftUI
import SwiftData

/// Search property → dates → optional reservation details → save.
struct StayFormView: View {
    let trip: Trip
    let existing: Stay?
    let session: AddSession
    let onSaved: (ItineraryRef?) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var property: PlaceChoice?
    @State private var category: StayCategory
    @State private var checkIn: DayKey
    @State private var checkOut: DayKey
    @State private var hasCheckInTime: Bool
    @State private var checkInTime: Date
    @State private var hasCheckOutTime: Bool
    @State private var checkOutTime: Date
    @State private var status: BookingStatus
    @State private var confirmation: String
    @State private var room: String
    @State private var priceText: String
    @State private var currency: String
    @State private var notes: String
    @State private var addedCount = 0

    init(trip: Trip, existing: Stay?, session: AddSession, onSaved: @escaping (ItineraryRef?) -> Void) {
        self.trip = trip
        self.existing = existing
        self.session = session
        self.onSaved = onSaved
        let s = existing
        let tz = s?.timeZone ?? (session.lastCity.flatMap { TimeZone(identifier: $0.tz) } ?? .current)
        let start = s?.checkInDay ?? trip.defaultDay(session: session)
        let end = s?.checkOutDay ?? (trip.endDay > start ? trip.endDay : start.adding(days: 1))
        _property = State(initialValue: s?.place.map(PlaceChoice.init(place:)))
        _category = State(initialValue: s?.category ?? .hotel)
        _checkIn = State(initialValue: start)
        _checkOut = State(initialValue: end)
        _hasCheckInTime = State(initialValue: s?.checkInTime != nil)
        _checkInTime = State(initialValue: s?.checkInTime ?? TimeMath.clock(15, 0, in: tz))
        _hasCheckOutTime = State(initialValue: s?.checkOutTime != nil)
        _checkOutTime = State(initialValue: s?.checkOutTime ?? TimeMath.clock(11, 0, in: tz))
        _status = State(initialValue: s?.bookingStatus ?? .booked)
        _confirmation = State(initialValue: s?.confirmationCode ?? "")
        _room = State(initialValue: s?.roomDetails ?? "")
        _priceText = State(initialValue: s?.price.map { String(format: "%.2f", $0) } ?? "")
        _currency = State(initialValue: s?.currencyCode ?? (Locale.current.currency?.identifier ?? "USD"))
        _notes = State(initialValue: s?.notes ?? "")
    }

    private var timeZone: TimeZone { property?.timeZone ?? .current }

    private var validationMessage: String? {
        if property == nil { return "Choose a property." }
        return Validation.stayDates(checkIn: checkIn, checkOut: checkOut)
    }

    var body: some View {
        Form {
            Section {
                PlacePickerRow(label: "Property", choice: property, symbol: "bed.double") {
                    LocationSearchView(title: "Find a Stay", kinds: [.accommodation], near: anchor,
                                       suggestions: suggestions, manualKind: .accommodation,
                                       manualCategories: StayCategory.allCases.map { ($0.rawValue, $0.title) }) { choice in
                        property = choice
                        if let cat = StayCategory(rawValue: choice.entry.category ?? "") { category = cat }
                    }
                }
                Picker("Type", selection: $category) {
                    ForEach(StayCategory.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
            } footer: {
                if addedCount > 0 {
                    Label("\(Format.count(addedCount, "stay")) added.", systemImage: "checkmark.circle.fill").foregroundStyle(Palette.success)
                }
            }

            Section {
                DayKeyPicker(title: "Check-in", day: $checkIn)
                OptionalTimeRow(title: "Check-in Time", isOn: $hasCheckInTime, time: $checkInTime, timeZone: timeZone)
                DayKeyPicker(title: "Check-out", day: $checkOut)
                OptionalTimeRow(title: "Check-out Time", isOn: $hasCheckOutTime, time: $checkOutTime, timeZone: timeZone)
                LabeledContent("Nights", value: "\(max(0, checkIn.days(to: checkOut)))")
            } header: {
                Text("Dates")
            } footer: {
                Text("Dates are prefilled from your trip. Times are local to the property.")
            }

            Section {
                Picker("Status", selection: $status) {
                    ForEach(BookingStatus.allCases) { Text($0.title).tag($0) }
                }
                TextField("Confirmation number", text: $confirmation)
                    .textInputAutocapitalization(.characters)
                TextField("Room details", text: $room)
                HStack {
                    TextField("Price", text: $priceText)
                        .keyboardType(.decimalPad)
                    Divider()
                    TextField("Currency", text: $currency)
                        .textInputAutocapitalization(.characters)
                        .frame(width: 80)
                }
                TextField("Notes", text: $notes, axis: .vertical).lineLimit(2...6)
            } header: {
                Text("Reservation (optional)")
            } footer: {
                Label("Reservation details stay private on this device and are never shared.", systemImage: "lock")
            }

            ValidationRow(message: validationMessage)

            if existing == nil {
                Section {
                    Button("Save & Add Another", systemImage: "plus.circle") { save(addAnother: true) }
                        .disabled(validationMessage != nil)
                }
            }
        }
        .navigationTitle(existing == nil ? "Add Stay" : "Edit Stay")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(addedCount > 0 ? "Done" : "Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save(addAnother: false) }.fontWeight(.semibold).disabled(validationMessage != nil)
            }
        }
        .onChange(of: property) { old, new in
            let from = old?.timeZone ?? .current, to = new?.timeZone ?? .current
            checkInTime = TimeMath.rezone(checkInTime, from: from, to: to)
            checkOutTime = TimeMath.rezone(checkOutTime, from: from, to: to)
        }
        .onChange(of: checkIn) { _, new in
            if checkOut <= new { checkOut = new.adding(days: 1) }
        }
        .sensoryFeedback(.success, trigger: addedCount)
    }

    private var anchor: GeoCoordinate? { session.lastCity?.coordinate ?? trip.destinations.first?.coordinate }

    private var suggestions: [(title: String, entries: [CatalogEntry])] {
        var result: [(String, [CatalogEntry])] = []
        if let city = session.lastCity {
            result.append(("In \(city.name)", PlaceCatalog.shared.nearby(city.coordinate, kinds: [.accommodation], radiusKm: 40)))
        }
        for d in trip.destinations where d.providerID != session.lastCity?.id {
            result.append(("In \(d.name)", PlaceCatalog.shared.nearby(d.coordinate, kinds: [.accommodation], radiusKm: d.kind == "country" ? 900 : 40)))
        }
        return result.map { (title: $0.0, entries: $0.1) }
    }

    private func save(addAnother: Bool) {
        guard validationMessage == nil, let property else { return }
        let place = property.resolve(kind: .accommodation, in: context)
        if place.categoryRaw == nil { place.categoryRaw = category.rawValue }
        let stay: Stay
        if let existing {
            stay = existing
        } else {
            stay = Stay(place: place, category: category, checkIn: checkIn, checkOut: checkOut)
            context.insert(stay)
            stay.trip = trip
        }
        let tz = place.timeZone
        stay.place = place
        stay.category = category
        stay.checkInDay = checkIn
        stay.checkOutDay = checkOut
        stay.checkInTime = hasCheckInTime ? TimeMath.combine(checkIn, time: checkInTime, in: tz) : nil
        stay.checkOutTime = hasCheckOutTime ? TimeMath.combine(checkOut, time: checkOutTime, in: tz) : nil
        stay.bookingStatus = status
        stay.confirmationCode = confirmation
        stay.roomDetails = room
        stay.price = Double(priceText.replacingOccurrences(of: ",", with: "."))
        stay.currencyCode = currency.uppercased()
        stay.notes = notes
        trip.touch()
        try? context.save()

        session.lastDay = checkIn
        session.lastCity = property.cityEntry
        onSaved(.stay(stay.id))
        if addAnother {
            addedCount += 1
            self.property = nil
            checkIn = checkOut
            checkOut = trip.endDay > checkIn ? trip.endDay : checkIn.adding(days: 1)
            confirmation = ""; room = ""; priceText = ""; notes = ""
        } else {
            dismiss()
        }
    }
}
