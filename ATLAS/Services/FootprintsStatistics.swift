import Foundation

struct RankedItem: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String?
    let count: Int
    var value: Double = 0
}

/// Every Footprints number, computed from persisted records. Nothing is hardcoded.
///
/// Counting rules:
/// - Journeys count only when marked Completed; stays only when marked Stayed; places and
///   restaurants only when marked Visited. Planned, skipped and cancelled records never count.
/// - Places are de-duplicated by `Place` identity; cities by (city, country code).
/// - A journey's arrival city counts as visited unless it is a connection (the next journey leaves
///   the same city within 24 h with no stay or visit there) or the return to the trip's origin.
struct FootprintsStats {
    var year: Int?
    var availableYears: [Int] = []

    var completedTrips: [Trip] = []
    var visitedCountryCodes: Set<String> = []
    var countries: [RankedItem] = []
    var cities: [RankedItem] = []
    var transitStops: [RankedItem] = []

    var journeys: [Journey] = []
    var journeysByMode: [TravelMode: Int] = [:]
    var distanceByMode: [TravelMode: Double] = [:]
    var totalDistanceKm: Double = 0
    var timeInTransit: TimeInterval = 0
    var topOperators: [RankedItem] = []
    var topAirports: [RankedItem] = []
    var topStations: [RankedItem] = []

    var stayCount = 0
    var uniqueStays = 0
    var totalNights = 0
    var stayCities = 0
    var topBrands: [RankedItem] = []
    var stayCategories: [RankedItem] = []

    var visitCount = 0
    var uniquePlaces = 0
    var placeCities = 0
    var placeCountries = 0
    var placeCategories: [RankedItem] = []

    var diningCount = 0
    var uniqueRestaurants = 0
    var diningCities = 0
    var diningCountries = 0
    var diningByYear: [RankedItem] = []
    var cuisines: [RankedItem] = []
    var favoriteRestaurants: [RankedItem] = []

    var journeyCount: Int { journeys.count }
    var countryCount: Int { visitedCountryCodes.count }
    var cityCount: Int { cities.count }
}

enum FootprintsCalculator {
    static func compute(trips: [Trip], year: Int? = nil, today: DayKey = .today()) -> FootprintsStats {
        var stats = FootprintsStats(year: year)
        let inYear: (DayKey) -> Bool = { year == nil || $0.year == year }

        var years = Set<Int>()
        var cityInfo: [String: (name: String, cc: String, count: Int)] = [:]
        var countryCounts: [String: Int] = [:]
        var transit: [String: (name: String, count: Int)] = [:]

        func markCity(_ place: Place?) {
            guard let place, !place.city.isEmpty else { return }
            let key = place.cityKey
            cityInfo[key, default: (place.city, place.countryCode, 0)].count += 1
            if !place.countryCode.isEmpty { countryCounts[place.countryCode.uppercased(), default: 0] += 1 }
        }

        var operators: [String: Int] = [:]
        var airports: [String: (String, Int)] = [:]
        var stations: [String: (String, Int)] = [:]
        var stayPlaces: [UUID: Int] = [:]
        var stayCityKeys = Set<String>()
        var brands: [String: Int] = [:]
        var stayCats: [String: Int] = [:]
        var visitPlaces: [UUID: Int] = [:]
        var placeCityKeys = Set<String>(), placeCountryKeys = Set<String>()
        var placeCats: [AttractionCategory: Int] = [:]
        var diningPlaces: [UUID: (Place, Int, Int)] = [:]   // place, visits, best rating
        var diningCityKeys = Set<String>(), diningCountryKeys = Set<String>()
        var diningYears: [Int: Int] = [:]
        var cuisineCounts: [String: Int] = [:]
        var favorites: [UUID: (Place, Int)] = [:]

        for trip in trips {
            let permissions = trip.isMine ? SharingPermissions.all : trip.sharedPermissions
            if trip.lifecycle(today: today) == .past, inYear(trip.endDay) || inYear(trip.startDay) {
                stats.completedTrips.append(trip)
            }

            if permissions.itinerary {
                let ordered = trip.journeys.filter { $0.status != .cancelled }
                    .sorted { ($0.departureTime ?? $0.departureDay.anchorDate) < ($1.departureTime ?? $1.departureDay.anchorDate) }
                for (index, j) in ordered.enumerated() where j.isConfirmed {
                    years.insert(j.departureDay.year)
                    guard inYear(j.departureDay) else { continue }
                    stats.journeys.append(j)
                    stats.journeysByMode[j.mode, default: 0] += 1
                    let km = j.effectiveDistanceKm ?? 0
                    stats.distanceByMode[j.mode, default: 0] += km
                    stats.totalDistanceKm += km
                    if let d = j.duration { stats.timeInTransit += d }
                    if !j.operatorName.isEmpty { operators[j.operatorName, default: 0] += 1 }
                    for p in [j.origin, j.destination].compactMap({ $0 }) {
                        let label = p.code ?? p.name
                        if j.mode == .flight, p.kind == .airport { airports[label, default: (p.name, 0)].1 += 1 }
                        if j.mode == .train, p.kind == .station { stations[p.name, default: (p.city, 0)].1 += 1 }
                    }
                    if let dest = j.destination {
                        if isReturnHome(j, ordered: ordered) { continue }
                        if isConnection(j, index: index, ordered: ordered, trip: trip) {
                            transit[dest.cityKey, default: (dest.city, 0)].count += 1
                        } else {
                            markCity(dest)
                        }
                    }
                }
            }

            if permissions.stays {
                for s in trip.stays where s.isConfirmed {
                    years.insert(s.checkInDay.year)
                    guard inYear(s.checkInDay), let place = s.place else { continue }
                    stats.stayCount += 1
                    stats.totalNights += s.nights
                    stayPlaces[place.id, default: 0] += 1
                    stayCityKeys.insert(place.cityKey)
                    stayCats[s.category.title, default: 0] += 1
                    if let brand = place.brand, !brand.isEmpty { brands[brand, default: 0] += 1 }
                    markCity(place)
                }
            }

            if permissions.places {
                for v in trip.visits where v.isConfirmed {
                    years.insert(v.day.year)
                    guard inYear(v.day), let place = v.place else { continue }
                    stats.visitCount += 1
                    visitPlaces[place.id, default: 0] += 1
                    placeCityKeys.insert(place.cityKey)
                    placeCountryKeys.insert(place.countryCode.uppercased())
                    placeCats[place.attractionCategory, default: 0] += 1
                    markCity(place)
                }
            }

            if permissions.dining {
                for d in trip.diningVisits where d.isConfirmed {
                    years.insert(d.day.year)
                    guard inYear(d.day), let place = d.place else { continue }
                    stats.diningCount += 1
                    let existing = diningPlaces[place.id]
                    diningPlaces[place.id] = (place, (existing?.1 ?? 0) + 1, max(existing?.2 ?? 0, d.rating ?? 0))
                    diningCityKeys.insert(place.cityKey)
                    diningCountryKeys.insert(place.countryCode.uppercased())
                    diningYears[d.day.year, default: 0] += 1
                    cuisineCounts[place.cuisine ?? place.diningCategory.title, default: 0] += 1
                    if d.isFavorite || (d.rating ?? 0) >= 5 {
                        favorites[place.id] = (place, max(favorites[place.id]?.1 ?? 0, d.rating ?? 0))
                    }
                    markCity(place)
                }
            }
        }

        stats.availableYears = years.sorted(by: >)
        stats.completedTrips.sort { $0.startDay > $1.startDay }
        stats.visitedCountryCodes = Set(countryCounts.keys)
        stats.countries = countryCounts.map { cc, n in
            RankedItem(id: cc, title: WorldAtlas.shared.countryName(for: cc) ?? cc, subtitle: Format.flag(cc), count: n)
        }.sorted { $0.count == $1.count ? $0.title < $1.title : $0.count > $1.count }
        stats.cities = cityInfo.map { key, v in RankedItem(id: key, title: v.name, subtitle: Format.flag(v.cc), count: v.count) }
            .sorted { $0.count == $1.count ? $0.title < $1.title : $0.count > $1.count }
        stats.transitStops = transit.filter { cityInfo[$0.key] == nil }
            .map { RankedItem(id: $0.key, title: $0.value.name, subtitle: nil, count: $0.value.count) }
            .sorted { $0.count > $1.count }

        stats.topOperators = ranked(operators)
        stats.topAirports = airports.map { RankedItem(id: $0.key, title: $0.key, subtitle: $0.value.0, count: $0.value.1) }
            .sorted { $0.count == $1.count ? $0.title < $1.title : $0.count > $1.count }
        stats.topStations = stations.map { RankedItem(id: $0.key, title: $0.key, subtitle: $0.value.0, count: $0.value.1) }
            .sorted { $0.count == $1.count ? $0.title < $1.title : $0.count > $1.count }

        stats.uniqueStays = stayPlaces.count
        stats.stayCities = stayCityKeys.count
        stats.topBrands = ranked(brands)
        stats.stayCategories = ranked(stayCats)

        stats.uniquePlaces = visitPlaces.count
        stats.placeCities = placeCityKeys.count
        stats.placeCountries = placeCountryKeys.subtracting([""]).count
        stats.placeCategories = placeCats.map { RankedItem(id: $0.key.rawValue, title: $0.key.title, subtitle: $0.key.symbol, count: $0.value) }
            .sorted { $0.count == $1.count ? $0.title < $1.title : $0.count > $1.count }

        stats.uniqueRestaurants = diningPlaces.count
        stats.diningCities = diningCityKeys.count
        stats.diningCountries = diningCountryKeys.subtracting([""]).count
        stats.diningByYear = diningYears.map { RankedItem(id: "\($0.key)", title: "\($0.key)", subtitle: nil, count: $0.value) }
            .sorted { $0.title > $1.title }
        stats.cuisines = ranked(cuisineCounts)
        stats.favoriteRestaurants = favorites.values
            .map { RankedItem(id: $0.0.id.uuidString, title: $0.0.name, subtitle: $0.0.locality, count: diningPlaces[$0.0.id]?.1 ?? 1, value: Double($0.1)) }
            .sorted { $0.value == $1.value ? $0.title < $1.title : $0.value > $1.value }
        return stats
    }

    private static func ranked(_ counts: [String: Int]) -> [RankedItem] {
        counts.map { RankedItem(id: $0.key, title: $0.key, subtitle: nil, count: $0.value) }
            .sorted { $0.count == $1.count ? $0.title < $1.title : $0.count > $1.count }
    }

    /// The final journey back to where the trip began is not a "visit".
    static func isReturnHome(_ j: Journey, ordered: [Journey]) -> Bool {
        guard let first = ordered.first, let home = first.origin, let dest = j.destination, j.id != first.id else { return false }
        return dest.cityKey == home.cityKey && j.id == ordered.last?.id
    }

    /// True when the traveller only changed vehicles in the destination city.
    static func isConnection(_ j: Journey, index: Int, ordered: [Journey], trip: Trip) -> Bool {
        guard index + 1 < ordered.count, let dest = j.destination else { return false }
        let next = ordered[index + 1]
        guard let nextOrigin = next.origin, nextOrigin.cityKey == dest.cityKey else { return false }
        let arrival = j.arrivalTime ?? j.departureDay.anchorDate
        let departure = next.departureTime ?? next.departureDay.anchorDate
        guard departure.timeIntervalSince(arrival) < 24 * 3600 else { return false }
        let arrivalDay = j.arrivalDay ?? j.departureDay
        let key = dest.cityKey
        let staysThere = trip.stays.contains { $0.place?.cityKey == key && $0.checkInDay <= arrivalDay && $0.checkOutDay >= arrivalDay }
        let visitsThere = trip.visits.contains { $0.place?.cityKey == key && abs(arrivalDay.days(to: $0.day)) <= 1 }
        let diningThere = trip.diningVisits.contains { $0.place?.cityKey == key && abs(arrivalDay.days(to: $0.day)) <= 1 }
        return !(staysThere || visitsThere || diningThere)
    }
}
