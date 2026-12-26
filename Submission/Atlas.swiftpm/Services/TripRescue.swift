import Foundation

/// One plan in the trip, reduced to what replanning needs.
struct RescueStop: Identifiable, Hashable {
    enum Kind { case checkIn, visit, dining, departure }
    let ref: ItineraryRef
    let kind: Kind
    let name: String
    let symbol: String
    let day: DayKey
    let time: Date?
    let timeZone: TimeZone
    let hasReservation: Bool
    let coordinate: GeoCoordinate?
    let cityKey: String
    /// For a check-in: what the hotel says about arriving late.
    var arrivalRule: ArrivalRule?

    var id: ItineraryRef { ref }
    var timeText: String? { time.map { Format.time($0, in: timeZone) } }

    /// Check-ins and connections depend on somebody else, so Atlas never offers to move them.
    var isMovable: Bool { kind == .visit || kind == .dining }

    /// How the stop is described to the language model.
    var spokenName: String {
        switch kind {
        case .checkIn: "Check in at \(name) (hotel)"
        case .visit: "\(name) (visit)"
        case .dining: "Meal at \(name) (restaurant\(hasReservation ? ", reserved" : ""), \(mealName))"
        case .departure: "\(name) (departure)"
        }
    }

    /// "lunch" or "dinner": the words people use for a restaurant stop.
    var mealName: String {
        guard let time else { return "meal" }
        return switch TimeMath.hourMinute(of: time, in: timeZone).0 {
        case ..<11: "breakfast"
        case 11..<16: "lunch"
        default: "dinner"
        }
    }
}

/// The delayed journey.
struct RescueJourney: Hashable {
    let id: UUID
    let mode: TravelMode
    let title: String
    let originCity: String
    let destinationCity: String
    let scheduledArrival: Date
    let timeZone: TimeZone
    let coordinate: GeoCoordinate?

    var arrivalDay: DayKey { DayKey(scheduledArrival, timeZone: timeZone) }
    var spokenName: String { "\(mode.title) \(title), \(originCity) to \(destinationCity)" }
}

/// Everything in the trip that a delay could affect.
struct RescueTrip {
    struct Night: Hashable { let cityKey: String; let checkIn: DayKey; let checkOut: DayKey }
    let endDay: DayKey
    let stops: [RescueStop]
    let nights: [Night]
}

struct RescueFinding: Identifiable, Hashable {
    enum Effect: Hashable {
        case fits
        /// Possible, but with only this many minutes after arriving.
        case tight(minutes: Int)
        case lateCheckIn
        /// The plan starts before the traveler arrives.
        case missed
    }
    let stop: RescueStop
    let effect: Effect
    let isKept: Bool
    var id: ItineraryRef { stop.ref }
}

/// One way to fix the conflict.
struct RescueOption: Identifiable, Hashable {
    enum Kind: String { case nextDaySameTime, laterSameDay, nextDayAnytime, skip }
    let kind: Kind
    let day: DayKey
    let time: Date?
    let title: String
    let detail: String
    var id: Kind { kind }

    /// How the option is described to the language model. Button titles alone are too short for it.
    func spokenName(for plan: RescuePlan) -> String {
        let clock = time.map { Format.time($0, in: plan.flexible?.timeZone ?? plan.journey.timeZone) } ?? ""
        let text = switch kind {
        case .nextDaySameTime: "Next day: \(day.weekdayName) at \(clock), the same time as planned"
        case .laterSameDay: "Same day: later on \(day.weekdayName), at \(clock)\(sameDayContext(plan))"
        case .nextDayAnytime: "Next day, open: \(day.weekdayName) with no fixed time"
        case .skip: "Skip: don't go at all"
        }
        return text.replacingOccurrences(of: "\u{202F}", with: " ")
    }

    /// ", after check-in and before dinner"
    private func sameDayContext(_ plan: RescuePlan) -> String {
        guard let time else { return "" }
        var parts: [String] = []
        if plan.findings.contains(where: { $0.stop.kind == .checkIn }) { parts.append("after check-in") }
        if let next = plan.findings.map(\.stop).filter({ $0.ref != plan.flexible?.ref && $0.kind != .checkIn && ($0.time ?? .distantPast) > time }).min(by: { $0.time! < $1.time! }) {
            parts.append("before \(next.kind == .dining ? next.mealName : next.name)")
        }
        return parts.isEmpty ? "" : ", " + parts.joined(separator: " and ")
    }
}

struct RescuePlan {
    let journey: RescueJourney
    let delayMinutes: Int
    let newArrival: Date
    let findings: [RescueFinding]
    /// The one plan Atlas offers to move.
    let flexible: RescueStop?
    let options: [RescueOption]
    let recommended: RescueOption?
    /// Plans that no longer fit and that Atlas can't move for the traveler.
    let needsAttention: [RescueStop]
    /// Hotels that want to know, because the new arrival is later than their rule allows.
    var lateArrivals: [RescueStop] = []

    var newArrivalText: String { Format.time(newArrival, in: journey.timeZone) }
    var newArrivalDay: DayKey { DayKey(newArrival, timeZone: journey.timeZone) }
    var delayText: String { Format.duration(TimeInterval(delayMinutes * 60)) }
}

/// Works out what a late arrival does to the rest of the trip.
///
/// This is ordinary, exact Swift. Apple Intelligence only turns a sentence into these inputs
/// and puts the result into words; it never decides what fits.
enum TripRescue {
    /// Time needed around a stop before Atlas calls a slot free.
    static let clearance: TimeInterval = 90 * 60
    static let maxDelayMinutes = 12 * 60

    /// The plans a late arrival can affect: everything timed from the scheduled arrival to the
    /// end of that day, or to the new arrival when that is the following day.
    static func stopsAfterArrival(_ journey: RescueJourney, in trip: RescueTrip, newArrival: Date? = nil) -> [RescueStop] {
        let lastDay = newArrival.map { max(journey.arrivalDay, DayKey($0, timeZone: journey.timeZone)) } ?? journey.arrivalDay
        return trip.stops
            .filter { stop in
                guard let time = stop.time, stop.ref != .journey(journey.id) else { return false }
                return time >= journey.scheduledArrival && stop.day <= lastDay
            }
            .sorted { $0.time! < $1.time! }
    }

    static func plan(journey: RescueJourney, delayMinutes: Int, keep: Set<ItineraryRef>, trip: RescueTrip) -> RescuePlan {
        let arrival = journey.scheduledArrival.addingTimeInterval(TimeInterval(delayMinutes * 60))
        let findings = stopsAfterArrival(journey, in: trip, newArrival: arrival).map { stop in
            let gap = Int((stop.time!.timeIntervalSince(arrival) / 60).rounded(.down))
            let effect: RescueFinding.Effect = if stop.kind == .checkIn {
                gap < 0 ? .lateCheckIn : .fits
            } else if gap < 0 {
                .missed
            } else if gap < 30 {
                .tight(minutes: gap)
            } else {
                .fits
            }
            return RescueFinding(stop: stop, effect: effect, isKept: keep.contains(stop.ref))
        }
        let missed = findings.filter { $0.effect == .missed }
        // Prefer something the traveler didn't ask to protect. A kept reservation is never moved.
        let flexible = (missed.first { $0.stop.isMovable && !$0.isKept } ?? missed.first { $0.stop.isMovable && !$0.stop.hasReservation })
        let options = flexible.map { self.options(for: $0.stop, arrival: arrival, trip: trip) } ?? []
        let later = options.first { $0.kind == .laterSameDay }
        let recommended = flexible?.isKept == true
            ? later
            : options.first { $0.kind == .nextDaySameTime } ?? later ?? options.first { $0.kind == .nextDayAnytime }
        return RescuePlan(journey: journey, delayMinutes: delayMinutes, newArrival: arrival, findings: findings,
                          flexible: flexible?.stop, options: options, recommended: recommended,
                          needsAttention: missed.map(\.stop).filter { $0.ref != flexible?.stop.ref },
                          lateArrivals: lateArrivals(journey: journey, arrival: arrival, trip: trip))
    }

    /// Check-ins on the arrival day, near where the journey ends, whose late-arrival time has passed.
    static func lateArrivals(journey: RescueJourney, arrival: Date, trip: RescueTrip) -> [RescueStop] {
        trip.stops.filter { stop in
            guard stop.kind == .checkIn, stop.day == journey.arrivalDay, let rule = stop.arrivalRule else { return false }
            if let a = stop.coordinate, let b = journey.coordinate, Geo.distanceKm(a, b) > PlanCheck.airportAreaKm { return false }
            return arrival > rule.cutoff(on: stop.day, in: stop.timeZone)
        }
    }

    // MARK: Options

    static func options(for stop: RescueStop, arrival: Date, trip: RescueTrip) -> [RescueOption] {
        guard let time = stop.time else { return [] }
        let tz = stop.timeZone
        let others = trip.stops.filter { $0.ref != stop.ref && $0.kind != .checkIn }
        func isFree(_ date: Date) -> Bool {
            !others.contains { other in other.time.map { abs($0.timeIntervalSince(date)) < clearance } ?? false }
        }
        var result: [RescueOption] = []

        let days = daysInSameCity(after: stop, trip: trip)
        if let (day, date) = days.lazy.map({ ($0, TimeMath.combine($0, time: time, in: tz)) }).first(where: { isFree($0.1) }) {
            result.append(RescueOption(kind: .nextDaySameTime, day: day, time: date,
                                       title: "\(day.weekdayName) at \(Format.time(date, in: tz))",
                                       detail: "Same time. Nothing else is planned within 90 minutes."))
        }

        // An hour to get settled, on the next quarter hour.
        let quarter: TimeInterval = 15 * 60
        let slot = Date(timeIntervalSince1970: (arrival.addingTimeInterval(3600).timeIntervalSince1970 / quarter).rounded(.up) * quarter)
        let latestHour = stop.kind == .dining ? 21 : 18
        if DayKey(slot, timeZone: tz) == stop.day, TimeMath.hourMinute(of: slot, in: tz).0 < latestHour, isFree(slot) {
            let next = others.filter { $0.day == stop.day && ($0.time ?? .distantPast) > slot }.min { $0.time! < $1.time! }
            result.append(RescueOption(kind: .laterSameDay, day: stop.day, time: slot,
                                       title: "Later on \(stop.day.weekdayName), at \(Format.time(slot, in: tz))",
                                       detail: next.map { "Before \($0.name). Check the opening hours." } ?? "Check the opening hours."))
        }

        if let day = days.first {
            result.append(RescueOption(kind: .nextDayAnytime, day: day, time: nil, title: "\(day.weekdayName), any time",
                                       detail: "No fixed time. It joins that day's list."))
        }
        result.append(RescueOption(kind: .skip, day: stop.day, time: nil, title: "Skip it this time",
                                   detail: "It stays in your trip, marked as skipped."))
        guard stop.hasReservation else { return result }
        return result.map {
            RescueOption(kind: $0.kind, day: $0.day, time: $0.time, title: $0.title,
                         detail: $0.detail + ($0.kind == .skip ? " Cancel the booking yourself." : " Change the booking yourself."))
        }
    }

    /// Later days that are spent in the stop's own city.
    static func daysInSameCity(after stop: RescueStop, trip: RescueTrip) -> [DayKey] {
        guard stop.day < trip.endDay else { return [] }
        return DayKey.range(stop.day.adding(days: 1), trip.endDay).filter { day in
            func night(_ d: DayKey) -> RescueTrip.Night? { trip.nights.first { d >= $0.checkIn && d < $0.checkOut } }
            let before = night(day.adding(days: -1)), after = night(day)
            if before == nil && after == nil {
                return trip.stops.contains { $0.day == day && $0.ref != stop.ref && $0.cityKey == stop.cityKey }
            }
            return before?.cityKey == stop.cityKey && after?.cityKey == stop.cityKey
        }
    }

    // MARK: Words

    /// What happened, as plain facts with the conflict first. This is also what the language
    /// model rewrites, and what Atlas shows if the model isn't available or leaves something out.
    /// The model does better with fewer facts, so it isn't given the late check-in.
    static func facts(for plan: RescuePlan, includingCheckIn: Bool = true) -> [String] {
        let j = plan.journey
        let when = plan.newArrivalDay == j.arrivalDay ? plan.newArrivalText : "\(plan.newArrivalText) on \(plan.newArrivalDay.weekdayName)"
        let arrival = "The \(j.mode.title.lowercased()) now arrives in \(j.destinationCity) at \(when) instead of \(Format.time(j.scheduledArrival, in: j.timeZone))."
        func plans(_ matches: (RescueFinding.Effect) -> Bool) -> [RescueFinding] { plan.findings.filter { matches($0.effect) } }
        func name(_ f: RescueFinding) -> String { "\(f.stop.timeText ?? "") \(f.stop.kind == .dining ? f.stop.mealName : f.stop.kind == .visit ? "visit" : "departure")" }

        let missed = plans { $0 == .missed }.map { "The \(name($0)) at \($0.stop.name) starts before the arrival, so it no longer fits." }
        let tight = plan.findings.compactMap { f -> String? in
            guard case .tight(let m) = f.effect else { return nil }
            return m < 5 ? "The \(name(f)) at \(f.stop.name) starts just as the \(j.mode.title.lowercased()) arrives, so it may not be possible."
                : "The \(name(f)) at \(f.stop.name) starts only \(m) minutes after the arrival."
        }
        let late = plans { $0 == .lateCheckIn }.map { "Check-in at \($0.stop.name) will be later than the planned \($0.stop.timeText ?? "time")." }
        let fits = plan.findings.filter { $0.effect == .fits && $0.stop.kind != .checkIn }.map { "The \(name($0)) at \($0.stop.name) still fits." }
        return ([arrival] + missed + tight + fits + (includingCheckIn ? late : [])).map { $0.replacingOccurrences(of: "\u{202F}", with: " ") }
    }

    // MARK: Preview

    struct PreviewStop: Identifiable, Hashable {
        enum State: Hashable { case arrival, unchanged, lateCheckIn, added, removed(String), missed, tight(Int) }
        let id: String
        let number: Int?
        let name: String
        let symbol: String
        let category: EventCategory
        let timeText: String
        let coordinate: GeoCoordinate?
        let state: State
    }

    /// The days worth looking at for the chosen option: the arrival day, and the day a plan moves to.
    static func previewDays(_ plan: RescuePlan, option: RescueOption?) -> [DayKey] {
        var days = [plan.newArrivalDay]
        if let flexible = plan.flexible, !days.contains(flexible.day) { days.append(flexible.day) }
        if let option, option.kind != .skip, !days.contains(option.day) { days.append(option.day) }
        return days.sorted()
    }

    /// One day of the new plan, in order. Removed plans stay in the list without a number.
    static func preview(_ plan: RescuePlan, option: RescueOption?, day: DayKey, trip: RescueTrip) -> [PreviewStop] {
        struct Row { var sort: Date; var order = 0; var stop: RescueStop?; var time: String; var state: PreviewStop.State }
        let effects = Dictionary(plan.findings.map { ($0.stop.ref, $0.effect) }, uniquingKeysWith: { a, _ in a })
        let isArrivalDay = day == plan.newArrivalDay
        let endOfDay = day.date(hour: 23, minute: 59, in: plan.journey.timeZone)
        var rows: [Row] = []
        if isArrivalDay {
            rows.append(Row(sort: plan.newArrival, time: plan.newArrivalText, state: .arrival))
        }
        for stop in trip.stops where stop.day == day && stop.ref != .journey(plan.journey.id) {
            // On the arrival day only what comes after the journey matters.
            if day == plan.journey.arrivalDay, let t = stop.time, t < plan.journey.scheduledArrival { continue }
            let time = stop.timeText ?? "Anytime"
            if stop.ref == plan.flexible?.ref, let option {
                if option.kind == .laterSameDay { continue }
                let label = option.kind == .skip ? "Skipped" : "Moved to \(option.day.weekdayName)"
                rows.append(Row(sort: stop.time ?? endOfDay, order: 1, stop: stop, time: time, state: .removed(label)))
                continue
            }
            switch effects[stop.ref] {
            case .lateCheckIn: rows.append(Row(sort: plan.newArrival, order: 1, stop: stop, time: "After \(plan.newArrivalText)", state: .lateCheckIn))
            case .missed: rows.append(Row(sort: stop.time ?? endOfDay, order: 2, stop: stop, time: time, state: .missed))
            case .tight(let m): rows.append(Row(sort: stop.time ?? endOfDay, order: 2, stop: stop, time: time, state: .tight(m)))
            default: rows.append(Row(sort: stop.time ?? endOfDay, order: 2, stop: stop, time: time, state: .unchanged))
            }
        }
        if let flexible = plan.flexible, let option, option.kind != .skip, option.day == day {
            rows.append(Row(sort: option.time ?? endOfDay, order: 3, stop: flexible,
                            time: option.time.map { Format.time($0, in: flexible.timeZone) } ?? "Anytime", state: .added))
        }
        rows.sort { ($0.sort, $0.order) < ($1.sort, $1.order) }

        var number = 0
        return rows.map { row in
            var n: Int?
            switch row.state {
            case .removed, .missed: break
            default:
                number += 1
                n = number
            }
            guard let stop = row.stop else {
                return PreviewStop(id: "arrival", number: n, name: "Arrive in \(plan.journey.destinationCity)", symbol: plan.journey.mode.symbol,
                                   category: .transport, timeText: row.time, coordinate: plan.journey.coordinate, state: .arrival)
            }
            return PreviewStop(id: "\(stop.ref)", number: n, name: stop.kind == .checkIn ? "Check in · \(stop.name)" : stop.name, symbol: stop.symbol,
                               category: stop.ref.category, timeText: row.time, coordinate: stop.coordinate, state: row.state)
        }
    }
}

extension DayKey {
    /// "Monday"
    var weekdayName: String {
        var style = Date.FormatStyle.dateTime.weekday(.wide)
        style.timeZone = TimeZone(identifier: "UTC")!
        return anchorDate.formatted(style)
    }
}
