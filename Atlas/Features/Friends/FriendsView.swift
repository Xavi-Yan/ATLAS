import SwiftUI
import SwiftData

nonisolated enum FriendsRoute: Hashable {
    case trip(UUID, item: ItineraryRef? = nil)
    case friend(UUID)
}

/// Where a friend is, at city level only (never a precise or real-time location).
enum FriendLocation {
    static func city(for trip: Trip, today: DayKey) -> TripDestination? {
        let destinations = trip.destinations
        let p = trip.sharedPermissions
        if p.stays, let stay = trip.stays.first(where: { $0.coversNight(of: today) }), let city = stay.place?.city,
           let match = destinations.first(where: { $0.name == city }) {
            return match
        }
        return destinations.first
    }
}

/// Friends' explicitly shared trips, on the same map-and-panel layout as the Trip page.
/// Sample profiles are fictional and stored locally.
struct FriendsView: View {
    @Environment(AppState.self) private var app
    @Query(sort: \FriendProfile.name) private var friends: [FriendProfile]
    @Query(sort: \Trip.startDayKey) private var trips: [Trip]

    var body: some View {
        @Bindable var app = app
        PanelStack(path: $app.friendsPath) {
            FriendsHomeView(friends: friends, trips: trips)
        } page: { route in
            switch route {
            case .trip(let id, let item):
                if let trip = trips.first(where: { $0.id == id }), let owner = trip.owner {
                    TripOverviewScreen(trip: trip, mode: .shared(owner), initialItem: item) { app.friendsPath.goBack() }
                }
            case .friend(let id):
                if let friend = friends.first(where: { $0.id == id }) {
                    FriendDetailView(friend: friend) { app.friendsPath.goBack() }
                }
            }
        }
        // Close pages whose trip or friend was deleted (for example by Reset Sample Data).
        .onChange(of: trips.map(\.id) + friends.map(\.id)) { _, ids in
            let existing = Set(ids)
            app.friendsPath.removeAll {
                switch $0 {
                case .trip(let id, _), .friend(let id): !existing.contains(id)
                }
            }
        }
    }
}

private struct FriendsHomeView: View {
    let friends: [FriendProfile]
    let trips: [Trip]

    @Environment(AppState.self) private var app
    @State private var map = MapController()
    @State private var selectedFriendID: UUID?
    @State private var selection: MapTarget?
    @State private var showingPrivacy = false

    private var visibleFriends: [FriendProfile] {
        friends.filter { selectedFriendID == nil || $0.id == selectedFriendID }
    }

    private func friendTrips(_ lifecycle: TripLifecycle) -> [Trip] {
        visibleFriends.flatMap(\.trips).filter { $0.lifecycle(today: app.today) == lifecycle }.sorted(by: TripSelector.deterministicOrder)
    }

    var body: some View {
        let active = friendTrips(.active), upcoming = friendTrips(.upcoming)
        let past = friendTrips(.past).sorted { $0.endDay > $1.endDay }
        let content = mapContent(active: active, upcoming: upcoming)

        MapPanelScreen(map: map, onReady: { fit(animated: false) }) {
            AtlasMapView(controller: map, content: content, selection: selection, friendBadges: badges, onSelect: select)
        } controls: {
            MapControlButton(symbol: "arrow.up.left.and.down.right.magnifyingglass", label: "Show all friends") {
                selection = nil
                fit(animated: true)
            }
        } callout: {
            if case .item(.journey(let id)) = selection,
               let journey = (active + upcoming).flatMap(\.journeys).first(where: { $0.id == id }), let trip = journey.trip {
                MapCallout(symbol: journey.mode.symbol, color: journey.mode.color, title: journey.title,
                           subtitle: "\(trip.owner?.firstName ?? "Friend") · \(journey.departureDay.mediumText)",
                           onOpen: { app.friendsPath.open(.trip(trip.id, item: .journey(id))) },
                           onClose: { withAnimation(.snappy) { selection = nil } })
            }
        } panel: { bottomInset in
            header(activeCount: active.count, upcomingCount: upcoming.count, tripCount: active.count + upcoming.count + past.count)
            PanelScroll(bottomInset: bottomInset) {
                if friends.isEmpty {
                    ContentUnavailableView("No Friends Yet", systemImage: "person.2", description: Text("Friends' shared trips will appear here."))
                }
                tripSection("Traveling Now", active)
                tripSection("Upcoming", upcoming)
                tripSection("Shared Trips", past)
                friendsSection
                sharingSection
            }
        }
        .onChange(of: selectedFriendID) { _, _ in
            selection = nil
            fit(animated: true)
        }
        .sheet(isPresented: $showingPrivacy) { PrivacyInfoView() }
    }

    // MARK: Panel

    private func header(activeCount: Int, upcomingCount: Int, tripCount: Int) -> some View {
        let eyebrow = activeCount > 0 ? "\(activeCount) traveling now"
            : upcomingCount > 0 ? "\(upcomingCount) upcoming" : "Shared with you"
        let color: Color = activeCount > 0 ? Palette.success : upcomingCount > 0 ? Palette.accent : Palette.textSecondary
        let who = selectedFriendID == nil ? Format.count(friends.count, "friend") : (visibleFriends.first?.name ?? "")
        return PanelHeader(eyebrow: eyebrow, eyebrowColor: color, title: "Friends",
                           subtitle: "\(who) · \(Format.count(tripCount, "shared trip"))",
                           detail: "Shared plans, not live locations") {
            Button { showingPrivacy = true } label: { PanelIcon(symbol: "hand.raised.fill") }
                .buttonStyle(.plain)
                .accessibilityLabel("Privacy")
        } chips: {
            if !friends.isEmpty {
                PanelChipRow(spacing: 20) {
                    PanelChip(title: "All", isSelected: selectedFriendID == nil) { selectedFriendID = nil }
                    ForEach(friends) { friend in
                        PanelChip(title: friend.firstName, isSelected: selectedFriendID == friend.id) {
                            selectedFriendID = selectedFriendID == friend.id ? nil : friend.id
                        } leading: {
                            Circle().fill(Palette.friend(friend.colorIndex)).frame(width: 9, height: 9)
                        }
                    }
                }
                .sensoryFeedback(.selection, trigger: selectedFriendID)
            }
        }
    }

    @ViewBuilder
    private func tripSection(_ title: String, _ trips: [Trip]) -> some View {
        if !trips.isEmpty {
            DetailSection(title: title) {
                PanelRows(items: trips) { app.friendsPath.open(.trip($0.id)) } row: { trip in
                    FriendTripRow(trip: trip, today: app.today)
                }
            }
        }
    }

    @ViewBuilder
    private var friendsSection: some View {
        if !friends.isEmpty {
            DetailSection(title: "Friends") {
                PanelRows(items: visibleFriends) { app.friendsPath.open(.friend($0.id)) } row: { friend in
                    HStack(spacing: 12) {
                        FriendAvatar(friend: friend, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(friend.name).font(.atlas(.body))
                            Text("\(friend.homeCity) · \(Format.count(friend.trips.count, "shared trip"))")
                                .font(.caption).foregroundStyle(Palette.textSecondary)
                        }
                        Spacer(minLength: 0)
                        if friend.isSample { StatusBadge(text: "Sample") }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var sharingSection: some View {
        let shared = trips.filter { $0.isMine && !$0.participants.isEmpty }
        if !shared.isEmpty {
            DetailSection(title: "You're Sharing") {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(spacing: 0) {
                        ForEach(Array(shared.enumerated()), id: \.element.id) { index, trip in
                            HStack {
                                TripListRow(trip: trip)
                                HStack(spacing: -8) {
                                    ForEach(trip.participants.compactMap(\.friend)) { FriendAvatar(friend: $0, size: 26) }
                                }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            if index < shared.count - 1 { RuleLine().padding(.leading, 66) }
                        }
                    }
                    .cardBackground()
                    Text("Sharing in this Challenge build is stored only on this device; nothing is sent.")
                        .font(.caption).foregroundStyle(Palette.textSecondary).padding(.horizontal, 4)
                }
            }
        }
    }

    // MARK: Map

    private func select(_ target: MapTarget?) {
        if case .trip(let id) = target {
            app.friendsPath.open(.trip(id))
        } else {
            withAnimation(.snappy) { selection = target }
        }
    }

    private var badges: [UUID: (initials: String, color: Color)] {
        var result: [UUID: (initials: String, color: Color)] = [:]
        for friend in friends {
            for trip in friend.trips { result[trip.id] = (friend.initials, Palette.friend(friend.colorIndex)) }
        }
        return result
    }

    private func mapContent(active: [Trip], upcoming: [Trip]) -> MapContent {
        let today = app.today
        var content = MapContent()
        for trip in active + upcoming {
            guard let owner = trip.owner, let city = FriendLocation.city(for: trip, today: today) else { continue }
            content.markers.append(MapMarker(id: "f-\(trip.id)", target: .trip(trip.id), kind: .friend, point: MapProjection.project(city.coordinate),
                                             coordinate: city.coordinate, symbol: "person.fill", color: Palette.friend(owner.colorIndex),
                                             title: "\(owner.name), \(trip.name)", subtitle: trip.lifecycle(today: today) == .active ? city.name : "\(city.name) soon",
                                             isMuted: trip.lifecycle(today: today) != .active))
            if trip.lifecycle(today: today) == .active && trip.sharedPermissions.itinerary {
                content.routes += MapContentBuilder.routes(for: trip.journeys)
            }
        }
        return content
    }

    private func fit(animated: Bool) {
        let content = mapContent(active: friendTrips(.active), upcoming: friendTrips(.upcoming))
        if content.markers.isEmpty { map.showWorld(animated: animated) }
        else { map.fit(content.markers.map(\.point), maxZoom: 4, animated: animated) }
    }
}

struct FriendTripRow: View {
    let trip: Trip
    let today: DayKey

    var body: some View {
        HStack(spacing: 12) {
            if let owner = trip.owner { FriendAvatar(friend: owner, size: 40) }
            VStack(alignment: .leading, spacing: 2) {
                Text(trip.name).font(.atlas(.body))
                Text(statusText).font(.caption).foregroundStyle(Palette.textSecondary).lineLimit(1)
                Text(ItineraryBuilder.countsText(for: trip, permissions: trip.sharedPermissions))
                    .font(.caption2).foregroundStyle(Palette.textTertiary).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var statusText: String {
        let name = trip.owner?.firstName ?? "Friend"
        switch trip.lifecycle(today: today) {
        case .active:
            let city = FriendLocation.city(for: trip, today: today)?.name ?? trip.destinationSummary
            return "\(name)'s plan: \(city) · Day \(trip.dayNumber(today: today) ?? 1) of \(trip.dayCount)"
        case .upcoming:
            return "\(name) leaves in \(Format.count(today.days(to: trip.startDay), "day")) · \(trip.dateRangeText)"
        case .past:
            return "\(trip.dateRangeText) · \(trip.destinationSummary)"
        }
    }
}

struct FriendDetailView: View {
    let friend: FriendProfile
    let onBack: () -> Void
    @Environment(AppState.self) private var app
    @State private var map = MapController()

    private var stats: FootprintsStats { FootprintsCalculator.compute(trips: friend.trips, today: app.today) }

    private func fit(animated: Bool) {
        let points = stats.mapPoints
        if points.isEmpty { map.showWorld(animated: animated) }
        else { map.fit(points, maxZoom: 4, animated: animated) }
    }

    var body: some View {
        let stats = stats
        let trips = friend.trips.sorted { $0.startDay > $1.startDay }
        MapPanelScreen(map: map, onReady: { fit(animated: false) }) {
            AtlasMapView(controller: map, content: stats.mapContent, highlightedCountries: stats.visitedCountryCodes, showsCountryLabels: false)
        } controls: {
            MapControlButton(symbol: "arrow.up.left.and.down.right.magnifyingglass", label: "Show everywhere \(friend.firstName) has been") {
                fit(animated: true)
            }
        } callout: {
            EmptyView()
        } panel: { bottomInset in
            PanelHeader(eyebrow: "Shared footprints", eyebrowColor: Palette.friend(friend.colorIndex), title: friend.name,
                        subtitle: "\(friend.handle) · \(friend.homeCity)",
                        detail: friend.isSample ? "Fictional sample profile" : nil, onBack: onBack) {
                FriendAvatar(friend: friend, size: 44)
            } chips: {
                EmptyView()
            }
            PanelScroll(bottomInset: bottomInset) {
                VStack(alignment: .leading, spacing: 10) {
                    HeadlineGrid(items: [
                        ("Countries", "\(stats.countryCount)", "globe"),
                        ("Cities", "\(stats.cityCount)", "building.2"),
                        ("Trips", "\(stats.completedTrips.count)", "suitcase.rolling"),
                        ("Distance", Format.distance(km: stats.totalDistanceKm), "point.topleft.down.to.point.bottomright.curvepath"),
                    ])
                    Text("Calculated only from what \(friend.firstName) chose to share.")
                        .font(.caption).foregroundStyle(Palette.textSecondary).padding(.horizontal, 4)
                }
                if !trips.isEmpty {
                    DetailSection(title: "Trips") {
                        PanelRows(items: trips) { app.friendsPath.open(.trip($0.id)) } row: { TripListRow(trip: $0) }
                    }
                }
                let mine = friend.participations.compactMap(\.trip)
                if !mine.isEmpty {
                    DetailSection(title: "You Share With \(friend.firstName)") {
                        VStack(spacing: 0) {
                            ForEach(mine) { TripListRow(trip: $0).padding(.horizontal, 14).padding(.vertical, 9) }
                        }
                        .cardBackground()
                    }
                }
            }
        }
    }
}

struct PrivacyInfoView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        AtlasNavigationStack {
            AtlasList {
                Section {
                    Label("Everything in ATLAS is private by default.", systemImage: "lock.fill")
                    Label("Sharing a trip requires an explicit choice, with separate switches for journeys, stay cities, places, dining and memories.", systemImage: "switch.2")
                }
                Section("Never Shared") {
                    Label("Hotel addresses", systemImage: "house")
                    Label("Reservation and booking references", systemImage: "number")
                    Label("Private notes", systemImage: "note.text")
                    Label("Personal photos", systemImage: "photo")
                    Label("Your precise or real-time location", systemImage: "location.slash")
                }
                Section("This Build") {
                    Label("Friends are fictional sample profiles stored on this device. No account, server or network is used.", systemImage: "person.crop.circle.badge.questionmark")
                }
            }
            .navigationTitle("Privacy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Choose friends and exactly what they can see.
struct ShareTripView: View {
    @Bindable var trip: Trip
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \FriendProfile.name) private var friends: [FriendProfile]

    @State private var selected = Set<UUID>()
    @State private var permissions = SharingPermissions(itinerary: true, stays: true, places: true, dining: true, memories: false)
    @State private var loaded = false

    var body: some View {
        AtlasForm {
            Section {
                ForEach(friends) { friend in
                    Toggle(isOn: Binding(get: { selected.contains(friend.id) },
                                         set: { if $0 { selected.insert(friend.id) } else { selected.remove(friend.id) } })) {
                        HStack(spacing: 10) {
                            FriendAvatar(friend: friend, size: 32)
                            Text(friend.name)
                        }
                    }
                }
            } header: {
                Text("Share With")
            }
            Section {
                Toggle("Journeys", isOn: $permissions.itinerary)
                Toggle("Stays (city only)", isOn: $permissions.stays)
                Toggle("Places", isOn: $permissions.places)
                Toggle("Dining", isOn: $permissions.dining)
                Toggle("Memories (text only)", isOn: $permissions.memories)
            } header: {
                Text("What They Can See")
            } footer: {
                Text("Hotel addresses, reservation references, private notes, personal photos and your real-time location are never shared. In this Challenge build, sharing is recorded on this device only; nothing is sent.")
            }
        }
        .navigationTitle("Share \(trip.name)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).fontWeight(.semibold) }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            selected = Set(trip.participants.compactMap { $0.friend?.id })
            if let first = trip.participants.first { permissions = first.permissions }
        }
    }

    private func save() {
        for participant in trip.participants where !selected.contains(participant.friend?.id ?? UUID()) {
            context.delete(participant)
        }
        for friend in friends where selected.contains(friend.id) {
            if let existing = trip.participants.first(where: { $0.friend?.id == friend.id }) {
                existing.permissions = permissions
            } else {
                let p = TripParticipant(friend: friend, permissions: permissions)
                context.insert(p)
                p.trip = trip
            }
        }
        try? context.save()
        dismiss()
    }
}
