import Foundation
import SwiftData

/// A hotel, Airbnb, hostel or other accommodation. A single record produces both the
/// check-in and check-out milestones in the itinerary; nothing is duplicated in storage.
@Model
final class Stay {
    @Attribute(.unique) var id: UUID = UUID()
    var trip: Trip?
    var place: Place?
    var categoryRaw: String = StayCategory.hotel.rawValue
    var checkInDayKey: String = ""
    var checkOutDayKey: String = ""
    var checkInTime: Date?
    var checkOutTime: Date?
    var bookingStatusRaw: String = BookingStatus.booked.rawValue
    // Reservation details are private and never shared with friends.
    var confirmationCode: String = ""
    var roomDetails: String = ""
    var price: Double?
    var currencyCode: String = ""
    var notes: String = ""
    /// The hotel's rule about arriving late. Optional, so trips saved by earlier versions still open.
    var lateArrivalMinutes: Int?
    var lateArrivalLine: String?
    var createdAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \Memory.stay) var memories: [Memory] = []

    init(place: Place?, category: StayCategory, checkIn: DayKey, checkOut: DayKey) {
        self.id = UUID()
        self.place = place
        self.categoryRaw = category.rawValue
        self.checkInDayKey = checkIn.string
        self.checkOutDayKey = checkOut.string
        self.createdAt = .now
    }
}

extension Stay {
    var category: StayCategory {
        get { StayCategory(rawValue: categoryRaw) ?? .hotel }
        set { categoryRaw = newValue.rawValue }
    }

    var bookingStatus: BookingStatus {
        get { BookingStatus(rawValue: bookingStatusRaw) ?? .planned }
        set { bookingStatusRaw = newValue.rawValue }
    }

    var checkInDay: DayKey {
        get { DayKey(checkInDayKey) ?? DayKey.today() }
        set { checkInDayKey = newValue.string }
    }

    var checkOutDay: DayKey {
        get { DayKey(checkOutDayKey) ?? checkInDay.adding(days: 1) }
        set { checkOutDayKey = newValue.string }
    }

    var arrivalRule: ArrivalRule? {
        get { lateArrivalMinutes.map { ArrivalRule(minutes: $0, line: lateArrivalLine ?? "") } }
        set {
            lateArrivalMinutes = newValue?.minutes
            lateArrivalLine = newValue?.line
        }
    }

    var nights: Int { max(0, checkInDay.days(to: checkOutDay)) }

    var timeZone: TimeZone { place?.timeZone ?? .current }

    var name: String { place?.name ?? "Stay" }

    var isConfirmed: Bool { bookingStatus == .completed }

    /// Whether the night beginning on `day` is spent at this stay.
    func coversNight(of day: DayKey) -> Bool {
        day >= checkInDay && day < checkOutDay && bookingStatus != .cancelled
    }
}
