import SwiftUI
import SwiftData

/// Add or edit a flight, train, bus, drive or ferry. Times are entered in each endpoint's
/// own time zone; only origin, destination and date are required.
struct JourneyFormView: View {
    let trip: Trip
    let existing: Journey?
    let session: AddSession
    let onSaved: (ItineraryRef?) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var mode: TravelMode
    @State private var origin: PlaceChoice?
    @State private var destination: PlaceChoice?
    @State private var departure: Date
    @State private var hasDepartureTime: Bool
    @State private var arrival: Date
    @State private var hasArrival: Bool
    @State private var operatorName: String
    @State private var serviceNumber: String
    @State private var status: JourneyStatus
    @State private var aircraft: String
    @State private var cabin: String
    @State private var seat: String
    @State private var departureTerminal: String
    @State private var departureGate: String
    @State private var arrivalTerminal: String
    @State private var arrivalGate: String
    @State private var platform: String
    @State private var carriage: String
    @State private var vehicle: String
    @State private var vessel: String
    @State private var bookingReference: String
    @State private var notes: String
    @State private var waypoints: [Waypoint]
    @State private var hasActualTimes: Bool
    @State private var actualDeparture: Date
    @State private var actualArrival: Date
    @State private var addedCount = 0
    /// The journey's identity before it is saved, so the plan can be checked with it.
    @State private var draftID: UUID
    @State private var hidden: Set<String> = []
    @Environment(AppState.self) private var app

    init(trip: Trip, mode: TravelMode, existing: Journey?, session: AddSession, onSaved: @escaping (ItineraryRef?) -> Void) {
        self.trip = trip
        self.existing = existing
        self.session = session
        self.onSaved = onSaved
        let j = existing
        let originChoice = j?.origin.map(PlaceChoice.init(place:))
        let destinationChoice = j?.destination.map(PlaceChoice.init(place:))
        let tz = j?.departureTimeZone ?? .current
        let day = j?.departureDay ?? session.lastDay ?? trip.startDay
        let defaultDeparture = j?.departureTime ?? day.date(hour: 9, minute: 0, in: tz)
        _draftID = State(initialValue: j?.id ?? UUID())
        _mode = State(initialValue: j?.mode ?? mode)
        _origin = State(initialValue: originChoice ?? (mode == .drive ? session.lastCity.map { PlaceChoice(entry: $0) } : nil))
        _destination = State(initialValue: destinationChoice)
        _departure = State(initialValue: defaultDeparture)
        _hasDepartureTime = State(initialValue: j == nil ? mode != .drive : j?.departureTime != nil)
        _arrival = State(initialValue: j?.arrivalTime ?? defaultDeparture.addingTimeInterval(2 * 3600))
        _hasArrival = State(initialValue: j?.arrivalTime != nil)
        _operatorName = State(initialValue: j?.operatorName ?? "")
        _serviceNumber = State(initialValue: j?.serviceNumber ?? "")
        _status = State(initialValue: j?.status ?? .booked)
        _aircraft = State(initialValue: j?.aircraft ?? "")
        _cabin = State(initialValue: j?.cabin ?? "")
        _seat = State(initialValue: j?.seat ?? "")
        _departureTerminal = State(initialValue: j?.departureTerminal ?? "")
        _departureGate = State(initialValue: j?.departureGate ?? "")
        _arrivalTerminal = State(initialValue: j?.arrivalTerminal ?? "")
        _arrivalGate = State(initialValue: j?.arrivalGate ?? "")
        _platform = State(initialValue: j?.platform ?? "")
        _carriage = State(initialValue: j?.carriage ?? "")
        _vehicle = State(initialValue: j?.vehicle ?? "")
        _vessel = State(initialValue: j?.vessel ?? "")
        _bookingReference = State(initialValue: j?.bookingReference ?? "")
        _notes = State(initialValue: j?.notes ?? "")
        _waypoints = State(initialValue: j?.waypoints ?? [])
        _hasActualTimes = State(initialValue: j?.actualDeparture != nil || j?.actualArrival != nil)
        _actualDeparture = State(initialValue: j?.actualDeparture ?? defaultDeparture)
        _actualArrival = State(initialValue: j?.actualArrival ?? j?.arrivalTime ?? defaultDeparture.addingTimeInterval(2 * 3600))
    }

    private var originTZ: TimeZone { origin?.timeZone ?? .current }
    private var destinationTZ: TimeZone { destination?.timeZone ?? originTZ }

    private var validationMessage: String? {
        if origin == nil || destination == nil { return "Choose where the \(mode.title.lowercased()) starts and ends." }
        if let o = origin, let d = destination, o.entry.id == d.entry.id, mode != .drive { return "Origin and destination must differ." }
        if hasDepartureTime && hasArrival { return Validation.journeyTimes(departure: departure, arrival: arrival) }
        return nil
    }

    /// What saving this journey would do to the rest of the trip.
    private var warnings: [PlanWarning] {
        guard let origin, let destination, validationMessage == nil, status != .cancelled, trip.isCheckable(today: app.today) else { return [] }
        let departDay = DayKey(departure, timeZone: originTZ)
        let name = [operatorName, serviceNumber].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
        let draft = PlannedTrip.Leg(id: draftID, title: name.isEmpty ? "This \(mode.title.lowercased())" : name, mode: mode,
                                    origin: .init(origin.entry), destination: .init(destination.entry), departDay: departDay,
                                    arriveDay: hasArrival ? DayKey(arrival, timeZone: destinationTZ) : departDay,
                                    departure: hasDepartureTime ? departure : nil, arrival: hasArrival ? arrival : nil,
                                    departureTimeZone: originTZ, arrivalTimeZone: destinationTZ)
        return PlanCheck.warnings(for: draft.ref, in: trip.plannedTrip.with(draft), today: app.today)
            .filter { !hidden.contains($0.id) && !trip.hiddenWarnings.contains($0.id) }
    }

    var body: some View {
        AtlasForm {
            if existing == nil {
                Section {
                    Picker("Mode", selection: $mode) {
                        ForEach(TravelMode.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                } footer: {
                    if addedCount > 0 {
                        Label("\(Format.count(addedCount, "journey")) added. Keep going or tap Done.", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Palette.success)
                    }
                }
            }

            Section("Route") {
                PlacePickerRow(label: mode.originLabel, choice: origin, symbol: "circle") {
                    LocationSearchView(title: mode.originLabel, kinds: Set(mode.preferredEndpointKinds), near: nearHint,
                                       manualKind: manualKind) { origin = $0 }
                }
                PlacePickerRow(label: mode.destinationLabel, choice: destination, symbol: "mappin.circle") {
                    LocationSearchView(title: mode.destinationLabel, kinds: Set(mode.preferredEndpointKinds), near: origin?.coordinate ?? nearHint,
                                       manualKind: manualKind) { destination = $0 }
                }
                if let o = origin?.coordinate, let d = destination?.coordinate {
                    LabeledContent(mode == .flight ? "Great-circle distance" : "Straight-line distance",
                                   value: Format.distance(km: Geo.distanceKm(o, d)))
                        .font(.subheadline)
                }
            }

            PlanWarningSections(warnings: warnings, current: .journey(draftID)) { warning in
                withAnimation { _ = hidden.insert(warning.id) }
            }

            Section {
                DatePicker("Date", selection: $departure, displayedComponents: .date)
                Toggle("Departure Time", isOn: $hasDepartureTime.animation())
                if hasDepartureTime {
                    DatePicker("Departs", selection: $departure, displayedComponents: .hourAndMinute)
                }
                Toggle("Arrival Time", isOn: $hasArrival.animation())
                if hasArrival {
                    DatePicker("Arrives", selection: $arrival, in: departure..., displayedComponents: [.date, .hourAndMinute])
                        .environment(\.timeZone, destinationTZ)
                }
            } header: {
                Text("Schedule")
            } footer: {
                Text(scheduleFooter)
            }
            .environment(\.timeZone, originTZ)

            Section(mode == .drive ? "Vehicle" : "Service") {
                if mode == .drive {
                    TextField("Vehicle (optional)", text: $vehicle)
                    TextField("Route name (optional)", text: $serviceNumber)
                } else {
                    TextField(mode.operatorLabel, text: $operatorName)
                        .textInputAutocapitalization(.words)
                    TextField(mode.serviceLabel, text: $serviceNumber)
                        .textInputAutocapitalization(.characters)
                }
                Picker("Status", selection: $status) {
                    ForEach(JourneyStatus.allCases) { Text($0.title).tag($0) }
                }
            }

            modeDetails

            Section {
                Toggle("Record Actual Times", isOn: $hasActualTimes.animation())
                if hasActualTimes {
                    DatePicker("Actual Departure", selection: $actualDeparture, displayedComponents: [.date, .hourAndMinute])
                    DatePicker("Actual Arrival", selection: $actualArrival, displayedComponents: [.date, .hourAndMinute])
                        .environment(\.timeZone, destinationTZ)
                }
            } footer: {
                Text("Optional. Atlas doesn't fetch live status; enter actual times yourself if you want them recorded.")
            }
            .environment(\.timeZone, originTZ)

            Section("Additional Information") {
                TextField("Booking reference (private)", text: $bookingReference)
                    .textInputAutocapitalization(.characters)
                TextField("Notes", text: $notes, axis: .vertical)
                    .lineLimit(2...6)
            }

            if let validationMessage {
                Section { Label(validationMessage, systemImage: "exclamationmark.circle").foregroundStyle(Palette.warning).font(.footnote) }
            }

            if existing == nil {
                Section {
                    Button("Save & Add Another", systemImage: "plus.circle") { save(addAnother: true) }
                        .disabled(validationMessage != nil)
                }
            }
        }
        .navigationTitle(existing == nil ? "Add \(mode.title)" : "Edit \(mode.title)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(addedCount > 0 ? "Done" : "Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save(addAnother: false) }
                    .fontWeight(.semibold)
                    .disabled(validationMessage != nil)
            }
        }
        .onChange(of: origin) { old, new in
            let from = old?.timeZone ?? .current, to = new?.timeZone ?? .current
            departure = TimeMath.rezone(departure, from: from, to: to)
            actualDeparture = TimeMath.rezone(actualDeparture, from: from, to: to)
        }
        .onChange(of: destination) { old, new in
            let from = old?.timeZone ?? originTZ, to = new?.timeZone ?? originTZ
            arrival = TimeMath.rezone(arrival, from: from, to: to)
            actualArrival = TimeMath.rezone(actualArrival, from: from, to: to)
        }
        .onChange(of: hasArrival) { _, on in
            if on, arrival <= departure { arrival = TimeMath.estimatedArrival(departure: departure, mode: mode, origin: origin?.coordinate, destination: destination?.coordinate) }
        }
        .sensoryFeedback(.success, trigger: addedCount)
    }

    private var nearHint: GeoCoordinate? {
        session.lastCity?.coordinate ?? trip.destinations.first?.coordinate
    }

    private var manualKind: PlaceKind {
        switch mode {
        case .flight: .airport
        case .train: .station
        case .bus: .busStation
        case .ferry: .port
        case .drive: .other
        }
    }

    private var scheduleFooter: String {
        var parts = ["Departure times use \(origin?.entry.city ?? "the origin")'s local time (\(Format.zoneAbbreviation(originTZ, at: departure)))."]
        if hasArrival { parts.append("Arrival uses \(destination?.entry.city ?? "the destination")'s local time (\(Format.zoneAbbreviation(destinationTZ, at: arrival))).") }
        return parts.joined(separator: " ")
    }

    @ViewBuilder
    private var modeDetails: some View {
        switch mode {
        case .flight:
            Section("Flight Details") {
                TextField("Aircraft", text: $aircraft)
                TextField("Cabin", text: $cabin)
                TextField("Seat", text: $seat).textInputAutocapitalization(.characters)
                HStack {
                    TextField("Dep. Terminal", text: $departureTerminal)
                    Divider()
                    TextField("Dep. Gate", text: $departureGate)
                }
                HStack {
                    TextField("Arr. Terminal", text: $arrivalTerminal)
                    Divider()
                    TextField("Arr. Gate", text: $arrivalGate)
                }
            }
        case .train:
            Section("Train Details") {
                TextField("Platform", text: $platform)
                TextField("Carriage", text: $carriage)
                TextField("Seat", text: $seat)
            }
        case .bus:
            Section("Bus Details") {
                TextField("Seat", text: $seat)
            }
        case .ferry:
            Section("Ferry Details") {
                TextField("Vessel", text: $vessel)
                TextField("Seat or cabin", text: $seat)
            }
        case .drive:
            Section {
                ForEach(waypoints) { w in
                    Label(w.name, systemImage: "mappin")
                }
                .onDelete { waypoints.remove(atOffsets: $0) }
                .onMove { waypoints.move(fromOffsets: $0, toOffset: $1) }
                NavigationLink {
                    LocationSearchView(title: "Add Stop", kinds: [.city, .attraction, .restaurant, .accommodation],
                                       near: waypoints.last?.coordinate ?? origin?.coordinate) { choice in
                        waypoints.append(Waypoint(name: choice.name, latitude: choice.entry.lat, longitude: choice.entry.lon))
                    }
                } label: {
                    Label("Add Stop", systemImage: "plus")
                }
            } header: {
                Text("Waypoints")
            } footer: {
                Text("Stops shape the drawn route. Without them Atlas draws a straight line and labels it as such. No GPS tracking is used.")
            }
        }
    }

    private func save(addAnother: Bool) {
        guard validationMessage == nil, let origin, let destination else { return }
        let endpointKind = manualKind
        let o = origin.resolve(kind: endpointKind, in: context)
        let d = destination.resolve(kind: endpointKind, in: context)
        let journey: Journey
        if let existing {
            journey = existing
            if existing.origin?.id != o.id || existing.destination?.id != d.id { existing.storedRoute = [] }
        } else {
            journey = Journey(mode: mode, origin: o, destination: d, departureDay: DayKey(departure, timeZone: originTZ))
            journey.id = draftID
            context.insert(journey)
            journey.trip = trip
        }
        journey.mode = mode
        journey.origin = o
        journey.destination = d
        journey.departureTimeZoneID = o.timeZoneID
        journey.arrivalTimeZoneID = d.timeZoneID
        journey.departureDayKey = DayKey(departure, timeZone: originTZ).string
        journey.departureTime = hasDepartureTime ? departure : nil
        let newArrival = hasArrival ? arrival : nil
        if journey.arrivalTime != newArrival {
            // A reported delay is measured from the old schedule, so it no longer applies.
            journey.expectedArrival = nil
            journey.rescueUndo = nil
        }
        journey.arrivalTime = newArrival
        journey.actualDeparture = hasActualTimes ? actualDeparture : nil
        journey.actualArrival = hasActualTimes ? actualArrival : nil
        journey.operatorName = operatorName.trimmingCharacters(in: .whitespaces)
        journey.serviceNumber = serviceNumber.trimmingCharacters(in: .whitespaces)
        journey.status = status
        journey.aircraft = aircraft; journey.cabin = cabin; journey.seat = seat
        journey.departureTerminal = departureTerminal; journey.departureGate = departureGate
        journey.arrivalTerminal = arrivalTerminal; journey.arrivalGate = arrivalGate
        journey.platform = platform; journey.carriage = carriage
        journey.vehicle = vehicle; journey.vessel = vessel
        journey.bookingReference = bookingReference
        journey.notes = notes
        journey.waypoints = mode == .drive ? waypoints : []
        journey.refreshDistance()
        if !hidden.isEmpty { trip.hiddenWarnings.formUnion(hidden) }
        trip.touch()
        try? context.save()

        session.lastDay = journey.arrivalDay ?? journey.departureDay
        session.lastCity = destination.cityEntry
        onSaved(.journey(journey.id))

        if addAnother {
            addedCount += 1
            self.origin = destination
            self.destination = nil
            if hasArrival { departure = arrival.addingTimeInterval(2 * 3600) }
            hasArrival = false
            operatorName = ""; serviceNumber = ""; seat = ""; aircraft = ""; cabin = ""
            departureTerminal = ""; departureGate = ""; arrivalTerminal = ""; arrivalGate = ""
            platform = ""; carriage = ""; vessel = ""; bookingReference = ""; notes = ""; waypoints = []
            hasActualTimes = false
            draftID = UUID()
        } else {
            dismiss()
        }
    }
}

nonisolated enum TimeMath {
    /// Keeps the same wall-clock time when the relevant time zone changes.
    static func rezone(_ date: Date, from: TimeZone, to: TimeZone) -> Date {
        guard from != to else { return date }
        var source = Calendar(identifier: .gregorian); source.timeZone = from
        var target = Calendar(identifier: .gregorian); target.timeZone = to
        let c = source.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return target.date(from: c) ?? date
    }

    /// A rough default for the arrival picker (the user can change it).
    static func estimatedArrival(departure: Date, mode: TravelMode, origin: GeoCoordinate?, destination: GeoCoordinate?) -> Date {
        guard let origin, let destination else { return departure.addingTimeInterval(2 * 3600) }
        let km = Geo.distanceKm(origin, destination)
        let speed: Double = switch mode {
        case .flight: 780
        case .train: 160
        case .bus, .drive: 70
        case .ferry: 35
        }
        let hours = km / speed + (mode == .flight ? 0.5 : 0.15)
        let rounded = (hours * 4).rounded(.up) / 4
        return departure.addingTimeInterval(max(0.25, rounded) * 3600)
    }
}
