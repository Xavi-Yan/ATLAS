import Foundation
import SwiftData

/// A reusable geographic identity (airport, station, hotel, attraction, restaurant…).
/// Visits, stays and dining experiences reference a Place rather than copying its
/// coordinates, so the same restaurant visited on two trips is one identity.
@Model
final class Place {
    @Attribute(.unique) var id: UUID = UUID()
    /// Stable identifier from the bundled catalog (or a future provider); used for de-duplication.
    var catalogID: String?
    var name: String = ""
    var kindRaw: String = PlaceKind.other.rawValue
    /// Attraction, dining or stay category raw value depending on `kind`.
    var categoryRaw: String?
    var latitude: Double = 0
    var longitude: Double = 0
    var city: String = ""
    var countryName: String = ""
    var countryCode: String = ""
    var timeZoneID: String = TimeZone.current.identifier
    /// IATA airport code, station code, etc.
    var code: String?
    var address: String?
    var cuisine: String?
    var brand: String?
    var isSample: Bool = false
    var createdAt: Date = Date()

    @Relationship(deleteRule: .nullify, inverse: \Journey.origin) var departures: [Journey] = []
    @Relationship(deleteRule: .nullify, inverse: \Journey.destination) var arrivals: [Journey] = []
    @Relationship(deleteRule: .nullify, inverse: \Stay.place) var stays: [Stay] = []
    @Relationship(deleteRule: .nullify, inverse: \Visit.place) var visits: [Visit] = []
    @Relationship(deleteRule: .nullify, inverse: \DiningVisit.place) var diningVisits: [DiningVisit] = []

    init(name: String, kind: PlaceKind, coordinate: GeoCoordinate, city: String, countryName: String,
         countryCode: String, timeZoneID: String, catalogID: String? = nil) {
        self.id = UUID()
        self.name = name
        self.kindRaw = kind.rawValue
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
        self.city = city
        self.countryName = countryName
        self.countryCode = countryCode
        self.timeZoneID = timeZoneID
        self.catalogID = catalogID
        self.createdAt = .now
    }
}

extension Place {
    var kind: PlaceKind {
        get { PlaceKind(rawValue: kindRaw) ?? .other }
        set { kindRaw = newValue.rawValue }
    }

    var coordinate: GeoCoordinate {
        get { GeoCoordinate(latitude, longitude) }
        set { latitude = newValue.latitude; longitude = newValue.longitude }
    }

    var hasValidCoordinate: Bool { coordinate.isValid }

    var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }

    var attractionCategory: AttractionCategory {
        AttractionCategory(rawValue: categoryRaw ?? "") ?? .other
    }

    var diningCategory: DiningCategory {
        DiningCategory(rawValue: categoryRaw ?? "") ?? .restaurant
    }

    /// "Tokyo, Japan"
    var locality: String {
        [city, countryName].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Short label used on route headers: IATA code, else name.
    var shortLabel: String { code ?? name }

    /// City-level identity used for statistics (avoids double counting by name variants).
    var cityKey: String { "\(city.lowercased())|\(countryCode.uppercased())" }
}
