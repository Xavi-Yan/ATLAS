import SwiftUI
import SwiftData

/// Trip tab: the current or next trip, or a polished empty state.
struct TripHomeView: View {
    @Environment(AppState.self) private var app
    @Query(sort: \Trip.startDayKey) private var trips: [Trip]

    var body: some View {
        let selection = TripSelector.select(from: trips, manualID: app.manualTripID, today: app.today)
        NavigationStack {
            if let trip = selection.trip {
                TripOverviewScreen(trip: trip, mode: .home(selection))
                    .id(trip.id)
            } else {
                NoTripView(hasPastTrips: trips.contains { $0.isMine })
            }
        }
    }
}

struct NoTripView: View {
    let hasPastTrips: Bool
    @Environment(AppState.self) private var app
    @State private var map = MapController()
    @State private var showingPicker = false

    var body: some View {
        ZStack(alignment: .bottom) {
            AtlasMapView(controller: map, content: MapContent(), interactive: true)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                Text("NO UPCOMING TRIPS")
                    .font(.caption.weight(.bold)).foregroundStyle(.secondary).tracking(0.6)
                Text("Where to next?")
                    .font(.title.weight(.bold))
                Text("Create a trip to bring flights, trains, stays, places and restaurants together on one map and one timeline.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button {
                    app.isCreatingTrip = true
                } label: {
                    Label("Add Trip", systemImage: "plus")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                if hasPastTrips {
                    Button("Browse Past Trips") { showingPicker = true }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(20)
            .background(Color(.systemBackground), in: .rect(cornerRadius: Metrics.sheetCorner, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showingPicker) { TripPickerView() }
    }
}

/// Lets the user choose any trip, including past ones, or return to automatic selection.
struct TripPickerView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Trip.startDayKey) private var trips: [Trip]

    var body: some View {
        let groups = TripSelector.grouped(trips, today: app.today)
        NavigationStack {
            List {
                Section {
                    Button {
                        app.manualTripID = nil
                        dismiss()
                    } label: {
                        HStack {
                            Label("Automatic", systemImage: "wand.and.stars")
                            Spacer()
                            if app.manualTripID == nil { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                        }
                    }
                } footer: {
                    Text("Shows your current trip, or the next one if you're not traveling.")
                }
                section("Current", groups.active)
                section("Upcoming", groups.upcoming)
                section("Past", groups.past)
            }
            .navigationTitle("Your Trips")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("New Trip", systemImage: "plus") {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { app.isCreatingTrip = true }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private func section(_ title: String, _ trips: [Trip]) -> some View {
        if !trips.isEmpty {
            Section(title) {
                ForEach(trips) { trip in
                    Button {
                        app.manualTripID = trip.id
                        dismiss()
                    } label: {
                        TripListRow(trip: trip, isSelected: app.manualTripID == trip.id)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct TripListRow: View {
    let trip: Trip
    var isSelected = false

    var body: some View {
        HStack(spacing: 12) {
            Text(trip.primaryCountryCode.map(Format.flag) ?? "🗺️")
                .font(.title2)
                .frame(width: 40, height: 40)
                .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(trip.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                Text("\(trip.dateRangeText) · \(trip.destinationSummary)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if isSelected { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
