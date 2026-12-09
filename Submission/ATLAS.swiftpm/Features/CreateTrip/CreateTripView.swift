import SwiftUI
import SwiftData

/// Add Trip: one native sheet, no wizard. Only a destination and dates are needed.
struct CreateTripView: View {
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var model = TripDraft()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(model.destinations) { d in
                        HStack(spacing: 12) {
                            Text(Format.flag(d.countryCode)).font(.title3)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(d.name)
                                Text(d.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { model.destinations.remove(atOffsets: $0) }
                    NavigationLink {
                        LocationSearchView(title: "Destination", kinds: [.city, .country]) { choice in
                            model.add(choice.entry.destination)
                        }
                    } label: {
                        Label(model.destinations.isEmpty ? "Search city, country or region" : "Add Another Destination",
                              systemImage: model.destinations.isEmpty ? "magnifyingglass" : "plus")
                    }
                } header: {
                    Text("Where are you going?")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                        .textCase(nil)
                        .padding(.bottom, 4)
                }

                Section("Dates") {
                    DayKeyPicker(title: "Start", day: $model.start)
                    DayKeyPicker(title: "End", day: $model.end)
                    if let error = model.dateError {
                        Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.orange).font(.footnote)
                    } else {
                        LabeledContent("Length", value: Format.count(model.start.days(to: model.end) + 1, "day"))
                    }
                }

                Section {
                    TextField("Trip Name", text: model.nameBinding, prompt: Text(model.suggestedName))
                        .textInputAutocapitalization(.words)
                    Picker("Purpose", selection: $model.purpose) {
                        ForEach(TripPurpose.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Details")
                } footer: {
                    Text("You can add flights, trains, stays, places and restaurants after creating the trip.")
                }
            }
            .navigationTitle("Add Trip")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: create) {
                    Text("Create Trip")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .disabled(!model.isValid)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .background(.bar)
            }
        }
        .interactiveDismissDisabled(!model.destinations.isEmpty)
    }

    private func create() {
        guard let trip = model.makeTrip() else { return }
        context.insert(trip)
        try? context.save()
        app.show(trip: trip)
        dismiss()
    }
}

/// Create Trip form state and validation (kept separate from the view for testing).
@Observable
final class TripDraft {
    var destinations: [TripDestination] = [] {
        didSet { if !nameEdited { name = suggestedName } }
    }
    var start: DayKey
    var end: DayKey
    var name = ""
    var nameEdited = false
    var purpose: TripPurpose = .personal

    init(today: DayKey = .today()) {
        start = today.adding(days: 14)
        end = today.adding(days: 20)
    }

    func add(_ destination: TripDestination) {
        guard !destinations.contains(where: { $0.providerID != nil && $0.providerID == destination.providerID }) else { return }
        destinations.append(destination)
    }

    var dateError: String? { Validation.tripDates(start: start, end: end) }

    var suggestedName: String {
        guard let first = destinations.first else { return "New Trip" }
        let countries = Set(destinations.map(\.countryCode))
        if destinations.count == 1 { return "\(first.name) Trip" }
        if countries.count == 1 { return "\(first.country) Trip" }
        if destinations.count == 2 { return "\(destinations[0].name) & \(destinations[1].name)" }
        return "\(first.name) & More"
    }

    var resolvedName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? suggestedName : trimmed
    }

    var isValid: Bool { !destinations.isEmpty && dateError == nil }

    var nameBinding: Binding<String> {
        Binding(get: { self.name }, set: { self.name = $0; self.nameEdited = true })
    }

    func makeTrip() -> Trip? {
        guard isValid else { return nil }
        return Trip(name: resolvedName, start: start, end: end, purpose: purpose, destinations: destinations)
    }
}

/// Edit a trip's name, dates, purpose, destinations and notes.
struct EditTripView: View {
    @Bindable var trip: Trip
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var name = ""
    @State private var start = DayKey.today()
    @State private var end = DayKey.today()
    @State private var purpose: TripPurpose = .personal
    @State private var destinations: [TripDestination] = []
    @State private var notes = ""
    @State private var loaded = false

    var body: some View {
        Form {
            Section("Name") {
                TextField("Trip Name", text: $name)
            }
            Section("Destinations") {
                ForEach(destinations) { d in
                    Label("\(Format.flag(d.countryCode))  \(d.name)", systemImage: "mappin").labelStyle(.titleOnly)
                }
                .onDelete { destinations.remove(atOffsets: $0) }
                NavigationLink {
                    LocationSearchView(title: "Destination", kinds: [.city, .country]) { destinations.append($0.entry.destination) }
                } label: {
                    Label("Add Destination", systemImage: "plus")
                }
            }
            Section {
                DayKeyPicker(title: "Start", day: $start)
                DayKeyPicker(title: "End", day: $end)
            } header: {
                Text("Dates")
            } footer: {
                if let error = Validation.tripDates(start: start, end: end) {
                    Text(error).foregroundStyle(.orange)
                } else if outsideCount > 0 {
                    Text("\(Format.count(outsideCount, "item")) will fall outside these dates. They stay in the itinerary.")
                }
            }
            Section("Purpose") {
                Picker("Purpose", selection: $purpose) {
                    ForEach(TripPurpose.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section("Notes") {
                TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...8)
            }
        }
        .navigationTitle("Edit Trip")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .fontWeight(.semibold)
                    .disabled(Validation.tripDates(start: start, end: end) != nil || Validation.tripName(name) != nil)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            name = trip.name; start = trip.startDay; end = trip.endDay
            purpose = trip.purpose; destinations = trip.destinations; notes = trip.notes
        }
    }

    private var outsideCount: Int {
        let days = trip.journeys.map(\.departureDay) + trip.visits.map(\.day) + trip.diningVisits.map(\.day) + trip.stays.map(\.checkInDay)
        return days.filter { $0 < start || $0 > end }.count
    }

    private func save() {
        trip.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        trip.startDay = start
        trip.endDay = end
        trip.purpose = purpose
        trip.destinations = destinations
        trip.notes = notes
        trip.touch()
        try? context.save()
        dismiss()
    }
}
