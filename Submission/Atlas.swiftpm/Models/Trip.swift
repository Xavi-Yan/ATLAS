import Foundation
import SwiftData

/// The primary organizational entity. Everything else (journeys, stays, visits,
/// dining and memories) belongs to a trip and is deleted with it.
@Model
final class Trip {
    @Attribute(.unique) var id: UUID = UUID()
    var name: String = ""
    var startDayKey: String = ""
    var endDayKey: String = ""
    var purposeRaw: String = TripPurpose.personal.rawValue
    var notes: String = ""
    var destinationsData: Data = Data()
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var isSample: Bool = false
    var sampleKey: String?
    /// For trips owned by a friend: what that friend chose to share with you.
    var sharedPermissionsData: Data?
    /// Plan warnings the traveler said are fine (see `PlanWarning.id`).
    var hiddenWarningsData: Data?

    /// `nil` for the user's own trips; a friend for trips shared with the user.
    var owner: FriendProfile?

    @Relationship(deleteRule: .cascade, inverse: \Journey.trip) var journeys: [Journey] = []
    @Relationship(deleteRule: .cascade, inverse: \Stay.trip) var stays: [Stay] = []
    @Relationship(deleteRule: .cascade, inverse: \Visit.trip) var visits: [Visit] = []
    @Relationship(deleteRule: .cascade, inverse: \DiningVisit.trip) var diningVisits: [DiningVisit] = []
    @Relationship(deleteRule: .cascade, inverse: \Memory.trip) var memories: [Memory] = []
    @Relationship(deleteRule: .cascade, inverse: \TripParticipant.trip) var participants: [TripParticipant] = []

    init(name: String, start: DayKey, end: DayKey, purpose: TripPurpose = .personal, destinations: [TripDestination] = []) {
        self.id = UUID()
        self.name = name
        self.startDayKey = start.string
        self.endDayKey = end.string
        self.purposeRaw = purpose.rawValue
        self.destinationsData = JSONCoding.encode(destinations)
        self.createdAt = .now
        self.updatedAt = .now
    }
}

nonisolated enum TripLifecycle: String, Sendable {
    case upcoming, active, past
    var title: String {
        switch self {
        case .upcoming: "Next Trip"
        case .active: "Current Trip"
        case .past: "Past Trip"
        }
    }
}

extension Trip {
    var startDay: DayKey {
        get { DayKey(startDayKey) ?? DayKey.today() }
        set { startDayKey = newValue.string }
    }

    var endDay: DayKey {
        get { DayKey(endDayKey) ?? startDay }
        set { endDayKey = newValue.string }
    }

    var purpose: TripPurpose {
        get { TripPurpose(rawValue: purposeRaw) ?? .personal }
        set { purposeRaw = newValue.rawValue }
    }

    var destinations: [TripDestination] {
        get { JSONCoding.decode([TripDestination].self, from: destinationsData) ?? [] }
        set { destinationsData = JSONCoding.encode(newValue) }
    }

    var sharedPermissions: SharingPermissions {
        get { JSONCoding.decode(SharingPermissions.self, from: sharedPermissionsData) ?? .all }
        set { sharedPermissionsData = JSONCoding.encode(newValue) }
    }

    var isMine: Bool { owner == nil }

    /// Lifecycle derives from dates only. Individual event statuses are managed separately.
    func lifecycle(today: DayKey) -> TripLifecycle {
        if today < startDay { return .upcoming }
        if today > endDay { return .past }
        return .active
    }

    var dayCount: Int { max(1, startDay.days(to: endDay) + 1) }

    /// 1-based day number of `today` within the trip, if the trip is active.
    func dayNumber(today: DayKey) -> Int? {
        guard lifecycle(today: today) == .active else { return nil }
        return startDay.days(to: today) + 1
    }

    var dateRangeText: String { DayKey.rangeText(startDay, endDay) }

    var hasItinerary: Bool {
        !journeys.isEmpty || !stays.isEmpty || !visits.isEmpty || !diningVisits.isEmpty
    }

    /// Distinct city names touched by the trip, in chronological order of first appearance.
    var cityNames: [String] {
        var seen = Set<String>()
        var result: [String] = []
        func add(_ name: String?) {
            guard let name, !name.isEmpty, !seen.contains(name) else { return }
            seen.insert(name)
            result.append(name)
        }
        let dated: [(String, String?)] =
            stays.map { ($0.checkInDayKey, $0.place?.city) }
            + visits.map { ($0.dayKey, $0.place?.city) }
            + diningVisits.map { ($0.dayKey, $0.place?.city) }
        for item in dated.sorted(by: { $0.0 < $1.0 }) { add(item.1) }
        if result.isEmpty { destinations.forEach { add($0.kind == PlaceKind.country.rawValue ? nil : $0.name) } }
        return result
    }

    /// "Tokyo · Kyoto · Osaka" or the destination list for empty trips.
    var destinationSummary: String {
        let cities = cityNames
        if !cities.isEmpty { return cities.prefix(4).joined(separator: " · ") }
        return destinations.map(\.name).joined(separator: " · ")
    }

    var primaryCountryCode: String? {
        destinations.first?.countryCode
            ?? stays.first?.place?.countryCode
            ?? visits.first?.place?.countryCode
    }

    func touch() { updatedAt = .now }
}
