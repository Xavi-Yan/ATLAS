import Foundation
import SwiftData

/// One transportation segment of any mode (flight, train, bus, drive, ferry).
///
/// Times are stored as absolute `Date`s with the IANA time zone of each endpoint so a
/// Houston → Tokyo flight shows 10:50 CDT departure and 14:25 JST arrival, the next day.
@Model
final class Journey {
    @Attribute(.unique) var id: UUID = UUID()
    var trip: Trip?
    var modeRaw: String = TravelMode.flight.rawValue
    var origin: Place?
    var destination: Place?

    /// Local calendar date of departure. Always set so date-only journeys sort correctly.
    var departureDayKey: String = ""
    var departureTime: Date?
    var arrivalTime: Date?
    var departureTimeZoneID: String = TimeZone.current.identifier
    var arrivalTimeZoneID: String = TimeZone.current.identifier
    var actualDeparture: Date?
    var actualArrival: Date?
    /// A later arrival the traveler reported. `arrivalTime` keeps the original schedule.
    var expectedArrival: Date?
    /// What "Undo" restores after a plan was changed because of a delay (see `RescueUndo`).
    var rescueUndoData: Data?

    var operatorName: String = ""
    var serviceNumber: String = ""
    var statusRaw: String = JourneyStatus.planned.rawValue
    var distanceKm: Double?
    var routeData: Data?
    var routeSourceRaw: String = RouteSource.straight.rawValue
    var waypointsData: Data?
    var notes: String = ""
    var bookingReference: String = ""

    // Mode-specific details (all optional; empty strings mean "not provided").
    var aircraft: String = ""
    var cabin: String = ""
    var seat: String = ""
    var departureTerminal: String = ""
    var departureGate: String = ""
    var arrivalTerminal: String = ""
    var arrivalGate: String = ""
    var platform: String = ""
    var carriage: String = ""
    var vehicle: String = ""
    var vessel: String = ""

    var createdAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \Memory.journey) var memories: [Memory] = []

    init(mode: TravelMode, origin: Place?, destination: Place?, departureDay: DayKey) {
        self.id = UUID()
        self.modeRaw = mode.rawValue
        self.origin = origin
        self.destination = destination
        self.departureDayKey = departureDay.string
        self.departureTimeZoneID = origin?.timeZoneID ?? TimeZone.current.identifier
        self.arrivalTimeZoneID = destination?.timeZoneID ?? departureTimeZoneID
        self.routeSourceRaw = mode.defaultRouteSource.rawValue
        self.createdAt = .now
    }
}

extension Journey {
    var mode: TravelMode {
        get { TravelMode(rawValue: modeRaw) ?? .flight }
        set { modeRaw = newValue.rawValue }
    }

    var status: JourneyStatus {
        get { JourneyStatus(rawValue: statusRaw) ?? .planned }
        set { statusRaw = newValue.rawValue }
    }

    var routeSource: RouteSource {
        get { RouteSource(rawValue: routeSourceRaw) ?? .straight }
        set { routeSourceRaw = newValue.rawValue }
    }

    var departureTimeZone: TimeZone { TimeZone(identifier: departureTimeZoneID) ?? .current }
    var arrivalTimeZone: TimeZone { TimeZone(identifier: arrivalTimeZoneID) ?? departureTimeZone }

    var departureDay: DayKey {
        get {
            if let departureTime { return DayKey(departureTime, timeZone: departureTimeZone) }
            return DayKey(departureDayKey) ?? DayKey.today()
        }
        set { departureDayKey = newValue.string }
    }

    /// Local calendar date of arrival when an arrival time is known.
    var arrivalDay: DayKey? {
        arrivalTime.map { DayKey($0, timeZone: arrivalTimeZone) }
    }

    /// Calendar-day offset between departure and arrival in their own local zones
    /// (+1 for overnight flights, −1 when crossing the date line eastbound).
    var arrivalDayOffset: Int {
        guard let currentArrival else { return 0 }
        return departureDay.days(to: DayKey(currentArrival, timeZone: arrivalTimeZone))
    }

    var duration: TimeInterval? {
        guard let departureTime, let arrivalTime, arrivalTime > departureTime else { return nil }
        return arrivalTime.timeIntervalSince(departureTime)
    }

    /// Explicitly stored route geometry (rail lines, road paths, ferry lanes).
    var storedRoute: [GeoCoordinate] {
        get { JSONCoding.decode([GeoCoordinate].self, from: routeData) ?? [] }
        set { routeData = newValue.isEmpty ? nil : JSONCoding.encode(newValue) }
    }

    var waypoints: [Waypoint] {
        get { JSONCoding.decode([Waypoint].self, from: waypointsData) ?? [] }
        set { waypointsData = newValue.isEmpty ? nil : JSONCoding.encode(newValue) }
    }

    /// "United UA 7", "JR Central Nozomi 225", "Drive"
    var title: String {
        let parts = [operatorName, serviceNumber].filter { !$0.isEmpty }
        if parts.isEmpty {
            if mode == .drive, let o = origin?.city, let d = destination?.city, !o.isEmpty, !d.isEmpty, o != d {
                return "Drive to \(d)"
            }
            return mode.title
        }
        return parts.joined(separator: " ")
    }

    /// "Houston → Tokyo"
    var routeText: String {
        let o = origin.map { $0.kind == .airport ? $0.city : $0.name } ?? "Origin"
        let d = destination.map { $0.kind == .airport ? $0.city : $0.name } ?? "Destination"
        return "\(o) → \(d)"
    }

    /// "IAH → NRT" when codes exist.
    var codeRouteText: String {
        "\(origin?.shortLabel ?? "—") → \(destination?.shortLabel ?? "—")"
    }

    /// Whether this journey is counted in statistics.
    var isConfirmed: Bool { status == .completed }
}
