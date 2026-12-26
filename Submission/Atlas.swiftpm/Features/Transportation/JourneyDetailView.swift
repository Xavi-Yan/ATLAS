import SwiftUI

/// One layout for every mode: service header → endpoints → schedule → route map →
/// operator & vehicle → additional information → memories.
struct JourneyDetailView: View {
    @Bindable var journey: Journey
    let isShared: Bool
    let memories: MemoryContext

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            serviceHeader
            RouteHeader(originCode: code(journey.origin), originName: journey.origin?.name ?? "Origin",
                        destinationCode: code(journey.destination), destinationName: journey.destination?.name ?? "Destination",
                        symbol: journey.mode.symbol, color: journey.mode.color)
            if !memories.isReadOnly, let trip = journey.trip {
                VStack(spacing: 10) {
                    PlansChangedSection(journey: journey, trip: trip)
                    StaffCardButton(journey: journey)
                }
            }
            schedule
            routeMap
            DetailSection(title: journey.mode == .drive ? "Drive" : "Service") {
                InfoGrid(items: serviceItems)
            }
            if journey.mode == .drive && !journey.waypoints.isEmpty {
                DetailSection(title: "Waypoints") {
                    VStack(spacing: 0) {
                        ForEach(Array(journey.waypoints.enumerated()), id: \.element.id) { i, w in
                            InfoRow(symbol: "\(i + 1).circle", label: w.name, value: String(format: "%.2f°, %.2f°", w.latitude, w.longitude), tint: Palette.road)
                            if i < journey.waypoints.count - 1 { RuleLine().padding(.leading, 48) }
                        }
                    }
                    .cardBackground()
                }
            }
            if !isShared && (!journey.bookingReference.isEmpty || !journey.notes.isEmpty) {
                DetailSection(title: "Additional Information") {
                    VStack(alignment: .leading, spacing: 0) {
                        if !journey.bookingReference.isEmpty {
                            InfoRow(symbol: "lock.fill", label: "Booking Reference", value: journey.bookingReference)
                        }
                        if !journey.notes.isEmpty {
                            if !journey.bookingReference.isEmpty { RuleLine().padding(.leading, 48) }
                            Text(journey.notes).font(.subheadline).padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .cardBackground()
                }
            }
            if !memories.isReadOnly {
                StatusPickerCard(title: "Status", options: JourneyStatus.allCases, label: \.title, selection: $journey.status)
                Text("You set this status. Atlas never marks a journey complete on its own and doesn't show live operational data.")
                    .font(.caption).foregroundStyle(Palette.textSecondary).padding(.horizontal, 4).padding(.top, -10)
            }
            if let trip = journey.trip {
                LinkedTripRow(trip: trip)
            }
            MemoriesSection(memories: journey.memories, context: memories)
        }
    }

    private func code(_ place: Place?) -> String {
        guard let place else { return "—" }
        if let code = place.code, !code.isEmpty { return code }
        return place.kind == .city ? place.name : place.city
    }

    private var serviceHeader: some View {
        HStack(spacing: 12) {
            CategoryIcon(symbol: journey.mode.symbol, color: journey.mode.color, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(journey.title).font(.atlas(.title3, .bold))
                Text(journey.departureDay.fullText).font(.subheadline).foregroundStyle(Palette.textSecondary)
            }
            Spacer()
            StatusBadge(text: journey.status.title, color: statusColor)
        }
        .accessibilityElement(children: .combine)
    }

    private var statusColor: Color {
        switch journey.status {
        case .completed: Palette.success
        case .cancelled: Palette.danger
        case .booked: journey.mode.color
        case .planned: Palette.textSecondary
        }
    }

    private var schedule: some View {
        HStack(alignment: .top, spacing: 0) {
            timeColumn(title: "Departs", scheduled: journey.departureTime, actual: journey.actualDeparture, expected: nil,
                       tz: journey.departureTimeZone, day: journey.departureDay, place: journey.origin, alignment: .leading,
                       extras: [journey.departureTerminal.isEmpty ? nil : "Terminal \(journey.departureTerminal)",
                                journey.departureGate.isEmpty ? nil : "Gate \(journey.departureGate)",
                                journey.platform.isEmpty ? nil : "Platform \(journey.platform)"].compactMap { $0 })
            Divider().frame(height: 70)
            timeColumn(title: "Arrives", scheduled: journey.arrivalTime, actual: journey.actualArrival,
                       expected: journey.delayMinutes > 0 ? journey.expectedArrival : nil,
                       tz: journey.arrivalTimeZone, day: journey.arrivalDay, place: journey.destination, alignment: .trailing,
                       extras: [journey.arrivalTerminal.isEmpty ? nil : "Terminal \(journey.arrivalTerminal)",
                                journey.arrivalGate.isEmpty ? nil : "Gate \(journey.arrivalGate)"].compactMap { $0 })
        }
        .padding(14)
        .cardBackground()
        .overlay(alignment: .bottom) {
            HStack(spacing: 16) {
                if let d = journey.duration { Label(Format.duration(d), systemImage: "clock") }
                if let km = journey.effectiveDistanceKm, km > 0.5 { Label(Format.distance(km: km), systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Palette.textSecondary)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Palette.paper, in: .capsule)
            .offset(y: 12)
        }
        .padding(.bottom, 6)
    }

    private func timeColumn(title: String, scheduled: Date?, actual: Date?, expected: Date?, tz: TimeZone, day: DayKey?, place: Place?,
                            alignment: HorizontalAlignment, extras: [String]) -> some View {
        VStack(alignment: alignment, spacing: 3) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(Palette.textSecondary)
            if let scheduled {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Format.time(scheduled, in: tz)).font(.atlas(.title2).monospacedDigit())
                        .strikethrough(expected != nil && actual == nil)
                    Text(Format.zoneAbbreviation(tz, at: scheduled)).font(.caption.weight(.semibold)).foregroundStyle(Palette.textSecondary)
                }
                Text(Format.day(scheduled, in: tz)).font(.caption).foregroundStyle(Palette.textSecondary)
            } else {
                Text("—").font(.atlas(.title2))
                Text(day?.weekdayText ?? "Time not set").font(.caption).foregroundStyle(Palette.textSecondary)
            }
            if let expected, actual == nil {
                Text("Now \(Format.time(expected, in: tz))").font(.atlas(.headline).monospacedDigit()).foregroundStyle(Palette.warning)
                if DayKey(expected, timeZone: tz) != day {
                    Text(Format.day(expected, in: tz)).font(.caption).foregroundStyle(Palette.warning)
                }
            }
            if let actual {
                Text("Actual \(Format.time(actual, in: tz))").font(.caption.weight(.semibold)).foregroundStyle(Palette.warning)
            }
            ForEach(extras, id: \.self) { Text($0).font(.caption.weight(.medium)) }
        }
        .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var routeMap: some View {
        if let geometry = journey.routeGeometry {
            let content = MapContentBuilder.content(journey: journey)
            VStack(alignment: .leading, spacing: 6) {
                MiniMapView(content: content, selection: .item(.journey(journey.id)), focusPoints: content.allPoints, maxZoom: 11)
                Label(geometry.source.title, systemImage: geometry.source.isExact ? "checkmark.seal" : "info.circle")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .padding(.horizontal, 4)
            }
        }
    }

    private var serviceItems: [InfoItem] {
        var items = [InfoItem(label: journey.mode.operatorLabel, value: journey.mode == .drive ? journey.vehicle : journey.operatorName)]
        if journey.mode != .drive || !journey.serviceNumber.isEmpty {
            items.append(InfoItem(label: journey.mode.serviceLabel, value: journey.serviceNumber, monospaced: true))
        }
        switch journey.mode {
        case .flight:
            items += [InfoItem(label: "Aircraft", value: journey.aircraft), InfoItem(label: "Cabin", value: journey.cabin),
                      InfoItem(label: "Seat", value: journey.seat, monospaced: true)]
        case .train:
            items += [InfoItem(label: "Platform", value: journey.platform, monospaced: true), InfoItem(label: "Carriage", value: journey.carriage, monospaced: true),
                      InfoItem(label: "Seat", value: journey.seat, monospaced: true)]
        case .bus:
            items += [InfoItem(label: "Seat", value: journey.seat, monospaced: true)]
        case .drive:
            items += [InfoItem(label: "Stops", value: journey.waypoints.isEmpty ? "" : "\(journey.waypoints.count)")]
        case .ferry:
            items += [InfoItem(label: "Vessel", value: journey.vessel)]
        }
        if let d = journey.duration { items.append(InfoItem(label: "Duration", value: Format.duration(d))) }
        if let km = journey.effectiveDistanceKm, km > 0.5 { items.append(InfoItem(label: "Distance", value: Format.distance(km: km))) }
        return items
    }
}

struct LinkedTripRow: View {
    let trip: Trip

    var body: some View {
        DetailSection(title: "Trip") {
            HStack(spacing: 12) {
                Image(systemName: "suitcase.rolling.fill").foregroundStyle(Palette.accent).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(trip.name).font(.atlas(.subheadline))
                    Text(trip.dateRangeText).font(.caption).foregroundStyle(Palette.textSecondary)
                }
                Spacer()
            }
            .padding(14)
            .cardBackground()
            .accessibilityElement(children: .combine)
        }
    }
}

extension MapContentBuilder {
    /// Route and endpoints of a single journey.
    static func content(journey j: Journey) -> MapContent {
        var content = MapContent()
        guard let g = j.routeGeometry else { return content }
        let target = MapTarget.item(.journey(j.id))
        content.routes = [MapRoute(id: "r-\(j.id)", target: target, mode: j.mode, points: Geo.unwrapped(g.points).map(MapProjection.project), source: g.source)]
        for place in [j.origin, j.destination].compactMap({ $0 }) where place.hasValidCoordinate {
            content.markers.append(MapMarker(id: "e-\(place.id)", target: target, kind: .endpoint, point: MapProjection.project(place.coordinate),
                                             coordinate: place.coordinate, symbol: j.mode.symbol, color: j.mode.color, title: place.name,
                                             label: place.code ?? place.city))
        }
        return content
    }

    /// A single place marker.
    static func content(place: Place, target: MapTarget, symbol: String, color: Color) -> MapContent {
        guard place.hasValidCoordinate else { return MapContent() }
        return MapContent(routes: [], markers: [MapMarker(id: "m-\(place.id)", target: target, kind: .poi, point: MapProjection.project(place.coordinate),
                                                          coordinate: place.coordinate, symbol: symbol, color: color, title: place.name)])
    }
}
