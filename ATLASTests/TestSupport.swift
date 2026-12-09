import Foundation
import SwiftData
@testable import ATLAS

/// Small factory helpers shared by the test suites. Every test gets its own in-memory store.
@MainActor
enum Fixture {
    static func container() throws -> ModelContainer {
        try ATLASSchema.makeContainer(inMemory: true)
    }

    static func day(_ s: String) -> DayKey { DayKey(s)! }

    static func tz(_ id: String) -> TimeZone { TimeZone(identifier: id)! }

    static func place(_ name: String, kind: PlaceKind = .city, city: String, cc: String, tz: String,
                      lat: Double = 0, lon: Double = 0, code: String? = nil, cuisine: String? = nil,
                      in context: ModelContext) -> Place {
        let p = Place(name: name, kind: kind, coordinate: GeoCoordinate(lat, lon), city: city,
                      countryName: cc, countryCode: cc, timeZoneID: tz)
        p.code = code
        p.cuisine = cuisine
        context.insert(p)
        return p
    }

    static func trip(_ name: String, _ start: String, _ end: String, in context: ModelContext) -> Trip {
        let t = Trip(name: name, start: day(start), end: day(end))
        context.insert(t)
        return t
    }

    /// A journey with local wall-clock times in each endpoint's own time zone.
    @discardableResult
    static func journey(_ trip: Trip, _ mode: TravelMode, from: Place, to: Place,
                        depart: (String, Int, Int), arrive: (String, Int, Int)?,
                        status: JourneyStatus = .completed, in context: ModelContext) -> Journey {
        let j = Journey(mode: mode, origin: from, destination: to, departureDay: day(depart.0))
        j.departureTime = day(depart.0).date(hour: depart.1, minute: depart.2, in: tz(from.timeZoneID))
        if let arrive {
            j.arrivalTime = day(arrive.0).date(hour: arrive.1, minute: arrive.2, in: tz(to.timeZoneID))
        }
        j.status = status
        context.insert(j)
        j.trip = trip
        return j
    }
}
