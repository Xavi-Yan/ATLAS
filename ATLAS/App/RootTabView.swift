import SwiftUI

/// Exactly four destinations: Trip, Friends, Add Trip, Passport.
/// "Add Trip" behaves as a button that presents the Create Trip sheet.
struct RootTabView: View {
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var app = app
        TabView(selection: tabSelection) {
            Tab("Trip", systemImage: "airplane.departure", value: AppState.TabID.trip) {
                TripHomeView()
            }
            Tab("Friends", systemImage: "person.2.fill", value: AppState.TabID.friends) {
                FriendsView()
            }
            Tab("Add Trip", systemImage: "plus.circle.fill", value: AppState.TabID.add) {
                Color.clear
            }
            Tab("Passport", systemImage: "globe.americas.fill", value: AppState.TabID.passport) {
                PassportView()
            }
        }
        .sheet(isPresented: $app.isCreatingTrip) {
            CreateTripView()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { app.refreshToday() }
        }
        .alert("Storage Unavailable", isPresented: Binding(get: { app.storeError != nil }, set: { if !$0 { app.storeError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(app.storeError ?? "")
        }
    }

    private var tabSelection: Binding<AppState.TabID> {
        Binding(
            get: { app.selectedTab },
            set: { newValue in
                if newValue == .add {
                    app.isCreatingTrip = true
                } else {
                    app.selectedTab = newValue
                }
            })
    }
}

#Preview {
    RootTabView()
        .environment(AppState())
}
