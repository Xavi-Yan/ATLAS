import SwiftUI
import SwiftData

enum FriendsRoute: Hashable {
    case trip(UUID)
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

/// Friends' explicitly shared trips. Sample profiles are fictional and stored locally.
struct FriendsView: View {
    @Environment(AppState.self) private var app
    @Query(sort: \FriendProfile.name) private var friends: [FriendProfile]
    @Query(sort: \Trip.startDayKey) private var trips: [Trip]
    @State private var map = MapController()
    @State private var selectedFriendID: UUID?
    @State private var selection: MapTarget?
    @State private var path = NavigationPath()
    @State private var showingPrivacy = false

    private var visibleFriends: [FriendProfile] {
        friends.filter { selectedFriendID == nil || $0.id == selectedFriendID }
    }

    private var friendTrips: [Trip] { visibleFriends.flatMap(\.trips) }

    var body: some View {
        let today = app.today
        let active = friendTrips.filter { $0.lifecycle(today: today) == .active }.sorted(by: TripSelector.deterministicOrder)
        let upcoming = friendTrips.filter { $0.lifecycle(today: today) == .upcoming }.sorted(by: TripSelector.deterministicOrder)
        let past = friendTrips.filter { $0.lifecycle(today: today) == .past }.sorted { $0.endDay > $1.endDay }
        let content = mapContent(active: active, upcoming: upcoming, today: today)
        let sharedByMe = trips.filter { $0.isMine && !$0.participants.isEmpty }

        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                AtlasMapView(controller: map, content: content, selection: selection, friendBadges: badges) { target in
                    withAnimation(.snappy) { selection = target }
                    if case .trip(let id) = target { path.append(FriendsRoute.trip(id)) }
                }
                .frame(height: 280)
                .onAppear { fit(content) }
                .onChange(of: selectedFriendID) { _, _ in fit(mapContent(active: active, upcoming: upcoming, today: today)) }

                List {
                    Section {
                        friendSelector
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)

                    if friends.isEmpty {
                        ContentUnavailableView("No Friends Yet", systemImage: "person.2", description: Text("Friends' shared trips will appear here."))
                    }
                    tripSection("Traveling Now", active, today: today)
                    tripSection("Upcoming", upcoming, today: today)
                    tripSection("Shared Trips", past, today: today)

                    Section("Friends") {
                        ForEach(visibleFriends) { friend in
                            NavigationLink(value: FriendsRoute.friend(friend.id)) {
                                HStack(spacing: 12) {
                                    FriendAvatar(friend: friend, size: 40)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(friend.name).font(.body.weight(.semibold))
                                        Text("\(friend.homeCity) · \(Format.count(friend.trips.count, "shared trip"))")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if friend.isSample { StatusBadge(text: "Sample") }
                                }
                            }
                        }
                    }

                    if !sharedByMe.isEmpty {
                        Section {
                            ForEach(sharedByMe) { trip in
                                HStack {
                                    TripListRow(trip: trip)
                                    HStack(spacing: -8) {
                                        ForEach(trip.participants.compactMap(\.friend)) { FriendAvatar(friend: $0, size: 26) }
                                    }
                                }
                            }
                        } header: {
                            Text("You're Sharing")
                        } footer: {
                            Text("Sharing in this Challenge build is stored only on this device; nothing is sent.")
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle("Friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Privacy", systemImage: "hand.raised") { showingPrivacy = true }
                }
            }
            .navigationDestination(for: FriendsRoute.self) { route in
                switch route {
                case .trip(let id):
                    if let trip = trips.first(where: { $0.id == id }), let owner = trip.owner {
                        TripOverviewScreen(trip: trip, mode: .shared(owner))
                    }
                case .friend(let id):
                    if let friend = friends.first(where: { $0.id == id }) {
                        FriendDetailView(friend: friend)
                    }
                }
            }
            .sheet(isPresented: $showingPrivacy) { PrivacyInfoView() }
        }
    }

    private var badges: [UUID: (initials: String, color: Color)] {
        var result: [UUID: (initials: String, color: Color)] = [:]
        for friend in friends {
            for trip in friend.trips { result[trip.id] = (friend.initials, Palette.friend(friend.colorIndex)) }
        }
        return result
    }

    private var friendSelector: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 14) {
                selectorButton(title: "All", isSelected: selectedFriendID == nil) {
                    Image(systemName: "person.2.fill").font(.subheadline).foregroundStyle(.white)
                        .frame(width: 48, height: 48).background(Color.accentColor.gradient, in: .circle)
                } action: { selectedFriendID = nil }
                ForEach(friends) { friend in
                    selectorButton(title: friend.firstName, isSelected: selectedFriendID == friend.id) {
                        FriendAvatar(friend: friend, size: 48)
                    } action: { selectedFriendID = selectedFriendID == friend.id ? nil : friend.id }
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: selectedFriendID)
    }

    private func selectorButton<Avatar: View>(title: String, isSelected: Bool, @ViewBuilder avatar: () -> Avatar, action: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(.snappy) { action() } }) {
            VStack(spacing: 5) {
                avatar()
                    .overlay(Circle().strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2.5).padding(-4))
                Text(title).font(.caption.weight(isSelected ? .bold : .medium)).foregroundStyle(isSelected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func tripSection(_ title: String, _ trips: [Trip], today: DayKey) -> some View {
        if !trips.isEmpty {
            Section(title) {
                ForEach(trips) { trip in
                    NavigationLink(value: FriendsRoute.trip(trip.id)) {
                        FriendTripRow(trip: trip, today: today, isHighlighted: selection == .trip(trip.id))
                    }
                }
            }
        }
    }

    private func mapContent(active: [Trip], upcoming: [Trip], today: DayKey) -> MapContent {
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

    private func fit(_ content: MapContent) {
        map.insets = EdgeInsets(top: 40, leading: 40, bottom: 40, trailing: 40)
        DispatchQueue.main.async {
            if content.allPoints.isEmpty { map.setCamera(.world, animated: false) }
            else { map.fit(content.markers.map(\.point), maxZoom: 4, animated: true) }
        }
    }
}

struct FriendTripRow: View {
    let trip: Trip
    let today: DayKey
    var isHighlighted = false

    var body: some View {
        HStack(spacing: 12) {
            if let owner = trip.owner { FriendAvatar(friend: owner, size: 40) }
            VStack(alignment: .leading, spacing: 2) {
                Text(trip.name).font(.body.weight(.semibold))
                Text(statusText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text(ItineraryBuilder.countsText(for: trip, permissions: trip.sharedPermissions))
                    .font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .listRowBackground(isHighlighted ? Color.accentColor.opacity(0.12) : nil)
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
    @Environment(AppState.self) private var app
    @State private var controller = MapController()

    var body: some View {
        let stats = FootprintsCalculator.compute(trips: friend.trips, today: app.today)
        let trips = friend.trips.sorted { $0.startDay > $1.startDay }
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(spacing: 8) {
                    FriendAvatar(friend: friend, size: 84)
                    Text(friend.name).font(.title2.weight(.bold))
                    Text("\(friend.handle) · \(friend.homeCity)").font(.subheadline).foregroundStyle(.secondary)
                    if friend.isSample {
                        StatusBadge(text: "Fictional sample profile")
                    }
                }
                .frame(maxWidth: .infinity)

                DetailSection(title: "Shared Footprints") {
                    VStack(spacing: 10) {
                        let content = MapContent(routes: MapContentBuilder.routes(for: stats.journeys), markers: [])
                        AtlasMapView(controller: controller, content: content, highlightedCountries: stats.visitedCountryCodes, interactive: false, showsCountryLabels: false)
                            .frame(height: 180)
                            .clipShape(.rect(cornerRadius: Metrics.corner, style: .continuous))
                            .allowsHitTesting(false)
                            .onAppear {
                                controller.insets = EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
                                DispatchQueue.main.async {
                                    let pts = content.allPoints + stats.visitedCountryCodes.flatMap { WorldAtlas.shared.shapes(for: $0).map(\.labelPoint) }
                                    if !pts.isEmpty { controller.fit(pts, maxZoom: 4, animated: false) }
                                }
                            }
                        HeadlineGrid(items: [
                            ("Countries", "\(stats.countryCount)", "globe"),
                            ("Cities", "\(stats.cityCount)", "building.2"),
                            ("Trips", "\(stats.completedTrips.count)", "suitcase.rolling"),
                            ("Distance", Format.distance(km: stats.totalDistanceKm), "point.topleft.down.to.point.bottomright.curvepath"),
                        ])
                        Text("Calculated only from what \(friend.firstName) chose to share.")
                            .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                DetailSection(title: "Trips") {
                    VStack(spacing: 0) {
                        ForEach(Array(trips.enumerated()), id: \.element.id) { i, trip in
                            NavigationLink(value: FriendsRoute.trip(trip.id)) {
                                HStack {
                                    TripListRow(trip: trip)
                                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)
                            if i < trips.count - 1 { Divider().padding(.leading, 66) }
                        }
                    }
                    .cardBackground()
                }

                let mine = friend.participations.compactMap(\.trip)
                if !mine.isEmpty {
                    DetailSection(title: "You Share With \(friend.firstName)") {
                        VStack(spacing: 0) {
                            ForEach(mine) { TripListRow(trip: $0).padding(.horizontal, 14).padding(.vertical, 8) }
                        }
                        .cardBackground()
                    }
                }
            }
            .padding(Metrics.hPadding)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(friend.firstName)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PrivacyInfoView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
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
        Form {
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
