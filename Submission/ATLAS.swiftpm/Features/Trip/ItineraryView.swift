import SwiftUI

enum AddKind: String, CaseIterable, Identifiable {
    case flight, train, bus, drive, ferry, stay, place, restaurant
    var id: String { rawValue }

    var title: String {
        switch self {
        case .flight: "Flight"
        case .train: "Train"
        case .bus: "Bus"
        case .drive: "Drive"
        case .ferry: "Ferry"
        case .stay: "Stay"
        case .place: "Place"
        case .restaurant: "Restaurant"
        }
    }

    var symbol: String {
        switch self {
        case .flight, .train, .bus, .drive, .ferry: travelMode!.symbol
        case .stay: "bed.double.fill"
        case .place: "building.columns.fill"
        case .restaurant: "fork.knife"
        }
    }

    var travelMode: TravelMode? { TravelMode(rawValue: rawValue) }
    static let transport: [AddKind] = [.flight, .train, .bus, .drive, .ferry]
}

/// The universal Add menu: Flight, Train, Bus, Drive, Ferry, Stay, Place, Restaurant.
struct AddMenuContent: View {
    let onAdd: (AddKind) -> Void

    var body: some View {
        Section("Transportation") {
            ForEach(AddKind.transport) { kind in
                Button(kind.title, systemImage: kind.symbol) { onAdd(kind) }
            }
        }
        Section {
            Button("Stay", systemImage: AddKind.stay.symbol) { onAdd(.stay) }
            Button("Place", systemImage: AddKind.place.symbol) { onAdd(.place) }
            Button("Restaurant", systemImage: AddKind.restaurant.symbol) { onAdd(.restaurant) }
        }
    }
}

struct TripHeaderInfo {
    var eyebrow: String
    var eyebrowColor: Color
}

/// Trip header + filters (draggable) and the chronological itinerary.
struct ItinerarySheetRoot: View {
    let trip: Trip
    let days: [ItineraryDay]
    let header: TripHeaderInfo
    @Binding var filter: MapFilter
    let selection: MapTarget?
    let isReadOnly: Bool
    let permissions: SharingPermissions?
    let bottomInset: CGFloat
    let duePlans: Int
    var showsPicker = false
    var activeTripCount = 0
    let onSelect: (ItineraryRef) -> Void
    let onAdd: (AddKind) -> Void
    let onPicker: () -> Void
    let onCity: (String) -> Void
    let onOpenMemory: (Memory) -> Void
    let onMarkPastDone: () -> Void
    @ViewBuilder var tripMenu: () -> AnyView

    var body: some View {
        VStack(spacing: 0) {
            headerView
                .sheetDraggable()
            Divider().opacity(0.5)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        if duePlans > 0 && !isReadOnly {
                            reviewBanner.padding(.horizontal, Metrics.hPadding).padding(.top, 12)
                        }
                        if !trip.hasItinerary {
                            emptyState
                        } else if days.isEmpty {
                            ContentUnavailableView("Nothing in \(filter.title)", systemImage: filter.symbol,
                                                   description: Text("Try another filter to see the rest of your trip."))
                                .padding(.top, 24)
                        } else {
                            ForEach(days) { day in
                                Section {
                                    if day.entries.isEmpty {
                                        Text("No plans")
                                            .font(.footnote)
                                            .foregroundStyle(.tertiary)
                                            .padding(.horizontal, Metrics.hPadding)
                                            .padding(.vertical, 10)
                                    }
                                    ForEach(day.entries) { entry in
                                        Button { onSelect(entry.ref) } label: {
                                            ItineraryRow(entry: entry, isSelected: selection == .item(entry.ref))
                                        }
                                        .buttonStyle(RowButtonStyle())
                                        .id(entry.id)
                                    }
                                } header: {
                                    DayHeader(day: day)
                                }
                            }
                        }
                        memoriesStrip
                    }
                    .padding(.bottom, 12)
                }
                .contentMargins(.bottom, bottomInset, for: .scrollContent)
                .scrollIndicators(.hidden)
                .onChange(of: selection) { _, newValue in
                    guard case .item(let ref) = newValue,
                          let entry = days.flatMap(\.entries).first(where: { $0.ref == ref }) else { return }
                    withAnimation(.smooth) { proxy.scrollTo(entry.id, anchor: .center) }
                }
            }
        }
    }

    // MARK: Header

    private var headerView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(header.eyebrow)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(header.eyebrowColor)
                        .tracking(0.6)
                    Button(action: onPicker) {
                        HStack(spacing: 5) {
                            Text(trip.name)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            if showsPicker {
                                Image(systemName: "chevron.down.circle.fill")
                                    .font(.body)
                                    .foregroundStyle(.secondary, Color(.tertiarySystemFill))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(!showsPicker)
                    .accessibilityHint(showsPicker ? "Choose another trip" : "")
                    Text("\(trip.dateRangeText) · \(trip.destinationSummary)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(ItineraryBuilder.countsText(for: trip, permissions: permissions))
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    if !isReadOnly && trip.hasItinerary {
                        Menu { AddMenuContent(onAdd: onAdd) } label: {
                            Image(systemName: "plus")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(Color.accentColor, in: .circle)
                        }
                        .accessibilityLabel("Add to trip")
                    }
                    Menu { tripMenu() } label: {
                        Image(systemName: "ellipsis")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 34, height: 34)
                            .background(Color(.tertiarySystemFill), in: .circle)
                    }
                    .accessibilityLabel("Trip options")
                }
            }
            if activeTripCount > 1 {
                Button(action: onPicker) {
                    Label("\(activeTripCount) trips are active now. Switch", systemImage: "rectangle.stack")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderless)
            }
            let cities = trip.cityNames
            if cities.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(cities, id: \.self) { city in
                            Button { onCity(city) } label: {
                                Label(city, systemImage: "scope")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Color(.tertiarySystemFill), in: .capsule)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Focus map on \(city)")
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            if trip.hasItinerary {
                FilterChips(selection: $filter)
            }
        }
        .padding(.horizontal, Metrics.hPadding)
        .padding(.bottom, 10)
    }

    private var reviewBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "checklist").foregroundStyle(Palette.success)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Format.count(duePlans, "earlier plan")) not marked done")
                    .font(.subheadline.weight(.semibold))
                Text("ATLAS never marks things complete on its own.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Review", action: onMarkPastDone)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.bordered)
        }
        .padding(12)
        .cardBackground()
    }

    // MARK: Empty trip

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Start building your trip")
                .font(.headline)
            Text("Add the ways you'll get around, where you'll sleep, and what you want to see and eat. Everything appears on the map and in one timeline.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if !isReadOnly {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    Menu { ForEach(AddKind.transport) { k in Button(k.title, systemImage: k.symbol) { onAdd(k) } } } label: {
                        EmptyActionTile(title: "Add Transportation", symbol: "airplane", color: Palette.flight)
                    }
                    Button { onAdd(.stay) } label: { EmptyActionTile(title: "Add Stay", symbol: "bed.double.fill", color: Palette.stay) }
                    Button { onAdd(.place) } label: { EmptyActionTile(title: "Add Place", symbol: "building.columns.fill", color: Palette.place) }
                    Button { onAdd(.restaurant) } label: { EmptyActionTile(title: "Add Restaurant", symbol: "fork.knife", color: Palette.dining) }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(Metrics.hPadding)
    }

    // MARK: Memories

    @ViewBuilder
    private var memoriesStrip: some View {
        let showMemories = permissions?.memories ?? true
        let memories = trip.memories.sorted { $0.day == $1.day ? $0.createdAt < $1.createdAt : $0.day < $1.day }
        if showMemories && !memories.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Memories").sectionLabelStyle().padding(.horizontal, Metrics.hPadding)
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(memories) { memory in
                            Button { onOpenMemory(memory) } label: {
                                MemoryCard(memory: memory, showsPhotos: permissions == nil)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, Metrics.hPadding)
                }
                .scrollIndicators(.hidden)
            }
            .padding(.top, 20)
        }
    }
}

private struct EmptyActionTile: View {
    let title: String
    let symbol: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CategoryIcon(symbol: symbol, color: color, size: 34)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .padding(12)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: Metrics.corner, style: .continuous))
        .contentShape(.rect)
    }
}

struct DayHeader: View {
    let day: ItineraryDay

    var body: some View {
        HStack(spacing: 6) {
            Text(day.day.longText.uppercased())
                .font(.caption.weight(.bold))
            Text("—").font(.caption).foregroundStyle(.tertiary)
            Text(day.title.uppercased())
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if day.isToday {
                StatusBadge(text: "Today", color: .accentColor)
            }
            Spacer()
            if let n = day.dayNumber {
                Text("DAY \(n)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .tracking(0.4)
        .padding(.horizontal, Metrics.hPadding)
        .padding(.top, 14).padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.systemBackground))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct ItineraryRow: View {
    let entry: ItineraryEntry
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .trailing, spacing: 1) {
                if let time = entry.timeText {
                    Text(time)
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if let zone = entry.zoneText {
                        Text(zone).font(.caption2.weight(.medium)).foregroundStyle(.tertiary)
                    }
                } else {
                    Text("Anytime").font(.caption2.weight(.medium)).foregroundStyle(.tertiary)
                }
            }
            .frame(width: 62, alignment: .trailing)

            ZStack(alignment: .bottomTrailing) {
                CategoryIcon(symbol: entry.symbol, color: entry.color, size: 32)
                if entry.isDone {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white, Palette.success)
                        .background(Circle().fill(Color(.systemBackground)).padding(-1))
                        .offset(x: 4, y: 4)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .strikethrough(entry.isMuted)
                    if entry.arrivalDayOffset != 0 {
                        Text(entry.arrivalDayOffset > 0 ? "+\(entry.arrivalDayOffset)" : "\(entry.arrivalDayOffset)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.orange)
                            .accessibilityLabel(entry.arrivalDayOffset > 0 ? "arrives \(entry.arrivalDayOffset) day later" : "arrives the previous calendar day")
                    }
                }
                Text(entry.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let status = entry.statusText {
                StatusBadge(text: status, color: entry.isDone ? Palette.success : (entry.isMuted ? .secondary : entry.color))
            }
        }
        .padding(.horizontal, Metrics.hPadding)
        .padding(.vertical, 9)
        .background(isSelected ? entry.color.opacity(0.13) : .clear)
        .overlay(alignment: .leading) {
            if isSelected { Rectangle().fill(entry.color).frame(width: 3) }
        }
        .opacity(entry.isMuted ? 0.55 : 1)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color(.systemFill) : .clear)
    }
}
