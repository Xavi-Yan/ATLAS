import Foundation
import SwiftData

/// One searchable location from the bundled offline catalog (or, in production, a provider).
nonisolated struct CatalogEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var kind: String
    var name: String
    var city: String
    var countryCode: String
    var country: String
    var lat: Double
    var lon: Double
    var tz: String
    var code: String?
    var category: String?
    var brand: String?
    var cuisine: String?
    /// The name in the local writing system ("京都駅"), where Atlas has one.
    var localName: String?

    var placeKind: PlaceKind { PlaceKind(rawValue: kind) ?? .other }
    var coordinate: GeoCoordinate { GeoCoordinate(lat, lon) }

    var subtitle: String {
        switch placeKind {
        case .city: return country
        case .country: return "Country"
        case .airport: return [code, city].compactMap { $0 }.joined(separator: " · ")
        case .restaurant: return [cuisine, city].compactMap { $0 }.joined(separator: " · ")
        case .attraction:
            return [AttractionCategory(rawValue: category ?? "")?.title, city].compactMap { $0 }.joined(separator: " · ")
        case .accommodation:
            return [StayCategory(rawValue: category ?? "")?.title, city].compactMap { $0 }.joined(separator: " · ")
        default: return "\(city), \(country)"
        }
    }

    var symbol: String {
        switch placeKind {
        case .restaurant: DiningCategory(rawValue: category ?? "")?.symbol ?? "fork.knife"
        case .attraction: AttractionCategory(rawValue: category ?? "")?.symbol ?? "mappin"
        case .accommodation: StayCategory(rawValue: category ?? "")?.symbol ?? "bed.double.fill"
        default: placeKind.symbol
        }
    }

    var destination: TripDestination {
        TripDestination(name: name, country: country, countryCode: countryCode, latitude: lat, longitude: lon,
                        timeZoneID: tz.isEmpty ? nil : tz, providerID: id, kind: kind)
    }
}

/// Provider-neutral search interface. The Challenge build uses the bundled offline catalog;
/// a production build could add a MapKit local-search provider behind the same protocol.
protocol PlaceSearchProvider {
    func search(_ query: String, kinds: Set<PlaceKind>?, near: GeoCoordinate?, limit: Int) -> [CatalogEntry]
}

final class PlaceCatalog: PlaceSearchProvider {
    static let shared = PlaceCatalog()

    let entries: [CatalogEntry]
    private let byID: [String: CatalogEntry]
    private let searchKeys: [String: String]

    private struct Document: Decodable { var entries: [CatalogEntry] }

    init(bundle: Bundle = ResourceBundle.current) {
        var loaded: [CatalogEntry] = []
        if let url = bundle.url(forResource: "catalog", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let doc = try? JSONDecoder().decode(Document.self, from: data) {
            loaded = doc.entries
        }
        // Countries come from the bundled world map so they always match the drawn outlines.
        let countries = WorldAtlas.shared.countries
            .filter { $0.isoCode != "--" && !$0.name.isEmpty }
            .map { c in
                CatalogEntry(id: "country-\(c.isoCode)", kind: PlaceKind.country.rawValue, name: c.name, city: "",
                             countryCode: c.isoCode, country: c.name, lat: c.label.latitude, lon: c.label.longitude,
                             tz: "")
            }
        entries = loaded + countries
        byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        searchKeys = Dictionary(entries.map { ($0.id, PlaceCatalog.normalize("\($0.name) \($0.code ?? "") \($0.city) \($0.country) \($0.cuisine ?? "")")) },
                                uniquingKeysWith: { a, _ in a })
    }

    func entry(id: String) -> CatalogEntry? { byID[id] }

    static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .init(identifier: "en"))
    }

    func search(_ query: String, kinds: Set<PlaceKind>? = nil, near: GeoCoordinate? = nil, limit: Int = 40) -> [CatalogEntry] {
        let q = PlaceCatalog.normalize(query.trimmingCharacters(in: .whitespacesAndNewlines))
        let candidates = entries.filter { kinds?.contains($0.placeKind) ?? true }

        if q.isEmpty {
            guard let near else { return Array(candidates.prefix(limit)) }
            return Array(candidates.sorted { Geo.distanceKm($0.coordinate, near) < Geo.distanceKm($1.coordinate, near) }.prefix(limit))
        }

        var scored: [(CatalogEntry, Double)] = []
        for e in candidates {
            let name = PlaceCatalog.normalize(e.name)
            var score = 0.0
            if let code = e.code, PlaceCatalog.normalize(code) == q { score = 120 }
            else if name == q { score = 100 }
            else if name.hasPrefix(q) { score = 80 }
            else if name.split(separator: " ").contains(where: { $0.hasPrefix(q) }) { score = 65 }
            else if PlaceCatalog.normalize(e.city).hasPrefix(q) { score = 45 }
            else if PlaceCatalog.normalize(e.country).hasPrefix(q) { score = 35 }
            else if let key = searchKeys[e.id], key.contains(q) { score = 20 }
            guard score > 0 else { continue }
            if e.placeKind == .city { score += 6 }
            if e.placeKind == .country { score += 4 }
            if let near { score += max(0, 15 - Geo.distanceKm(e.coordinate, near) / 100) }
            scored.append((e, score))
        }
        return scored.sorted { $0.1 == $1.1 ? $0.0.name < $1.0.name : $0.1 > $1.1 }.prefix(limit).map(\.0)
    }

    /// Entries of the given kinds within `radiusKm`, nearest first.
    func nearby(_ coordinate: GeoCoordinate, kinds: Set<PlaceKind>, radiusKm: Double = 25, limit: Int = 20) -> [CatalogEntry] {
        entries
            .filter { kinds.contains($0.placeKind) }
            .map { ($0, Geo.distanceKm($0.coordinate, coordinate)) }
            .filter { $0.1 <= radiusKm }
            .sorted { $0.1 < $1.1 }
            .prefix(limit)
            .map(\.0)
    }

    /// The catalog city closest to a coordinate (used for manual entries).
    func nearestCity(to coordinate: GeoCoordinate) -> CatalogEntry? {
        entries.filter { $0.placeKind == .city }.min { Geo.distanceKm($0.coordinate, coordinate) < Geo.distanceKm($1.coordinate, coordinate) }
    }
}

/// Turns catalog entries and manual input into de-duplicated persistent `Place`s.
enum PlaceResolver {
    /// Returns the existing Place for a catalog entry or inserts a new one.
    static func place(for entry: CatalogEntry, in context: ModelContext) -> Place {
        let cid: String? = entry.id
        let descriptor = FetchDescriptor<Place>(predicate: #Predicate { $0.catalogID == cid })
        if let existing = try? context.fetch(descriptor).first { return existing }
        let place = Place(name: entry.name, kind: entry.placeKind, coordinate: entry.coordinate, city: entry.city,
                          countryName: entry.country, countryCode: entry.countryCode,
                          timeZoneID: entry.tz.isEmpty ? TimeZone.current.identifier : entry.tz, catalogID: entry.id)
        place.code = entry.code
        place.categoryRaw = entry.category
        place.brand = entry.brand
        place.cuisine = entry.cuisine
        context.insert(place)
        return place
    }

    /// Creates (or reuses) a manually entered place located in or near `city`.
    /// A place with the same name within 300 m is treated as a duplicate.
    static func manualPlace(name: String, kind: PlaceKind, category: String?, city: CatalogEntry,
                            coordinate: GeoCoordinate? = nil, address: String? = nil, cuisine: String? = nil,
                            in context: ModelContext) -> Place {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let coord = coordinate ?? city.coordinate
        let kindRaw = kind.rawValue
        let descriptor = FetchDescriptor<Place>(predicate: #Predicate { $0.kindRaw == kindRaw })
        if let candidates = try? context.fetch(descriptor),
           let duplicate = candidates.first(where: {
               PlaceCatalog.normalize($0.name) == PlaceCatalog.normalize(trimmed) && Geo.distanceKm($0.coordinate, coord) < 0.3
           }) {
            return duplicate
        }
        let place = Place(name: trimmed, kind: kind, coordinate: coord, city: city.city.isEmpty ? city.name : city.city,
                          countryName: city.country, countryCode: city.countryCode,
                          timeZoneID: city.tz.isEmpty ? TimeZone.current.identifier : city.tz)
        place.categoryRaw = category
        place.address = address?.isEmpty == true ? nil : address
        place.cuisine = cuisine?.isEmpty == true ? nil : cuisine
        context.insert(place)
        return place
    }

    /// A catalog-style entry describing an existing place (used to prefill forms).
    static func entry(for place: Place) -> CatalogEntry {
        CatalogEntry(id: place.catalogID ?? place.id.uuidString, kind: place.kindRaw, name: place.name, city: place.city,
                     countryCode: place.countryCode, country: place.countryName, lat: place.latitude, lon: place.longitude,
                     tz: place.timeZoneID, code: place.code, category: place.categoryRaw, brand: place.brand, cuisine: place.cuisine)
    }
}
