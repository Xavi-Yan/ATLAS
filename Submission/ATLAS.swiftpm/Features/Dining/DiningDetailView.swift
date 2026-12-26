import SwiftUI

/// The record of one dining experience: information first, not an advert.
struct DiningDetailView: View {
    @Bindable var dining: DiningVisit
    let isShared: Bool
    let memories: MemoryContext

    var body: some View {
        let category = dining.place?.diningCategory ?? .restaurant
        VStack(alignment: .leading, spacing: 18) {
            PlaceHeader(symbol: category.symbol, color: Palette.dining, title: dining.name,
                        subtitle: [dining.place?.cuisine ?? category.title, dining.place?.locality].compactMap { $0 }.joined(separator: " · "),
                        badge: StatusBadge(text: dining.status == .planned ? (dining.reservationReference.isEmpty ? "Planned" : "Reserved") : dining.status.title,
                                           color: dining.status == .visited ? Palette.success : (dining.status == .skipped ? Palette.textSecondary : Palette.dining)))

            InfoGrid(items: [
                InfoItem(label: "Date", value: dining.day.weekdayText),
                InfoItem(label: dining.status == .visited ? "Time" : "Reservation", value: dining.time.map { Format.time($0, in: dining.timeZone) } ?? "Any time"),
                InfoItem(label: "Party", value: dining.partySize.map { "\($0)" } ?? ""),
                InfoItem(label: "Price", value: dining.priceText ?? ""),
                InfoItem(label: "Cuisine", value: dining.place?.cuisine ?? ""),
                InfoItem(label: "Reference", value: isShared ? "" : dining.reservationReference, monospaced: true),
            ])

            if dining.status == .visited || dining.rating != nil {
                DetailSection(title: "Your Rating") {
                    HStack {
                        if memories.isReadOnly {
                            RatingView(rating: dining.rating ?? 0).font(.title3)
                        } else {
                            RatingPicker(rating: $dining.rating)
                        }
                        Spacer()
                        if !memories.isReadOnly {
                            Button {
                                dining.isFavorite.toggle()
                            } label: {
                                Label(dining.isFavorite ? "Favorite" : "Mark Favorite", systemImage: dining.isFavorite ? "heart.fill" : "heart")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(dining.isFavorite ? Palette.dining : Palette.textSecondary)
                            }
                            .buttonStyle(.plain)
                            .sensoryFeedback(.impact(weight: .light), trigger: dining.isFavorite)
                        } else if dining.isFavorite {
                            Label("Favorite", systemImage: "heart.fill").foregroundStyle(Palette.dining).font(.subheadline.weight(.semibold))
                        }
                    }
                    .padding(14)
                    .cardBackground()
                }
            }

            if !dining.favoriteDishes.isEmpty {
                DetailSection(title: "Favorite Dishes") {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(dining.favoriteDishes.enumerated()), id: \.offset) { i, dish in
                            HStack(spacing: 10) {
                                Image(systemName: "fork.knife").font(.caption).foregroundStyle(Palette.dining)
                                Text(dish).font(.subheadline)
                                Spacer()
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            if i < dining.favoriteDishes.count - 1 { RuleLine().padding(.leading, 38) }
                        }
                    }
                    .cardBackground()
                }
            }

            if let place = dining.place {
                MiniMapView(content: MapContentBuilder.content(place: place, target: .item(.dining(dining.id)), symbol: category.symbol, color: Palette.dining),
                            selection: .item(.dining(dining.id)), focusPoints: [MapProjection.project(place.coordinate)], maxZoom: 14)
            }

            if !memories.isReadOnly {
                StatusPickerCard(title: "Status", options: VisitStatus.allCases, label: \.title, selection: $dining.status)
            }
            if !isShared && !dining.notes.isEmpty {
                DetailSection(title: "Notes") {
                    Text(dining.notes).font(.subheadline).padding(14).frame(maxWidth: .infinity, alignment: .leading).cardBackground()
                }
            }
            if let history = historyText {
                Label(history, systemImage: "clock.arrow.circlepath").font(.footnote).foregroundStyle(Palette.textSecondary).padding(.horizontal, 4)
            }
            if let trip = dining.trip { LinkedTripRow(trip: trip) }
            MemoriesSection(memories: dining.memories, context: memories)
        }
    }

    private var historyText: String? {
        guard !isShared, let place = dining.place else { return nil }
        let visited = place.diningVisits.filter { $0.status == .visited && $0.trip?.isMine == true }.count
        guard visited > (dining.status == .visited ? 1 : 0) else { return nil }
        return "You've eaten here \(Format.count(visited, "time")) across your trips."
    }
}
