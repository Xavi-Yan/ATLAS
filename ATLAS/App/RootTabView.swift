import SwiftUI

/// Three destinations (Trip, Friends, Footprints) share the tab bar. "Add Trip" sits apart in its
/// own circle and behaves as a button that presents the Create Trip sheet.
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
            Tab("Footprints", systemImage: "globe.americas.fill", value: AppState.TabID.footprints) {
                FootprintsView()
            }
            Tab("Add Trip", systemImage: "plus", value: AppState.TabID.add, role: Self.separatedRole) {
                Color.clear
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

    /// The role that makes the system draw a tab detached from the others. iOS 27 has a dedicated
    /// one; on iOS 26 only the search role gets that placement.
    private static var separatedRole: TabRole {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) { return .prominent }
        #endif
        return .search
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
