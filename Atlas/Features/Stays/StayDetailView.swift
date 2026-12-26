import SwiftUI

struct StayDetailView: View {
    @Bindable var stay: Stay
    let isShared: Bool
    let memories: MemoryContext

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PlaceHeader(symbol: stay.category.symbol, color: Palette.stay,
                        title: isShared ? "\(stay.category.title) in \(stay.place?.city ?? "town")" : stay.name,
                        subtitle: [stay.category.title, stay.place?.locality].compactMap { $0 }.joined(separator: " · "),
                        badge: StatusBadge(text: stay.bookingStatus.title, color: stay.bookingStatus == .completed ? Palette.success : Palette.stay))

            HStack(spacing: 0) {
                milestone("Check-in", day: stay.checkInDay, time: stay.checkInTime, alignment: .leading)
                VStack(spacing: 2) {
                    Image(systemName: "moon.stars.fill").foregroundStyle(Palette.stay)
                    Text(Format.count(stay.nights, "night")).font(.caption.weight(.semibold))
                }
                .frame(width: 80)
                milestone("Check-out", day: stay.checkOutDay, time: stay.checkOutTime, alignment: .trailing)
            }
            .padding(14)
            .cardBackground()

            if !isShared {
                if let place = stay.place {
                    MiniMapView(content: MapContentBuilder.content(place: place, target: .item(.stay(stay.id)), symbol: stay.category.symbol, color: Palette.stay),
                                selection: .item(.stay(stay.id)), focusPoints: [MapProjection.project(place.coordinate)], maxZoom: 13.5)
                }
                DetailSection(title: "Reservation") {
                    VStack(spacing: 0) {
                        InfoRow(symbol: "mappin.and.ellipse", label: "Address", value: stay.place?.address ?? stay.place?.locality ?? "—")
                        if !stay.roomDetails.isEmpty { RuleLine().padding(.leading, 48); InfoRow(symbol: "bed.double", label: "Room", value: stay.roomDetails) }
                        if !stay.confirmationCode.isEmpty { RuleLine().padding(.leading, 48); InfoRow(symbol: "lock.fill", label: "Confirmation", value: stay.confirmationCode) }
                        if let rule = stay.arrivalRule {
                            RuleLine().padding(.leading, 48)
                            InfoRow(symbol: "moon.zzz", label: "Arriving after \(Format.time(rule.cutoff(on: stay.checkInDay, in: stay.timeZone), in: stay.timeZone))",
                                    value: rule.line.isEmpty ? "Tell the hotel" : rule.line)
                        }
                        if let price = stay.price { RuleLine().padding(.leading, 48); InfoRow(symbol: "creditcard", label: "Price", value: Format.price(price, currency: stay.currencyCode)) }
                        if let brand = stay.place?.brand { RuleLine().padding(.leading, 48); InfoRow(symbol: "building.2", label: "Brand", value: brand) }
                    }
                    .cardBackground()
                }
                Label("Reservation details are private and never shared with friends.", systemImage: "lock")
                    .font(.caption).foregroundStyle(Palette.textSecondary).padding(.horizontal, 4).padding(.top, -10)
                if !stay.notes.isEmpty {
                    DetailSection(title: "Notes") {
                        Text(stay.notes).font(.subheadline).padding(14).frame(maxWidth: .infinity, alignment: .leading).cardBackground()
                    }
                }
            }
            if !memories.isReadOnly {
                StatusPickerCard(title: "Status", options: BookingStatus.allCases, label: \.title, selection: $stay.bookingStatus)
            }
            if let trip = stay.trip { LinkedTripRow(trip: trip) }
            MemoriesSection(memories: stay.memories, context: memories)
        }
    }

    private func milestone(_ title: String, day: DayKey, time: Date?, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 3) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(Palette.textSecondary)
            Text(day.weekdayText).font(.atlas(.headline))
            Text(time.map { Format.time($0, in: stay.timeZone) } ?? "Any time").font(.subheadline).foregroundStyle(Palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)
        .accessibilityElement(children: .combine)
    }
}

/// Header shared by stay, place and restaurant details.
struct PlaceHeader: View {
    let symbol: String
    let color: Color
    let title: String
    let subtitle: String
    let badge: StatusBadge?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            CategoryIcon(symbol: symbol, color: color, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.atlas(.title3, .bold)).fixedSize(horizontal: false, vertical: true)
                Text(subtitle).font(.subheadline).foregroundStyle(Palette.textSecondary)
            }
            Spacer(minLength: 4)
            if let badge { badge }
        }
        .accessibilityElement(children: .combine)
    }
}
