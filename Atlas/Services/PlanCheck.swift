import Foundation

/// A trip reduced to what checking it needs, so a form can test a change before it is saved.
nonisolated struct PlannedTrip {
    struct Spot: Hashable {
        let name: String
        let city: String
        let cityKey: String
        let coordinate: GeoCoordinate?
        let isAirport: Bool
    }

    struct Stay: Hashable {
        let id: UUID
        let symbol: String
        let spot: Spot
        var checkIn: DayKey
        var checkOut: DayKey
        let timeZone: TimeZone
        let arrivalRule: ArrivalRule?
        var ref: ItineraryRef { .stay(id) }
    }

    struct Leg: Hashable {
        let id: UUID
        let title: String
        let mode: TravelMode
        let origin: Spot
        let destination: Spot
        let departDay: DayKey
        let arriveDay: DayKey
        let departure: Date?
        let arrival: Date?
        let departureTimeZone: TimeZone
        let arrivalTimeZone: TimeZone
        var ref: ItineraryRef { .journey(id) }
    }

    /// A place or restaurant with a time.
    struct Plan: Hashable {
        let ref: ItineraryRef
        let name: String
        let symbol: String
        let day: DayKey
        let time: Date
        let timeZone: TimeZone
    }

    var startDay: DayKey
    var endDay: DayKey
    var stays: [Stay]
    var legs: [Leg]
    var plans: [Plan]
}

/// What a hotel says about arriving late, with the line it came from.
nonisolated struct ArrivalRule: Hashable, Codable, Sendable {
    /// Minutes after midnight on the check-in day. More than 1,440 means after midnight.
    var minutes: Int
    var line: String

    func cutoff(on day: DayKey, in timeZone: TimeZone) -> Date {
        day.date(hour: 0, minute: 0, in: timeZone).addingTimeInterval(TimeInterval(minutes * 60))
    }
}

/// One thing in a trip that doesn't add up. A question, never an error: it can't stop a save.
nonisolated struct PlanWarning: Identifiable, Hashable {
    enum Kind: String {
        case noStay, staysOverlap, noTransport, arrivesAfterCheckIn, lateArrival, journeysClash, airportChange, duringJourney
    }

    struct Item: Hashable, Identifiable {
        let ref: ItineraryRef
        let title: String
        let detail: String
        let symbol: String
        var id: ItineraryRef { ref }
    }

    /// Offered only when there is one obvious answer.
    struct Fix: Hashable {
        enum Edge { case checkIn, checkOut }
        let stayID: UUID
        let edge: Edge
        let day: DayKey
        var title: String { "Change \(edge == .checkIn ? "check-in" : "check-out") to \(day.shortText)" }
    }

    /// Nights without a stay, so "Add Stay" can start with them.
    struct Nights: Hashable { let checkIn: DayKey; let checkOut: DayKey }

    let kind: Kind
    let day: DayKey
    let title: String
    let detail: String
    let items: [Item]
    var fix: Fix?
    var nights: Nights?
    /// Names the records and the dates, so a hidden warning comes back when either changes.
    let id: String

    func involves(_ ref: ItineraryRef) -> Bool { items.contains { $0.ref == ref } }
}

/// Finds gaps and clashes in a trip.
///
/// Ordinary, exact Swift that works offline on every device. It only knows what is in Atlas:
/// it can't see opening hours, availability or live times.
nonisolated enum PlanCheck {
    /// Hotels closer than this don't need a planned journey between them.
    static let sameAreaKm = 30.0
    /// Airports can be far from the city they serve.
    static let airportAreaKm = 100.0

    static func warnings(in trip: PlannedTrip, today: DayKey) -> [PlanWarning] {
        let all = nightsWithoutStay(trip) + overlappingStays(trip) + stayArrivals(trip) + clashingJourneys(trip) + plansDuringJourneys(trip)
        return all.filter { ($0.nights.map { $0.checkOut.adding(days: -1) } ?? $0.day) >= today }
            .sorted { ($0.day, $0.kind.rawValue, $0.id) < ($1.day, $1.kind.rawValue, $1.id) }
    }

    /// The ones worth showing while an entry is being added or edited: they involve that entry and
    /// something already planned. Things that simply aren't planned yet wait for the trip page.
    static func warnings(for ref: ItineraryRef, in trip: PlannedTrip, today: DayKey) -> [PlanWarning] {
        warnings(in: trip, today: today).filter { $0.involves(ref) && $0.items.count > 1 && $0.kind != .noTransport }
    }

    // MARK: Nights

    private static func nightsWithoutStay(_ trip: PlannedTrip) -> [PlanWarning] {
        guard !trip.stays.isEmpty, trip.startDay < trip.endDay else { return [] }
        let legs = trip.legs.sorted { ($0.departDay, $0.arriveDay) < ($1.departDay, $1.arriveDay) }
        let home = legs.first?.origin

        struct Gap { var nights: [DayKey]; let spot: PlannedTrip.Spot?; let leg: PlannedTrip.Leg? }
        var gaps: [Gap] = []
        for night in DayKey.range(trip.startDay, trip.endDay).dropLast() {
            if trip.stays.contains(where: { night >= $0.checkIn && night < $0.checkOut }) { continue }
            // Asleep on the way.
            if legs.contains(where: { $0.departDay <= night && $0.arriveDay > night }) { continue }
            // Not left yet.
            if let first = legs.first, night < first.departDay, !trip.stays.contains(where: { $0.checkIn <= night }) { continue }

            let leg = legs.last { $0.arriveDay <= night }
            let stay = trip.stays.filter { $0.checkIn <= night }.max { $0.checkIn < $1.checkIn }
            let cameByLeg = leg.map { l in stay.map { l.arriveDay > $0.checkIn } ?? true } ?? false
            let spot = cameByLeg ? leg?.destination : stay?.spot
            // Back home.
            if cameByLeg, let spot, let home, sameArea(spot, home) { continue }

            if let last = gaps.last, last.nights.last?.adding(days: 1) == night, last.spot == spot {
                gaps[gaps.count - 1].nights.append(night)
            } else {
                gaps.append(Gap(nights: [night], spot: spot, leg: cameByLeg ? leg : nil))
            }
        }

        return gaps.map { gap in
            let first = gap.nights[0], after = gap.nights.last!.adding(days: 1)
            func isHere(_ other: PlannedTrip.Spot) -> Bool { gap.spot.map { sameArea($0, other) } ?? true }
            let previous = trip.stays.first { $0.checkOut == first && isHere($0.spot) }
            let next = trip.stays.first { $0.checkIn == after && isHere($0.spot) }
            let leaving = next == nil ? legs.first { $0.departDay == after && isHere($0.origin) } : nil

            var fix: PlanWarning.Fix?
            if let next, previous == nil, gap.spot != nil {
                fix = .init(stayID: next.id, edge: .checkIn, day: first)
            } else if let previous, leaving != nil {
                fix = .init(stayID: previous.id, edge: .checkOut, day: after)
            }
            // A stay that ended doesn't say where the next night is.
            let city = next?.spot.city ?? (gap.leg != nil || leaving != nil ? gap.spot?.city : nil) ?? ""
            let dates = gap.nights.count == 1 ? first.weekdayText : nightsText(first, gap.nights.last!)
            return PlanWarning(
                kind: .noStay, day: first,
                title: "No stay planned for \(dates)\(city.isEmpty ? "" : " in \(city)")",
                detail: "\(Format.count(gap.nights.count, "night")) without somewhere to sleep.",
                items: [gap.leg.map(arriving), previous.map(item), next.map(item), leaving.map(departing)].compactMap { $0 },
                fix: fix, nights: .init(checkIn: first, checkOut: after),
                id: "noStay|\(gap.spot?.cityKey ?? "")|\(first)|\(after)")
        }
    }

    private static func overlappingStays(_ trip: PlannedTrip) -> [PlanWarning] {
        pairs(trip.stays.sorted { ($0.checkIn, $0.checkOut) < ($1.checkIn, $1.checkOut) }).compactMap { a, b in
            // The same hotel twice is two rooms.
            guard b.checkIn < a.checkOut, b.checkIn < b.checkOut, a.spot.name != b.spot.name || a.spot.cityKey != b.spot.cityKey else { return nil }
            let nights = b.checkIn.days(to: min(a.checkOut, b.checkOut))
            return PlanWarning(
                kind: .staysOverlap, day: b.checkIn,
                title: "Two stays on \(nights == 1 ? b.checkIn.weekdayText : nightsText(b.checkIn, b.checkIn.adding(days: nights - 1)))",
                detail: "\(a.spot.name) and \(b.spot.name) overlap for \(Format.count(nights, "night")).",
                items: [item(a), item(b)],
                id: "staysOverlap|\(a.id)|\(a.checkIn)|\(a.checkOut)|\(b.id)|\(b.checkIn)|\(b.checkOut)")
        }
    }

    // MARK: Getting to each stay

    private static func stayArrivals(_ trip: PlannedTrip) -> [PlanWarning] {
        let stays = trip.stays.sorted { ($0.checkIn, $0.checkOut) < ($1.checkIn, $1.checkOut) }
        var result: [PlanWarning] = []
        for (index, stay) in stays.enumerated() {
            let previous = index > 0 ? stays[index - 1] : nil
            func bringsHere(_ leg: PlannedTrip.Leg) -> Bool {
                if let previous { return isCloser(leg.destination, to: stay.spot, than: previous.spot) }
                return sameArea(leg.destination, stay.spot) && !sameArea(leg.origin, stay.spot)
            }
            if let previous, sameArea(previous.spot, stay.spot) { continue }
            let since = previous?.checkIn ?? trip.startDay
            var onTime = trip.legs.filter { $0.arriveDay >= min(since, stay.checkIn) && $0.arriveDay <= stay.checkIn }
                .sorted { ($0.arriveDay, $0.arrival ?? .distantPast) < ($1.arriveDay, $1.arrival ?? .distantPast) }
            // A day trip there and back doesn't count as getting there.
            onTime = previous == nil || onTime.last.map(bringsHere) == true ? onTime.filter(bringsHere) : []

            if let last = onTime.filter({ $0.arriveDay == stay.checkIn && sameArea($0.destination, stay.spot) }).max(by: { ($0.arrival ?? .distantPast) < ($1.arrival ?? .distantPast) }),
               let arrival = last.arrival, let rule = stay.arrivalRule, arrival > rule.cutoff(on: stay.checkIn, in: stay.timeZone) {
                let cutoff = Format.time(rule.cutoff(on: stay.checkIn, in: stay.timeZone), in: stay.timeZone)
                result.append(PlanWarning(
                    kind: .lateArrival, day: stay.checkIn,
                    title: "You arrive in \(stay.spot.city) after \(cutoff)",
                    detail: rule.line.isEmpty ? "\(stay.spot.name) has a rule about arriving late." : "\(stay.spot.name) says: “\(rule.line)”",
                    items: [arriving(last), item(stay)],
                    id: "lateArrival|\(last.id)|\(Int(arrival.timeIntervalSince1970))|\(stay.id)|\(stay.checkIn)|\(rule.minutes)"))
            }
            guard onTime.isEmpty else { continue }

            // Arriving during the stay, unless it is a trip out and back.
            let late = trip.legs.filter { leg in
                leg.arriveDay > stay.checkIn && leg.arriveDay <= stay.checkOut && bringsHere(leg) && sameArea(leg.destination, stay.spot)
                    && !trip.legs.contains { $0.departDay >= stay.checkIn && $0.departDay <= leg.departDay && $0.id != leg.id && sameArea($0.origin, stay.spot) }
            }.min { $0.arriveDay < $1.arriveDay }
            if let late {
                let days = stay.checkIn.days(to: late.arriveDay)
                result.append(PlanWarning(
                    kind: .arrivesAfterCheckIn, day: stay.checkIn,
                    title: "You reach \(stay.spot.city) \(days == 1 ? "a day" : "\(days) days") after check-in",
                    detail: "The stay starts \(stay.checkIn.weekdayText), but \(late.title) arrives \(late.arriveDay.weekdayText).",
                    items: [arriving(late), item(stay)],
                    fix: late.arriveDay < stay.checkOut ? .init(stayID: stay.id, edge: .checkIn, day: late.arriveDay) : nil,
                    id: "arrivesAfterCheckIn|\(late.id)|\(late.arriveDay)|\(stay.id)|\(stay.checkIn)"))
            } else if let previous, let a = previous.spot.coordinate, let b = stay.spot.coordinate {
                result.append(PlanWarning(
                    kind: .noTransport, day: stay.checkIn,
                    title: "No transport planned from \(previous.spot.city) to \(stay.spot.city)",
                    detail: "The two stays are \(Format.distance(km: Geo.distanceKm(a, b))) apart.",
                    items: [item(previous), item(stay)],
                    id: "noTransport|\(previous.id)|\(previous.checkOut)|\(stay.id)|\(stay.checkIn)"))
            }
        }
        return result
    }

    // MARK: Journeys

    private static func clashingJourneys(_ trip: PlannedTrip) -> [PlanWarning] {
        let legs = trip.legs.filter { $0.departure != nil }.sorted { $0.departure! < $1.departure! }
        return zip(legs, legs.dropFirst()).compactMap { a, b in
            guard let landing = a.arrival, let leaving = b.departure else { return nil }
            let key = "\(a.id)|\(Int(landing.timeIntervalSince1970))|\(b.id)|\(Int(leaving.timeIntervalSince1970))"
            if leaving < landing {
                return PlanWarning(
                    kind: .journeysClash, day: b.departDay,
                    title: "\(b.title) leaves before \(a.title) arrives",
                    detail: "You arrive at \(Format.time(landing, in: a.arrivalTimeZone)), and the next one leaves at \(Format.time(leaving, in: b.departureTimeZone)).",
                    items: [arriving(a), departing(b)], id: "journeysClash|\(key)")
            }
            // A night in between leaves time to change airports.
            let sleepsBetween = b.departDay > a.arriveDay && trip.stays.contains { a.arriveDay >= $0.checkIn && a.arriveDay < $0.checkOut }
            guard a.mode == .flight, b.mode == .flight, a.destination != b.origin, leaving.timeIntervalSince(landing) < 24 * 3600, !sleepsBetween else { return nil }
            return PlanWarning(
                kind: .airportChange, day: b.departDay,
                title: "\(b.title) leaves from a different airport",
                detail: "You land at \(a.destination.name) and leave from \(b.origin.name), \(Format.duration(leaving.timeIntervalSince(landing))) later.",
                items: [arriving(a), departing(b)], id: "airportChange|\(key)|\(a.destination.name)|\(b.origin.name)")
        }
    }

    private static func plansDuringJourneys(_ trip: PlannedTrip) -> [PlanWarning] {
        trip.legs.flatMap { leg in
            guard let start = leg.departure, let end = leg.arrival else { return [PlanWarning]() }
            return trip.plans.filter { $0.time > start && $0.time < end }.map { plan in
                PlanWarning(
                    kind: .duringJourney, day: plan.day,
                    title: "\(plan.name) is planned while you're traveling",
                    detail: "\(leg.title) arrives at \(Format.time(end, in: leg.arrivalTimeZone)).",
                    items: [arriving(leg), .init(ref: plan.ref, title: plan.name, detail: "\(plan.day.weekdayText) · \(Format.time(plan.time, in: plan.timeZone))", symbol: plan.symbol)],
                    id: "duringJourney|\(leg.id)|\(Int(start.timeIntervalSince1970))|\(Int(end.timeIntervalSince1970))|\(plan.ref)|\(Int(plan.time.timeIntervalSince1970))")
            }
        }
    }

    // MARK: Helpers

    static func sameArea(_ a: PlannedTrip.Spot, _ b: PlannedTrip.Spot) -> Bool {
        if a.cityKey == b.cityKey, !a.city.isEmpty { return true }
        guard let x = a.coordinate, let y = b.coordinate else { return false }
        return Geo.distanceKm(x, y) < (a.isAirport || b.isAirport ? airportAreaKm : sameAreaKm)
    }

    private static func isCloser(_ spot: PlannedTrip.Spot, to a: PlannedTrip.Spot, than b: PlannedTrip.Spot) -> Bool {
        guard let s = spot.coordinate, let x = a.coordinate, let y = b.coordinate else { return spot.cityKey == a.cityKey }
        return Geo.distanceKm(s, x) < Geo.distanceKm(s, y)
    }

    private static func pairs<T>(_ values: [T]) -> [(T, T)] {
        values.indices.flatMap { i in values[(i + 1)...].map { (values[i], $0) } }
    }

    /// "May 25–27", or "Apr 30 – May 2".
    private static func nightsText(_ first: DayKey, _ last: DayKey) -> String {
        first.month == last.month && first.year == last.year ? "\(first.shortText)–\(last.day)" : "\(first.shortText) – \(last.shortText)"
    }

    private static func item(_ stay: PlannedTrip.Stay) -> PlanWarning.Item {
        .init(ref: stay.ref, title: stay.spot.name, detail: "\(stay.checkIn.weekdayText) – \(stay.checkOut.weekdayText)", symbol: stay.symbol)
    }

    private static func arriving(_ leg: PlannedTrip.Leg) -> PlanWarning.Item {
        .init(ref: leg.ref, title: leg.title,
              detail: "Arrives \(([leg.arriveDay.weekdayText] + (leg.arrival.map { [Format.time($0, in: leg.arrivalTimeZone)] } ?? [])).joined(separator: " · "))",
              symbol: leg.mode.symbol)
    }

    private static func departing(_ leg: PlannedTrip.Leg) -> PlanWarning.Item {
        .init(ref: leg.ref, title: leg.title,
              detail: "Leaves \(([leg.departDay.weekdayText] + (leg.departure.map { [Format.time($0, in: leg.departureTimeZone)] } ?? [])).joined(separator: " · "))",
              symbol: leg.mode.symbol)
    }
}

// MARK: - Reading saved trips and unsaved forms

nonisolated extension PlannedTrip.Spot {
    init(_ place: Place) {
        self.init(name: place.name, city: place.city.isEmpty ? place.name : place.city, cityKey: place.cityKey,
                  coordinate: place.hasValidCoordinate ? place.coordinate : nil, isAirport: place.kind == .airport)
    }

    init(_ entry: CatalogEntry) {
        self.init(name: entry.name, city: entry.city.isEmpty ? entry.name : entry.city,
                  cityKey: "\(entry.city.lowercased())|\(entry.countryCode.uppercased())",
                  coordinate: entry.coordinate.isValid ? entry.coordinate : nil, isAirport: entry.placeKind == .airport)
    }
}

extension Trip {
    /// Everything that is still planned or done. Cancelled and skipped items don't count.
    var plannedTrip: PlannedTrip {
        PlannedTrip(
            startDay: startDay, endDay: endDay,
            stays: stays.filter { $0.bookingStatus != .cancelled }.compactMap { s in
                s.place.map {
                    .init(id: s.id, symbol: s.category.symbol, spot: .init($0), checkIn: s.checkInDay, checkOut: s.checkOutDay, timeZone: s.timeZone, arrivalRule: s.arrivalRule)
                }
            },
            legs: journeys.filter { $0.status != .cancelled }.compactMap { j in
                guard let origin = j.origin, let destination = j.destination else { return nil }
                let arrival = j.currentArrival
                return .init(id: j.id, title: j.title, mode: j.mode, origin: .init(origin), destination: .init(destination), departDay: j.departureDay,
                             arriveDay: arrival.map { DayKey($0, timeZone: j.arrivalTimeZone) } ?? j.departureDay,
                             departure: j.departureTime, arrival: arrival, departureTimeZone: j.departureTimeZone, arrivalTimeZone: j.arrivalTimeZone)
            },
            plans: visits.filter { $0.status == .planned }.compactMap { v in
                v.time.map { .init(ref: .visit(v.id), name: v.name, symbol: (v.place?.attractionCategory ?? .other).symbol, day: v.day, time: $0, timeZone: v.timeZone) }
            } + diningVisits.filter { $0.status == .planned }.compactMap { d in
                d.time.map { .init(ref: .dining(d.id), name: d.name, symbol: (d.place?.diningCategory ?? .restaurant).symbol, day: d.day, time: $0, timeZone: d.timeZone) }
            })
    }

    /// Your own current and upcoming trips are checked; finished and friends' trips never are.
    func isCheckable(today: DayKey) -> Bool { isMine && lifecycle(today: today) != .past }

    func planWarnings(today: DayKey) -> [PlanWarning] {
        guard isCheckable(today: today) else { return [] }
        return PlanCheck.warnings(in: plannedTrip, today: today)
    }

    /// Warnings the traveler said are fine.
    var hiddenWarnings: Set<String> {
        get { JSONCoding.decode(Set<String>.self, from: hiddenWarningsData) ?? [] }
        set { hiddenWarningsData = newValue.isEmpty ? nil : JSONCoding.encode(newValue) }
    }
}

nonisolated extension PlannedTrip {
    /// The trip as it would be with this entry saved.
    func with(_ stay: Stay) -> PlannedTrip {
        var copy = self
        copy.stays.removeAll { $0.id == stay.id }
        copy.stays.append(stay)
        return copy
    }

    func with(_ leg: Leg) -> PlannedTrip {
        var copy = self
        copy.legs.removeAll { $0.id == leg.id }
        copy.legs.append(leg)
        return copy
    }
}
