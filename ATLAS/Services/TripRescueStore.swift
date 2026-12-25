import Foundation

// Connects TripRescue's plain values to the saved trip: reading records, applying a plan, undoing it.

/// What "Undo" needs to put back, saved with the journey so it survives relaunching the app.
nonisolated struct RescueUndo: Codable, Equatable, Sendable {
    struct Stop: Codable, Equatable, Sendable {
        var dayKey: String
        var time: Date?
        var status: String
    }
    var previousArrival: Date?
    var newArrival: Date
    var stopID: UUID?
    var before: Stop?
    var after: Stop?
    var summary: String
}

extension Journey {
    /// The latest known arrival: the delayed one, if the traveler reported a delay.
    var currentArrival: Date? { expectedArrival ?? arrivalTime }

    var delayMinutes: Int {
        guard let arrivalTime, let expectedArrival else { return 0 }
        return Int((expectedArrival.timeIntervalSince(arrivalTime) / 60).rounded())
    }

    var rescueUndo: RescueUndo? {
        get { JSONCoding.decode(RescueUndo.self, from: rescueUndoData) }
        set { rescueUndoData = newValue.map { JSONCoding.encode($0) } }
    }

    /// Only journeys that are still ahead, with a scheduled arrival to compare against.
    func canReportDelay(today: DayKey) -> Bool {
        guard let currentArrival, destination != nil, status == .planned || status == .booked else { return false }
        return DayKey(currentArrival, timeZone: arrivalTimeZone) >= today
    }

    var rescueJourney: RescueJourney? {
        guard let arrivalTime, let destination else { return nil }
        return RescueJourney(id: id, mode: mode, title: serviceNumber.isEmpty ? operatorName : serviceNumber,
                             originCity: origin?.city ?? "", destinationCity: destination.city.isEmpty ? destination.name : destination.city,
                             scheduledArrival: arrivalTime, timeZone: arrivalTimeZone,
                             coordinate: destination.hasValidCoordinate ? destination.coordinate : nil)
    }
}

extension Trip {
    /// Plans that are still ahead. Finished, skipped and cancelled items can't be affected.
    var rescueTrip: RescueTrip {
        func make(_ ref: ItineraryRef, _ kind: RescueStop.Kind, _ place: Place?, name: String, symbol: String, day: DayKey, time: Date?,
                  tz: TimeZone, reserved: Bool = false) -> RescueStop {
            RescueStop(ref: ref, kind: kind, name: name, symbol: symbol, day: day, time: time, timeZone: tz, hasReservation: reserved,
                       coordinate: place.flatMap { $0.hasValidCoordinate ? $0.coordinate : nil }, cityKey: place?.cityKey ?? "")
        }
        var stops: [RescueStop] = []
        for v in visits where v.status == .planned {
            stops.append(make(.visit(v.id), .visit, v.place, name: v.name, symbol: (v.place?.attractionCategory ?? .other).symbol,
                              day: v.day, time: v.time, tz: v.timeZone))
        }
        for d in diningVisits where d.status == .planned {
            stops.append(make(.dining(d.id), .dining, d.place, name: d.name, symbol: (d.place?.diningCategory ?? .restaurant).symbol,
                              day: d.day, time: d.time, tz: d.timeZone, reserved: !d.reservationReference.isEmpty))
        }
        let activeStays = stays.filter { $0.bookingStatus != .cancelled }
        for s in activeStays where s.bookingStatus != .completed {
            var stop = make(.stay(s.id), .checkIn, s.place, name: s.name, symbol: s.category.symbol,
                            day: s.checkInDay, time: s.checkInTime, tz: s.timeZone, reserved: true)
            stop.arrivalRule = s.arrivalRule
            stops.append(stop)
        }
        for j in journeys where j.status == .planned || j.status == .booked {
            stops.append(make(.journey(j.id), .departure, j.origin, name: j.title, symbol: j.mode.symbol,
                              day: j.departureDay, time: j.departureTime, tz: j.departureTimeZone, reserved: true))
        }
        let nights = activeStays.map { RescueTrip.Night(cityKey: $0.place?.cityKey ?? "", checkIn: $0.checkInDay, checkOut: $0.checkOutDay) }
        return RescueTrip(endDay: endDay, stops: stops, nights: nights)
    }
}

extension TripRescue {
    /// Saves the new arrival and, when an option is chosen, the one moved stop. The scheduled
    /// arrival is never overwritten.
    static func apply(_ plan: RescuePlan, option: RescueOption?, journey: Journey, trip: Trip) {
        var undo = RescueUndo(previousArrival: journey.expectedArrival, newArrival: plan.newArrival, summary: "Arrival changed to \(plan.newArrivalText)")
        journey.expectedArrival = plan.delayMinutes == 0 ? nil : plan.newArrival
        if let stop = plan.flexible, let option, let before = state(of: stop.ref, in: trip) {
            let after = RescueUndo.Stop(dayKey: option.day.string, time: option.kind == .skip ? before.time : option.time,
                                        status: option.kind == .skip ? VisitStatus.skipped.rawValue : before.status)
            set(after, on: stop.ref, in: trip)
            undo.stopID = stop.ref.recordID
            undo.before = before
            undo.after = after
            undo.summary = option.kind == .skip ? "\(stop.name) skipped" : "\(stop.name) moved to \(option.title)"
        }
        journey.rescueUndo = undo
        trip.touch()
    }

    /// Puts back what `apply` changed. A stop the traveler has edited since is left alone.
    @discardableResult
    static func undo(journey: Journey, trip: Trip) -> Bool {
        guard let undo = journey.rescueUndo else { return false }
        journey.expectedArrival = undo.previousArrival
        journey.rescueUndo = nil
        trip.touch()
        guard let id = undo.stopID, let before = undo.before else { return true }
        for ref in [ItineraryRef.visit(id), .dining(id)] where state(of: ref, in: trip) != nil {
            guard state(of: ref, in: trip) == undo.after else { return false }
            set(before, on: ref, in: trip)
        }
        return true
    }

    private static func state(of ref: ItineraryRef, in trip: Trip) -> RescueUndo.Stop? {
        switch ref {
        case .visit(let id): trip.visits.first { $0.id == id }.map { .init(dayKey: $0.dayKey, time: $0.time, status: $0.statusRaw) }
        case .dining(let id): trip.diningVisits.first { $0.id == id }.map { .init(dayKey: $0.dayKey, time: $0.time, status: $0.statusRaw) }
        default: nil
        }
    }

    private static func set(_ value: RescueUndo.Stop, on ref: ItineraryRef, in trip: Trip) {
        if case .visit(let id) = ref, let v = trip.visits.first(where: { $0.id == id }) {
            v.dayKey = value.dayKey; v.time = value.time; v.statusRaw = value.status
        } else if case .dining(let id) = ref, let d = trip.diningVisits.first(where: { $0.id == id }) {
            d.dayKey = value.dayKey; d.time = value.time; d.statusRaw = value.status
        }
    }
}

extension ItineraryRef {
    var recordID: UUID {
        switch self {
        case .journey(let id), .stay(let id), .visit(let id), .dining(let id): id
        }
    }
}
