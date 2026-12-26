import SwiftUI
import SwiftData

/// Trip tab: the current or next trip, or a polished empty state.
struct TripHomeView: View {
    @Environment(AppState.self) private var app
    @Query(sort: \Trip.startDayKey) private var trips: [Trip]

    var body: some View {
        let selection = TripSelector.select(from: trips, manualID: app.manualTripID, today: app.today)
        if let trip = selection.trip {
            TripOverviewScreen(trip: trip, mode: .home(selection))
                .id(trip.id)
        } else {
            NoTripView(hasPastTrips: trips.contains { $0.isMine })
        }
    }
}

struct NoTripView: View {
    let hasPastTrips: Bool
    @Environment(AppState.self) private var app
    @State private var map = MapController()
    @State private var showingPicker = false

    var body: some View {
        MapPanelScreen(map: map, onReady: { map.showWorld(animated: false) }) {
            AtlasMapView(controller: map, content: MapContent())
        } controls: {
            EmptyView()
        } callout: {
            EmptyView()
        } panel: { bottomInset in
            PanelHeader(eyebrow: "No upcoming trips", title: "Where to next?", subtitle: "Plan a trip to see it here") {
                EmptyView()
            } chips: {
                EmptyView()
            }
            PanelScroll(bottomInset: bottomInset) {
                VStack(spacing: 14) {
                    Text("Create a trip to bring flights, trains, stays, places and restaurants together on one map and one timeline.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        app.isCreatingTrip = true
                    } label: {
                        Label("Add Trip", systemImage: "plus")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.atlasProminent)
                    if hasPastTrips {
                        Button("Browse Past Trips") { showingPicker = true }
                            .foregroundStyle(.tint)
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
        }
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
        AtlasNavigationStack {
            AtlasList {
                Section {
                    Button {
                        app.manualTripID = nil
                        dismiss()
                    } label: {
                        HStack {
                            Label("Automatic", systemImage: "wand.and.stars")
                            Spacer()
                            if app.manualTripID == nil { Image(systemName: "checkmark").foregroundStyle(Palette.accent) }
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
                .background(Palette.fill, in: .rect(cornerRadius: Metrics.rowCorner, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(trip.name).font(.atlas(.body)).foregroundStyle(Palette.text)
                Text("\(trip.dateRangeText) · \(trip.destinationSummary)")
                    .font(.caption).foregroundStyle(Palette.textSecondary).lineLimit(1)
            }
            Spacer()
            if isSelected { Image(systemName: "checkmark").foregroundStyle(Palette.accent) }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
