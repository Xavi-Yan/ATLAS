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
    @State private var hasRule: Bool
    @State private var ruleTime: Date
    @State private var ruleLine: String
    @State private var addedCount = 0
    /// The stay's identity before it is saved, so the plan can be checked with it.
    @State private var draftID: UUID
    @State private var hidden: Set<String> = []
    @State private var isPasting = false
    @Environment(AppState.self) private var app

    /// `nights` starts a new stay with nights that have none.
    init(trip: Trip, existing: Stay?, nights: PlanWarning.Nights? = nil, session: AddSession, onSaved: @escaping (ItineraryRef?) -> Void) {
        self.trip = trip
        self.existing = existing
        self.session = session
        self.onSaved = onSaved
        let s = existing
        let tz = s?.timeZone ?? (session.lastCity.flatMap { TimeZone(identifier: $0.tz) } ?? .current)
        let start = s?.checkInDay ?? nights?.checkIn ?? trip.defaultDay(session: session)
        let end = s?.checkOutDay ?? nights?.checkOut ?? (trip.endDay > start ? trip.endDay : start.adding(days: 1))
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
        _draftID = State(initialValue: s?.id ?? UUID())
        let rule = s?.arrivalRule
        _hasRule = State(initialValue: rule != nil)
        _ruleTime = State(initialValue: TimeMath.clock((rule?.minutes ?? 22 * 60) / 60 % 24, (rule?.minutes ?? 0) % 60, in: tz))
        _ruleLine = State(initialValue: rule?.line ?? "")
    }

    private var timeZone: TimeZone { property?.timeZone ?? .current }

    private var validationMessage: String? {
        if property == nil { return "Choose a property." }
        return Validation.stayDates(checkIn: checkIn, checkOut: checkOut)
    }

    private var arrivalRule: ArrivalRule? {
        guard hasRule else { return nil }
        let (h, m) = TimeMath.hourMinute(of: ruleTime, in: timeZone)
        // A time before 6 AM belongs to the night after check-in.
        return ArrivalRule(minutes: h * 60 + m + (h < 6 ? 24 * 60 : 0), line: ruleLine.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// What saving this stay would do to the rest of the trip.
    private var warnings: [PlanWarning] {
        guard let property, validationMessage == nil, status != .cancelled, trip.isCheckable(today: app.today) else { return [] }
        let draft = PlannedTrip.Stay(id: draftID, symbol: category.symbol, spot: .init(property.entry), checkIn: checkIn, checkOut: checkOut,
                                     timeZone: timeZone, arrivalRule: arrivalRule)
        return PlanCheck.warnings(for: draft.ref, in: trip.plannedTrip.with(draft), today: app.today)
            .filter { !hidden.contains($0.id) && !trip.hiddenWarnings.contains($0.id) }
    }

    var body: some View {
        AtlasForm {
            pasteSection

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

            PlanWarningSections(warnings: warnings, current: .stay(draftID)) { fix in
                withAnimation { if fix.edge == .checkIn { checkIn = fix.day } else { checkOut = fix.day } }
            } onHide: { warning in
                withAnimation { _ = hidden.insert(warning.id) }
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
                Toggle("Late-Arrival Rule", isOn: $hasRule.animation())
                if hasRule {
                    DatePicker("After", selection: $ruleTime, displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, timeZone)
                    TextField("What the hotel says", text: $ruleLine, axis: .vertical).lineLimit(1...4)
                }
            } footer: {
                Text("If you'd arrive later than this, Atlas reminds you to tell the hotel.")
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
            ruleTime = TimeMath.rezone(ruleTime, from: from, to: to)
        }
        .sheet(isPresented: $isPasting) {
            BookingPasteView(session: BookingSession(trip: trip, labeler: OnDeviceBookingLabeler()), onUse: use)
        }
        .onChange(of: checkIn) { _, new in
            if checkOut <= new { checkOut = new.adding(days: 1) }
        }
        .sensoryFeedback(.success, trigger: addedCount)
    }

    @ViewBuilder private var pasteSection: some View {
        if let reason = RescueAI.unavailableReason {
            if existing == nil {
                Section { Label("Pasting a confirmation needs Apple Intelligence. \(reason)", systemImage: "apple.intelligence").font(.footnote).foregroundStyle(Palette.textSecondary) }
            }
        } else {
            Section {
                Button("Paste Confirmation", systemImage: "apple.intelligence") { isPasting = true }
            } footer: {
                Text("Fills in the hotel, dates and late-arrival rule from the hotel's message.")
            }
        }
    }

    /// Fills in the form. Times are set in the current zone; choosing the property moves them to its own.
    private func use(_ facts: BookingFacts) {
        let tz = timeZone
        withAnimation {
            if let time = facts.checkInTime { hasCheckInTime = true; checkInTime = TimeMath.clock(time.value / 60, time.value % 60, in: tz) }
            if let time = facts.checkOutTime { hasCheckOutTime = true; checkOutTime = TimeMath.clock(time.value / 60, time.value % 60, in: tz) }
            if let rule = facts.arrivalRule {
                hasRule = true
                ruleTime = TimeMath.clock(rule.minutes / 60 % 24, rule.minutes % 60, in: tz)
                ruleLine = rule.line
            }
            if let day = facts.checkIn { checkIn = day.value }
            if let day = facts.checkOut { checkOut = day.value }
            if let hotel = facts.hotel {
                property = PlaceChoice(entry: hotel.value)
                if let type = StayCategory(rawValue: hotel.value.category ?? "") { category = type }
            }
        }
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
            stay.id = draftID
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
        stay.arrivalRule = arrivalRule
        if !hidden.isEmpty { trip.hiddenWarnings.formUnion(hidden) }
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
            hasRule = false; ruleLine = ""; draftID = UUID()
        } else {
            dismiss()
        }
    }
}
