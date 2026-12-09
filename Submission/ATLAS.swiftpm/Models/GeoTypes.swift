import Foundation

nonisolated struct GeoCoordinate: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double

    init(_ latitude: Double, _ longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    var isValid: Bool {
        latitude.isFinite && longitude.isFinite && abs(latitude) <= 90 && abs(longitude) <= 180
            && !(latitude == 0 && longitude == 0)
    }
}

/// A destination chosen while creating a trip (city, country or region).
nonisolated struct TripDestination: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var country: String
    var countryCode: String
    var latitude: Double
    var longitude: Double
    var timeZoneID: String?
    var providerID: String?
    var kind: String = PlaceKind.city.rawValue

    var coordinate: GeoCoordinate { GeoCoordinate(latitude, longitude) }
    var subtitle: String { kind == PlaceKind.country.rawValue ? "Country" : country }
}

/// An ordered intermediate stop of a drive.
nonisolated struct Waypoint: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var latitude: Double
    var longitude: Double

    var coordinate: GeoCoordinate { GeoCoordinate(latitude, longitude) }
}

enum JSONCoding {
    nonisolated static func encode<T: Encodable>(_ value: T) -> Data {
        (try? JSONEncoder().encode(value)) ?? Data()
    }

    nonisolated static func decode<T: Decodable>(_ type: T.Type, from data: Data?) -> T? {
        guard let data, !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
