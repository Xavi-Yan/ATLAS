import Foundation
import SwiftData

/// One planned or completed visit to an attraction, museum, landmark or park.
@Model
final class Visit {
    @Attribute(.unique) var id: UUID = UUID()
    var trip: Trip?
    var place: Place?
    /// Local calendar date. Exact time is optional.
    var dayKey: String = ""
    var time: Date?
    var statusRaw: String = VisitStatus.planned.rawValue
    var notes: String = ""
    var createdAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \Memory.visit) var memories: [Memory] = []

    init(place: Place?, day: DayKey, time: Date? = nil, status: VisitStatus = .planned) {
        self.id = UUID()
        self.place = place
        self.dayKey = day.string
        self.time = time
        self.statusRaw = status.rawValue
        self.createdAt = .now
    }
}

extension Visit {
    var status: VisitStatus {
        get { VisitStatus(rawValue: statusRaw) ?? .planned }
        set { statusRaw = newValue.rawValue }
    }

    var day: DayKey {
        get { DayKey(dayKey) ?? DayKey.today() }
        set { dayKey = newValue.string }
    }

    var timeZone: TimeZone { place?.timeZone ?? .current }
    var name: String { place?.name ?? "Place" }
    var isConfirmed: Bool { status == .visited }
}

/// A dining experience at a restaurant, cafe, bar or bakery. Multiple visits to the same
/// restaurant share one `Place` identity.
@Model
final class DiningVisit {
    @Attribute(.unique) var id: UUID = UUID()
    var trip: Trip?
    var place: Place?
    var dayKey: String = ""
    var time: Date?
    var statusRaw: String = VisitStatus.planned.rawValue
    var partySize: Int?
    var reservationReference: String = ""
    /// 1–4 ($ – $$$$)
    var priceLevel: Int?
    /// 1–5 personal rating, only meaningful once visited.
    var rating: Int?
    var favoriteDishes: [String] = []
    var notes: String = ""
    var isFavorite: Bool = false
    var createdAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \Memory.diningVisit) var memories: [Memory] = []

    init(place: Place?, day: DayKey, time: Date? = nil, status: VisitStatus = .planned) {
        self.id = UUID()
        self.place = place
        self.dayKey = day.string
        self.time = time
        self.statusRaw = status.rawValue
        self.createdAt = .now
    }
}

extension DiningVisit {
    var status: VisitStatus {
        get { VisitStatus(rawValue: statusRaw) ?? .planned }
        set { statusRaw = newValue.rawValue }
    }

    var day: DayKey {
        get { DayKey(dayKey) ?? DayKey.today() }
        set { dayKey = newValue.string }
    }

    var timeZone: TimeZone { place?.timeZone ?? .current }
    var name: String { place?.name ?? "Restaurant" }
    var isConfirmed: Bool { status == .visited }

    var priceText: String? {
        guard let priceLevel, priceLevel > 0 else { return nil }
        return String(repeating: "$", count: min(priceLevel, 4))
    }
}
