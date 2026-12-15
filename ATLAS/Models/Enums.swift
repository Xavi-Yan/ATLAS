import Foundation

/// The four itinerary categories shared by the map, filters and itinerary.
nonisolated enum EventCategory: String, CaseIterable, Codable, Sendable {
    case transport, stay, place, dining

    var title: String {
        switch self {
        case .transport: "Transport"
        case .stay: "Stays"
        case .place: "Places"
        case .dining: "Dining"
        }
    }
}

nonisolated enum MapFilter: String, CaseIterable, Identifiable, Sendable {
    case all, transport, stays, places, dining
    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .transport: "Transport"
        case .stays: "Stays"
        case .places: "Places"
        case .dining: "Dining"
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .transport: "airplane"
        case .stays: "bed.double.fill"
        case .places: "building.columns.fill"
        case .dining: "fork.knife"
        }
    }

    func includes(_ category: EventCategory) -> Bool {
        switch self {
        case .all: true
        case .transport: category == .transport
        case .stays: category == .stay
        case .places: category == .place
        case .dining: category == .dining
        }
    }
}

nonisolated enum TravelMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case flight, train, bus, drive, ferry
    var id: String { rawValue }

    var title: String {
        switch self {
        case .flight: "Flight"
        case .train: "Train"
        case .bus: "Bus"
        case .drive: "Drive"
        case .ferry: "Ferry"
        }
    }

    var pluralTitle: String {
        switch self {
        case .flight, .train, .drive: title + "s"
        case .bus: "Buses"
        case .ferry: "Ferries"
        }
    }

    var symbol: String {
        switch self {
        case .flight: "airplane"
        case .train: "train.side.front.car"
        case .bus: "bus.fill"
        case .drive: "car.fill"
        case .ferry: "ferry.fill"
        }
    }

    var operatorLabel: String {
        switch self {
        case .flight: "Airline"
        case .train: "Rail Operator"
        case .bus: "Operator"
        case .drive: "Vehicle"
        case .ferry: "Operator"
        }
    }

    var serviceLabel: String {
        switch self {
        case .flight: "Flight Number"
        case .train: "Train Number"
        case .bus: "Route Number"
        case .drive: "Route Name"
        case .ferry: "Sailing"
        }
    }

    var originLabel: String {
        switch self {
        case .flight: "Departure Airport"
        case .train: "Departure Station"
        case .bus: "Departure Stop"
        case .drive: "Starting Point"
        case .ferry: "Departure Port"
        }
    }

    var destinationLabel: String {
        switch self {
        case .flight: "Arrival Airport"
        case .train: "Arrival Station"
        case .bus: "Arrival Stop"
        case .drive: "Destination"
        case .ferry: "Arrival Port"
        }
    }

    /// Place kinds offered first when searching endpoints for this mode.
    var preferredEndpointKinds: [PlaceKind] {
        switch self {
        case .flight: [.airport]
        case .train: [.station]
        case .bus: [.busStation, .station, .city]
        case .drive: [.city, .attraction, .accommodation, .restaurant, .airport]
        case .ferry: [.port]
        }
    }

    /// Default route representation when no geometry is supplied.
    var defaultRouteSource: RouteSource {
        self == .flight ? .greatCircle : .straight
    }
}

/// User-managed status for a journey. ATLAS never derives these from the clock and
/// never presents simulated operational data (delays, gates) as live information.
nonisolated enum JourneyStatus: String, CaseIterable, Codable, Identifiable, Sendable {
    case planned, booked, completed, cancelled
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

nonisolated enum BookingStatus: String, CaseIterable, Codable, Identifiable, Sendable {
    case planned, booked, completed, cancelled
    var id: String { rawValue }
    var title: String {
        switch self {
        case .planned: "Planned"
        case .booked: "Booked"
        case .completed: "Stayed"
        case .cancelled: "Cancelled"
        }
    }
}

nonisolated enum VisitStatus: String, CaseIterable, Codable, Identifiable, Sendable {
    case planned, visited, skipped
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

nonisolated enum StayCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case hotel, airbnb, hostel, vacationRental, guesthouse, ryokan, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .hotel: "Hotel"
        case .airbnb: "Airbnb"
        case .hostel: "Hostel"
        case .vacationRental: "Vacation Rental"
        case .guesthouse: "Guesthouse"
        case .ryokan: "Ryokan"
        case .other: "Other"
        }
    }
    var symbol: String {
        switch self {
        case .hotel: "bed.double.fill"
        case .airbnb, .vacationRental: "house.fill"
        case .hostel: "bunk.bed.fill"
        case .guesthouse, .ryokan: "house.lodge.fill"
        case .other: "building.fill"
        }
    }
}

nonisolated enum PlaceKind: String, CaseIterable, Codable, Sendable {
    case city, country, airport, station, busStation, port, accommodation, attraction, restaurant, other

    var title: String {
        switch self {
        case .city: "City"
        case .country: "Country"
        case .airport: "Airport"
        case .station: "Station"
        case .busStation: "Bus Stop"
        case .port: "Port"
        case .accommodation: "Accommodation"
        case .attraction: "Place"
        case .restaurant: "Restaurant"
        case .other: "Location"
        }
    }

    var symbol: String {
        switch self {
        case .city: "building.2.fill"
        case .country: "globe"
        case .airport: "airplane"
        case .station: "tram.fill"
        case .busStation: "bus.fill"
        case .port: "ferry.fill"
        case .accommodation: "bed.double.fill"
        case .attraction: "building.columns.fill"
        case .restaurant: "fork.knife"
        case .other: "mappin"
        }
    }
}

nonisolated enum AttractionCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case landmark, museum, park, historicSite, shopping, entertainment, nature, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .landmark: "Landmark"
        case .museum: "Museum"
        case .park: "Park"
        case .historicSite: "Historic Site"
        case .shopping: "Shopping"
        case .entertainment: "Entertainment"
        case .nature: "Nature"
        case .other: "Point of Interest"
        }
    }
    var symbol: String {
        switch self {
        case .landmark: "building.columns.fill"
        case .museum: "building.columns"
        case .park: "tree.fill"
        case .historicSite: "building.2.crop.circle"
        case .shopping: "bag.fill"
        case .entertainment: "theatermasks.fill"
        case .nature: "mountain.2.fill"
        case .other: "mappin.and.ellipse"
        }
    }
}

nonisolated enum DiningCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case restaurant, cafe, bar, bakery, foodHall, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .restaurant: "Restaurant"
        case .cafe: "Cafe"
        case .bar: "Bar"
        case .bakery: "Bakery"
        case .foodHall: "Food Hall"
        case .other: "Dining"
        }
    }
    var symbol: String {
        switch self {
        case .restaurant: "fork.knife"
        case .cafe: "cup.and.saucer.fill"
        case .bar: "wineglass.fill"
        case .bakery: "birthday.cake.fill"
        case .foodHall: "takeoutbag.and.cup.and.straw.fill"
        case .other: "fork.knife"
        }
    }
}

nonisolated enum TripPurpose: String, CaseIterable, Codable, Identifiable, Sendable {
    case personal, business, other
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// How a route's geometry was obtained. Shown to the user so an approximation is never
/// presented as an exact recorded path.
nonisolated enum RouteSource: String, CaseIterable, Codable, Sendable {
    case recorded, provider, approximate, greatCircle, straight

    var title: String {
        switch self {
        case .recorded: "Recorded route"
        case .provider: "Provider route"
        case .approximate: "Approximate route"
        case .greatCircle: "Great-circle path (approximate)"
        case .straight: "Straight line between endpoints"
        }
    }

    var isExact: Bool { self == .recorded || self == .provider }
}

/// What a friend chose to share with you (or what you share with a friend).
nonisolated struct SharingPermissions: Codable, Hashable, Sendable {
    var itinerary = true
    var stays = true          // city-level only; addresses and references are never shared
    var places = true
    var dining = true
    var memories = false      // text only; personal photos are never shared

    static let none = SharingPermissions(itinerary: false, stays: false, places: false, dining: false, memories: false)
    static let all = SharingPermissions(itinerary: true, stays: true, places: true, dining: true, memories: true)

    func allows(_ category: EventCategory) -> Bool {
        switch category {
        case .transport: itinerary
        case .stay: stays
        case .place: places
        case .dining: dining
        }
    }
}
