import SwiftUI
import SwiftData

enum TripScreenMode {
    /// The Trip tab's current/next trip (shows the trip selector).
    case home(TripSelection)
    /// The user's own trip opened from elsewhere (Footprints, creation).
    case pushed
    /// A friend's shared trip: read-only and privacy-filtered.
    case shared(FriendProfile)

    var isReadOnly: Bool { if case .shared = self { return true } else { return false } }
}

enum EditorRequest: Identifiable {
    case add(AddKind)
    case edit(ItineraryRef)
    case editTrip
    case share
    case memory(MemoryAttachment)

    var id: String {
        switch self {
        case .add(let k): "add-\(k.rawValue)"
        case .edit(let r): "edit-\(r)"
        case .editTrip: "editTrip"
        case .share: "share"
        case .memory(let a): "memory-\(a)"
        }
    }
}

/// The heart of ATLAS: one map and one timeline for everything in a trip.
struct TripOverviewScreen: View {
    let trip: Trip
    let mode: TripScreenMode

    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var map = MapController()
    @State private var sheet = SheetState()
    @State private var addSession = AddSession()
    @State private var filter: MapFilter = .all
    @State private var selection: MapTarget?
    @State private var detailRef: ItineraryRef?
    @State private var editor: EditorRequest?
    @State private var memoryToShow: Memory?
    @State private var pendingDelete: ItineraryRef?
    @State private var confirmTripDelete = false
    @State private var confirmMarkDone = false
    @State private var showingPicker = false
    @State private var selectionFeedback = 0

    private var permissions: SharingPermissions? {
        if case .shared = mode { return trip.sharedPermissions }
        return nil
    }

    var body: some View {
        GeometryReader { geo in
            let topInset = geo.safeAreaInsets.top
            let bottomInset = geo.safeAreaInsets.bottom
            let fullHeight = geo.size.height + topInset + bottomInset
            let content = MapContentBuilder.content(for: trip, filter: filter, permissions: permissions)

            ZStack(alignment: .bottom) {
                AtlasMapView(controller: map, content: content, selection: selection, onSelect: selectFromMap)
                    .ignoresSafeArea()

                mapControls(content: content)
                    .padding(.top, topInset + (isPushed ? 52 : 8))
                    .padding(.trailing, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .ignoresSafeArea()
                    .opacity(sheet.detent == .large ? 0 : 1)

                if let target = selection, detailRef == nil, sheet.detent != .large, let entry = entry(for: target) {
                    SelectionCallout(entry: entry) { if case .item(let ref) = target { open(ref) } }
                        onClose: { selection = nil }
                        .padding(.horizontal, 14)
                        .padding(.bottom, sheet.currentHeight - bottomInset + 10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                sheetView(bottomInset: bottomInset)
                    .frame(height: sheet.currentHeight, alignment: .top)
                    .frame(maxWidth: .infinity)
                    .background(Color(.systemBackground))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: Metrics.sheetCorner, topTrailingRadius: Metrics.sheetCorner, style: .continuous))
                    .shadow(color: .black.opacity(0.25), radius: 18, y: -2)
                    .offset(y: bottomInset)
            }
            .environment(sheet)
            .onAppear {
                configureSheet(fullHeight: fullHeight, top: topInset, bottom: bottomInset)
                updateMapInsets(top: topInset, bottom: bottomInset)
            }
            .onChange(of: geo.size) { _, _ in
                configureSheet(fullHeight: fullHeight, top: topInset, bottom: bottomInset)
                updateMapInsets(top: topInset, bottom: bottomInset)
            }
            .onChange(of: sheet.detent) { _, _ in updateMapInsets(top: topInset, bottom: bottomInset) }
            .task(id: trip.id) {
                try? await Task.sleep(for: .milliseconds(60))
                fitTrip(animated: false)
            }
            .onChange(of: filter) { _, _ in
                if let selection, entry(for: selection).map({ filter.includes($0.category) }) == false { self.selection = nil }
                fitTrip(animated: true)
            }
        }
        .toolbar(isPushed ? .visible : .hidden, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: selectionFeedback)
        .sheet(item: $editor) { request in
            EditorSheet(request: request, trip: trip, session: addSession) { ref in
                if let ref { focusAfterSave(ref) }
            }
        }
        .sheet(item: $memoryToShow) { memory in
            MemoryDetailView(memory: memory, isReadOnly: mode.isReadOnly)
        }
        .sheet(isPresented: $showingPicker) {
            TripPickerView()
        }
        .confirmationDialog("Delete this item?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let ref = pendingDelete { delete(ref) } }
        } message: {
            Text("It will be removed from this trip, the map and your statistics, along with its memories.")
        }
        .confirmationDialog("Delete \(trip.name)?", isPresented: $confirmTripDelete, titleVisibility: .visible) {
            Button("Delete Trip", role: .destructive, action: deleteTrip)
        } message: {
            Text("This permanently removes the trip and everything in it, including memories. This can't be undone.")
        }
        .confirmationDialog("Mark earlier plans as done?", isPresented: $confirmMarkDone, titleVisibility: .visible) {
            Button("Mark \(Format.count(duePlanCount, "Item")) as Done", action: markPastPlansDone)
        } message: {
            Text("Journeys before today become Completed, stays become Stayed, and places and restaurants become Visited. Skipped and cancelled items are unchanged.")
        }
    }

    private var isPushed: Bool { if case .home = mode { return false } else { return true } }

    // MARK: Sheet

    @ViewBuilder
    private func sheetView(bottomInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            SheetGrabber()
            if let ref = detailRef {
                RecordDetailHost(ref: ref, trip: trip, isReadOnly: mode.isReadOnly, permissions: permissions,
                                 bottomInset: bottomInset + 16,
                                 onBack: closeDetail,
                                 onEdit: { editor = .edit(ref) },
                                 onDelete: { pendingDelete = ref },
                                 onAddMemory: { editor = .memory($0) },
                                 onOpenMemory: { memoryToShow = $0 },
                                 onFocus: { focus(.item(ref)) })
                    .id(ref)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                ItinerarySheetRoot(
                    trip: trip,
                    days: ItineraryBuilder.build(trip: trip, filter: filter, permissions: permissions, today: app.today),
                    header: headerInfo,
                    filter: $filter,
                    selection: selection,
                    isReadOnly: mode.isReadOnly,
                    permissions: permissions,
                    bottomInset: bottomInset + 16,
                    duePlans: mode.isReadOnly ? 0 : duePlanCount,
                    showsPicker: { if case .home = mode { return true } else { return false } }(),
                    activeTripCount: { if case .home(let s) = mode { return s.activeTrips.count } else { return 0 } }(),
                    onSelect: open,
                    onAdd: { editor = .add($0) },
                    onPicker: { showingPicker = true },
                    onCity: focusCity,
                    onOpenMemory: { memoryToShow = $0 },
                    onMarkPastDone: { confirmMarkDone = true },
                    tripMenu: { AnyView(tripMenu) })
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
    }

    @ViewBuilder
    private var tripMenu: some View {
        Button("Show Entire Trip", systemImage: "arrow.up.left.and.down.right.magnifyingglass") { fitTrip(animated: true) }
        if case .shared(let friend) = mode {
            Section("Shared by \(friend.name)") {
                Label(sharingSummary, systemImage: "lock.fill")
            }
        } else {
            Button("Edit Trip", systemImage: "pencil") { editor = .editTrip }
            Button("Add Memory", systemImage: "photo.on.rectangle") { editor = .memory(.trip) }
            Button("Share with Friends", systemImage: "person.2") { editor = .share }
            Divider()
            Button("Delete Trip", systemImage: "trash", role: .destructive) { confirmTripDelete = true }
        }
    }

    private var sharingSummary: String {
        let p = trip.sharedPermissions
        var parts: [String] = []
        if p.itinerary { parts.append("journeys") }
        if p.stays { parts.append("stay cities") }
        if p.places { parts.append("places") }
        if p.dining { parts.append("dining") }
        if p.memories { parts.append("memories") }
        return parts.isEmpty ? "Nothing shared" : "Sharing " + parts.joined(separator: ", ")
    }

    private var headerInfo: TripHeaderInfo {
        let today = app.today
        let lifecycle = trip.lifecycle(today: today)
        var eyebrow: String
        switch lifecycle {
        case .active:
            eyebrow = "CURRENT TRIP · DAY \(trip.dayNumber(today: today) ?? 1) OF \(trip.dayCount)"
        case .upcoming:
            let days = today.days(to: trip.startDay)
            let isNext: Bool = { if case .home(let s) = mode { return !s.isManual } else { return false } }()
            eyebrow = "\(isNext ? "NEXT TRIP" : "UPCOMING TRIP") · \(days == 1 ? "TOMORROW" : "IN \(days) DAYS")"
        case .past:
            eyebrow = "PAST TRIP · \(Format.count(trip.dayCount, "DAY").uppercased())"
        }
        if case .shared(let friend) = mode {
            eyebrow = "\(friend.firstName.uppercased())'S TRIP · " + (lifecycle == .active ? "TRAVELING NOW" : lifecycle == .upcoming ? "UPCOMING" : "COMPLETED")
        }
        let color: Color = switch lifecycle {
        case .active: Palette.success
        case .upcoming: .accentColor
        case .past: .secondary
        }
        return TripHeaderInfo(eyebrow: eyebrow, eyebrowColor: color)
    }

    // MARK: Map controls

    private func mapControls(content: MapContent) -> some View {
        VStack(spacing: 10) {
            MapControlButton(symbol: "arrow.up.left.and.down.right.magnifyingglass", label: "Show entire trip") {
                selection = nil
                fitTrip(animated: true)
            }
            Menu {
                Picker("Filter", selection: $filter) {
                    ForEach(MapFilter.allCases) { f in Label(f.title, systemImage: f.symbol).tag(f) }
                }
            } label: {
                Image(systemName: filter == .all ? "line.3.horizontal.decrease" : filter.symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .foregroundStyle(.white)
            }
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Filter map, currently \(filter.title)")
        }
    }

    // MARK: Selection & camera

    private func entry(for target: MapTarget) -> ItineraryEntry? {
        guard case .item(let ref) = target else { return nil }
        return ItineraryBuilder.entries(for: trip, permissions: permissions).first { $0.ref == ref }
    }

    private func selectFromMap(_ target: MapTarget?) {
        guard let target else {
            if selection != nil { withAnimation(.snappy) { selection = nil } }
            return
        }
        withAnimation(.snappy) { selection = target }
        selectionFeedback += 1
        if detailRef != nil, case .item(let ref) = target {
            withAnimation(.snappy) { detailRef = ref }
        }
        focus(target)
    }

    private func open(_ ref: ItineraryRef) {
        withAnimation(.snappy(duration: 0.3)) {
            selection = .item(ref)
            detailRef = ref
        }
        selectionFeedback += 1
        if sheet.detent != .medium { sheet.set(.medium) }
        // Wait for the sheet to settle so the map fits the remaining space.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focus(.item(ref)) }
    }

    private func closeDetail() {
        withAnimation(.snappy(duration: 0.3)) { detailRef = nil }
    }

    private func focus(_ target: MapTarget) {
        let content = MapContentBuilder.content(for: trip, filter: .all, permissions: permissions)
        let points = content.points(for: target)
        guard !points.isEmpty else { return }
        map.fit(points, maxZoom: points.count == 1 ? 14 : 12.5)
    }

    private func focusCity(_ city: String) {
        let content = MapContentBuilder.content(for: trip, filter: filter, permissions: permissions)
        let points = content.markers.filter { $0.cityName == city }.map(\.point)
        guard !points.isEmpty else { return }
        selection = nil
        map.fit(points, maxZoom: 13.5)
    }

    private func fitTrip(animated: Bool) {
        let content = MapContentBuilder.content(for: trip, filter: filter, permissions: permissions)
        let onlyDestinations = content.routes.isEmpty && content.markers.allSatisfy { $0.target == nil }
        if !content.allPoints.isEmpty && !onlyDestinations {
            map.fit(content.allPoints, maxZoom: 12, animated: animated)
        } else if !trip.destinations.isEmpty {
            map.fit(coordinates: trip.destinations.map(\.coordinate), maxZoom: 5, animated: animated)
        } else {
            map.setCamera(.world, animated: animated)
        }
    }

    private func focusAfterSave(_ ref: ItineraryRef) {
        if filter != .all && !filter.includes(ref.category) { filter = .all }
        withAnimation(.snappy) { selection = .item(ref) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { focus(.item(ref)) }
    }

    private func configureSheet(fullHeight: CGFloat, top: CGFloat, bottom: CGFloat) {
        sheet.reduceMotion = reduceMotion
        let compact = 150 + bottom
        sheet.heights = [
            .compact: compact,
            .medium: max(compact + 140, fullHeight * 0.5),
            .large: fullHeight - top - (isPushed ? 52 : 12),
        ]
    }

    private func updateMapInsets(top: CGFloat, bottom: CGFloat) {
        map.insets = EdgeInsets(top: top + (isPushed ? 64 : 24), leading: 36,
                                bottom: min(sheet.restingHeight, sheet.height(.medium)) + 24, trailing: 66)
    }

    // MARK: Mutations

    private var duePlanCount: Int { PlanReview.duePlans(in: trip, today: app.today) }

    private func markPastPlansDone() {
        PlanReview.markDone(in: trip, today: app.today)
        trip.touch()
        try? context.save()
    }

    private func delete(_ ref: ItineraryRef) {
        switch ref {
        case .journey(let id): if let j = trip.journeys.first(where: { $0.id == id }) { context.delete(j) }
        case .stay(let id): if let s = trip.stays.first(where: { $0.id == id }) { context.delete(s) }
        case .visit(let id): if let v = trip.visits.first(where: { $0.id == id }) { context.delete(v) }
        case .dining(let id): if let d = trip.diningVisits.first(where: { $0.id == id }) { context.delete(d) }
        }
        trip.touch()
        try? context.save()
        withAnimation(.snappy) {
            detailRef = nil
            selection = nil
        }
        pendingDelete = nil
    }

    private func deleteTrip() {
        if app.manualTripID == trip.id { app.manualTripID = nil }
        context.delete(trip)
        try? context.save()
        if isPushed { dismiss() }
    }
}

/// Explicit, user-initiated completion of past plans (never automatic).
enum PlanReview {
    static func duePlans(in trip: Trip, today: DayKey) -> Int {
        trip.journeys.filter { ($0.status == .planned || $0.status == .booked) && $0.departureDay < today }.count
            + trip.stays.filter { ($0.bookingStatus == .planned || $0.bookingStatus == .booked) && $0.checkOutDay < today }.count
            + trip.visits.filter { $0.status == .planned && $0.day < today }.count
            + trip.diningVisits.filter { $0.status == .planned && $0.day < today }.count
    }

    static func markDone(in trip: Trip, today: DayKey) {
        for j in trip.journeys where (j.status == .planned || j.status == .booked) && j.departureDay < today { j.status = .completed }
        for s in trip.stays where (s.bookingStatus == .planned || s.bookingStatus == .booked) && s.checkOutDay < today { s.bookingStatus = .completed }
        for v in trip.visits where v.status == .planned && v.day < today { v.status = .visited }
        for d in trip.diningVisits where d.status == .planned && d.day < today { d.status = .visited }
    }
}

/// Remembers the last date and city used so consecutive additions are fast.
@Observable
final class AddSession {
    var lastDay: DayKey?
    var lastCity: CatalogEntry?
}

/// Compact card above the sheet for an item selected on the map.
struct SelectionCallout: View {
    let entry: ItineraryEntry
    let onOpen: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CategoryIcon(symbol: entry.symbol, color: entry.color, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text([entry.day.weekdayText, entry.timeText].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button("Details", action: onOpen)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
            Button(action: onClose) {
                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear selection")
        }
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 10)
        .glassEffect(.regular, in: .rect(cornerRadius: 22, style: .continuous))
    }
}
