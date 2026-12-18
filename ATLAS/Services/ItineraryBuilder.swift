import Foundation

/// A reference to one persistent itinerary record.
nonisolated enum ItineraryRef: Hashable {
    case journey(UUID), stay(UUID), visit(UUID), dining(UUID)

    var category: EventCategory {
        switch self {
        case .journey: .transport
        case .stay: .stay
        case .visit: .place
        case .dining: .dining
        }
    }
}

nonisolated enum ItineraryEntryKind: Hashable { case journey, checkIn, checkOut, visit, dining }

/// One row of the chronological itinerary. Stay check-in and check-out rows are
/// derived from the same Stay record.
struct ItineraryEntry: Identifiable, Hashable {
    let id: String
    let ref: ItineraryRef
    let kind: ItineraryEntryKind
    let day: DayKey
    let sortDate: Date
    let timeText: String?
    let zoneText: String?
    let title: String
    let subtitle: String
    let symbol: String
    let mode: TravelMode?
    let statusText: String?
    let isDone: Bool
    let isMuted: Bool
    let arrivalDayOffset: Int

    var category: EventCategory { ref.category }
}

struct ItineraryDay: Identifiable, Hashable {
    let day: DayKey
    let title: String
    let dayNumber: Int?
    let isToday: Bool
    let entries: [ItineraryEntry]
    var id: String { day.string }
}

enum ItineraryBuilder {
    /// All itinerary rows for a trip, sorted chronologically. `permissions` hides categories a
    /// friend did not share.
    static func entries(for trip: Trip, permissions: SharingPermissions? = nil) -> [ItineraryEntry] {
        var result: [ItineraryEntry] = []
        let allows: (EventCategory) -> Bool = { permissions?.allows($0) ?? true }

        if allows(.transport) {
            for j in trip.journeys {
                let tz = j.departureTimeZone
                let day = j.departureDay
                let sort = j.departureTime ?? day.date(hour: 9, minute: 0, in: tz)
                var subtitle = j.routeText
                if let arrival = j.currentArrival {
                    subtitle += " · Arr \(Format.time(arrival, in: j.arrivalTimeZone))"
                }
                result.append(ItineraryEntry(
                    id: "j-\(j.id)", ref: .journey(j.id), kind: .journey, day: day, sortDate: sort,
                    timeText: j.departureTime.map { Format.time($0, in: tz) },
                    zoneText: j.departureTime.map { Format.zoneAbbreviation(tz, at: $0) },
                    title: j.title, subtitle: subtitle, symbol: j.mode.symbol, mode: j.mode,
                    statusText: j.delayMinutes > 0 && j.status != .completed && j.status != .cancelled
                        ? "\(Format.duration(TimeInterval(j.delayMinutes * 60))) late"
                        : (j.status == .planned ? nil : j.status.title),
                    isDone: j.status == .completed, isMuted: j.status == .cancelled,
                    arrivalDayOffset: j.arrivalDayOffset))
            }
        }

        if allows(.stay) {
            for s in trip.stays {
                let tz = s.timeZone
                let nights = Format.count(s.nights, "night")
                let area = s.place?.city ?? ""
                let inSort = s.checkInTime ?? s.checkInDay.date(hour: 15, minute: 0, in: tz)
                let outSort = s.checkOutTime ?? s.checkOutDay.date(hour: 11, minute: 0, in: tz)
                let muted = s.bookingStatus == .cancelled
                result.append(ItineraryEntry(
                    id: "si-\(s.id)", ref: .stay(s.id), kind: .checkIn, day: s.checkInDay, sortDate: inSort,
                    timeText: s.checkInTime.map { Format.time($0, in: tz) }, zoneText: nil,
                    title: "Check in · \(s.name)", subtitle: [s.category.title, nights, area].filter { !$0.isEmpty }.joined(separator: " · "),
                    symbol: s.category.symbol, mode: nil,
                    statusText: s.bookingStatus == .cancelled ? "Cancelled" : nil,
                    isDone: s.bookingStatus == .completed, isMuted: muted, arrivalDayOffset: 0))
                result.append(ItineraryEntry(
                    id: "so-\(s.id)", ref: .stay(s.id), kind: .checkOut, day: s.checkOutDay, sortDate: outSort,
                    timeText: s.checkOutTime.map { Format.time($0, in: tz) }, zoneText: nil,
                    title: "Check out · \(s.name)", subtitle: area,
                    symbol: "door.left.hand.open", mode: nil, statusText: nil,
                    isDone: s.bookingStatus == .completed, isMuted: muted, arrivalDayOffset: 0))
            }
        }

        if allows(.place) {
            for v in trip.visits {
                let tz = v.timeZone
                let sort = v.time ?? v.day.date(hour: 23, minute: 58, in: tz)
                let category = v.place?.attractionCategory ?? .other
                result.append(ItineraryEntry(
                    id: "v-\(v.id)", ref: .visit(v.id), kind: .visit, day: v.day, sortDate: sort,
                    timeText: v.time.map { Format.time($0, in: tz) }, zoneText: nil,
                    title: v.name, subtitle: [category.title, v.place?.city ?? ""].filter { !$0.isEmpty }.joined(separator: " · "),
                    symbol: category.symbol, mode: nil,
                    statusText: v.status == .planned ? nil : v.status.title,
                    isDone: v.status == .visited, isMuted: v.status == .skipped, arrivalDayOffset: 0))
            }
        }

        if allows(.dining) {
            for d in trip.diningVisits {
                let tz = d.timeZone
                let sort = d.time ?? d.day.date(hour: 23, minute: 59, in: tz)
                let category = d.place?.diningCategory ?? .restaurant
                var detail = [d.place?.cuisine ?? category.title]
                if let p = d.partySize, d.status == .planned { detail.append("Party of \(p)") }
                if let r = d.rating, d.status == .visited { detail.append(String(repeating: "★", count: r)) }
                result.append(ItineraryEntry(
                    id: "d-\(d.id)", ref: .dining(d.id), kind: .dining, day: d.day, sortDate: sort,
                    timeText: d.time.map { Format.time($0, in: tz) }, zoneText: nil,
                    title: d.name, subtitle: detail.joined(separator: " · "),
                    symbol: category.symbol, mode: nil,
                    statusText: d.status == .planned ? (d.reservationReference.isEmpty ? nil : "Reserved") : d.status.title,
                    isDone: d.status == .visited, isMuted: d.status == .skipped, arrivalDayOffset: 0))
            }
        }

        return result.sorted {
            if $0.day != $1.day { return $0.day < $1.day }
            if $0.sortDate != $1.sortDate { return $0.sortDate < $1.sortDate }
            return $0.id < $1.id
        }
    }

    /// Date-organized itinerary. Filtering only hides rows; day titles always use all data.
    static func build(trip: Trip, filter: MapFilter = .all, permissions: SharingPermissions? = nil,
                      today: DayKey, includeEmptyDays: Bool = true) -> [ItineraryDay] {
        let all = entries(for: trip, permissions: permissions)
        let byDay = Dictionary(grouping: all, by: \.day)
        var days = Set(byDay.keys)
        if includeEmptyDays { days.formUnion(DayKey.range(trip.startDay, trip.endDay)) }

        return days.sorted().compactMap { day in
            let dayEntries = byDay[day] ?? []
            let visible = dayEntries.filter { filter.includes($0.category) }
            if filter != .all && visible.isEmpty { return nil }
            let inRange = day >= trip.startDay && day <= trip.endDay
            return ItineraryDay(
                day: day,
                title: title(for: day, entries: dayEntries, trip: trip),
                dayNumber: inRange ? trip.startDay.days(to: day) + 1 : nil,
                isToday: day == today,
                entries: visible)
        }
    }

    /// "Travel Day", the city you sleep in, or the dominant city of the day.
    static func title(for day: DayKey, entries: [ItineraryEntry], trip: Trip) -> String {
        if let stay = trip.stays.first(where: { $0.coversNight(of: day) }), let city = stay.place?.city, !city.isEmpty {
            return city
        }
        if entries.contains(where: { $0.kind == .journey }) { return "Travel Day" }
        var counts: [String: Int] = [:]
        for e in entries {
            if let city = city(of: e.ref, in: trip) { counts[city, default: 0] += 1 }
        }
        if let best = counts.max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }) { return best.key }
        return entries.isEmpty ? "Free Day" : "Plans"
    }

    private static func city(of ref: ItineraryRef, in trip: Trip) -> String? {
        switch ref {
        case .journey(let id): trip.journeys.first { $0.id == id }?.destination?.city
        case .stay(let id): trip.stays.first { $0.id == id }?.place?.city
        case .visit(let id): trip.visits.first { $0.id == id }?.place?.city
        case .dining(let id): trip.diningVisits.first { $0.id == id }?.place?.city
        }
    }

    /// Compact counts for the trip header.
    static func counts(for trip: Trip, permissions: SharingPermissions? = nil) -> [(EventCategory, Int)] {
        let p = permissions ?? .all
        return [
            (.transport, p.itinerary ? trip.journeys.count : 0),
            (.stay, p.stays ? trip.stays.count : 0),
            (.place, p.places ? trip.visits.count : 0),
            (.dining, p.dining ? trip.diningVisits.count : 0),
        ]
    }

    static func countsText(for trip: Trip, permissions: SharingPermissions? = nil) -> String {
        let c = counts(for: trip, permissions: permissions)
        let labels: [EventCategory: (String, String)] = [
            .transport: ("Journey", "Journeys"), .stay: ("Stay", "Stays"),
            .place: ("Place", "Places"), .dining: ("Restaurant", "Restaurants"),
        ]
        let nonZero = c.filter { $0.1 > 0 }
        if nonZero.isEmpty { return "Nothing planned yet" }
        return nonZero.map { cat, n in "\(n) \(n == 1 ? labels[cat]!.0 : labels[cat]!.1)" }.joined(separator: " · ")
    }
}
