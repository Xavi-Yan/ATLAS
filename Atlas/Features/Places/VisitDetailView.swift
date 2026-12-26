import SwiftUI

struct VisitDetailView: View {
    @Bindable var visit: Visit
    let isShared: Bool
    let memories: MemoryContext

    var body: some View {
        let category = visit.place?.attractionCategory ?? .other
        VStack(alignment: .leading, spacing: 18) {
            PlaceHeader(symbol: category.symbol, color: Palette.place, title: visit.name,
                        subtitle: [category.title, visit.place?.locality].compactMap { $0 }.joined(separator: " · "),
                        badge: visit.status == .planned ? nil : StatusBadge(text: visit.status.title, color: visit.status == .visited ? Palette.success : Palette.textSecondary))

            VStack(spacing: 0) {
                InfoRow(symbol: "calendar", label: "Date", value: visit.day.fullText, tint: Palette.place)
                RuleLine().padding(.leading, 48)
                InfoRow(symbol: "clock", label: "Time", value: visit.time.map { Format.time($0, in: visit.timeZone) } ?? "Any time", tint: Palette.place)
                if let others = otherVisitsText {
                    RuleLine().padding(.leading, 48)
                    InfoRow(symbol: "arrow.triangle.2.circlepath", label: "Your history", value: others, tint: Palette.place)
                }
            }
            .cardBackground()

            if let place = visit.place {
                MiniMapView(content: MapContentBuilder.content(place: place, target: .item(.visit(visit.id)), symbol: category.symbol, color: Palette.place),
                            selection: .item(.visit(visit.id)), focusPoints: [MapProjection.project(place.coordinate)], maxZoom: 13.5)
            }
            if !memories.isReadOnly {
                StatusPickerCard(title: "Status", options: VisitStatus.allCases, label: \.title, selection: $visit.status)
            }
            if !isShared && !visit.notes.isEmpty {
                DetailSection(title: "Notes") {
                    Text(visit.notes).font(.subheadline).padding(14).frame(maxWidth: .infinity, alignment: .leading).cardBackground()
                }
            }
            if let trip = visit.trip { LinkedTripRow(trip: trip) }
            MemoriesSection(memories: visit.memories, context: memories)
        }
    }

    /// Place and Visit are separate, so the same landmark across trips is one identity.
    private var otherVisitsText: String? {
        guard let place = visit.place, !isShared else { return nil }
        let others = place.visits.filter { $0.id != visit.id && $0.trip?.isMine == true }
        guard !others.isEmpty else { return nil }
        return "Also on \(Format.count(others.count, "other trip"))"
    }
}
