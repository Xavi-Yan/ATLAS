import SwiftUI

/// What a tap on the map refers to.
nonisolated enum MapTarget: Hashable {
    case item(ItineraryRef)
    case friend(UUID)
    case trip(UUID)
}

struct MapRoute: Identifiable {
    let id: String
    let target: MapTarget?
    let mode: TravelMode
    /// Projected, longitude-unwrapped points.
    let points: [CGPoint]
    let source: RouteSource
    var isMuted = false
}

nonisolated enum MapMarkerKind { case poi, endpoint, friend }

struct MapMarker: Identifiable {
    let id: String
    let target: MapTarget?
    let kind: MapMarkerKind
    let point: CGPoint
    let coordinate: GeoCoordinate
    let symbol: String
    let color: Color
    let title: String
    var subtitle: String = ""
    var cityKey: String = ""
    var cityName: String = ""
    var label: String? = nil
    var isMuted = false
    /// Shown instead of the symbol. Markers with a badge are never grouped, so a numbered day stays readable.
    var badge: String? = nil
}

struct MapContent {
    var routes: [MapRoute] = []
    var markers: [MapMarker] = []

    var isEmpty: Bool { routes.isEmpty && markers.isEmpty }

    var allPoints: [CGPoint] {
        routes.flatMap(\.points) + markers.map(\.point)
    }

    func points(for target: MapTarget) -> [CGPoint] {
        let r = routes.filter { $0.target == target }.flatMap(\.points)
        if !r.isEmpty { return r }
        return markers.filter { $0.target == target }.map(\.point)
    }

    func points(inCity cityKey: String) -> [CGPoint] {
        markers.filter { $0.cityKey == cityKey }.map(\.point)
    }
}

enum MapContentBuilder {
    /// Everything belonging to one trip, in one coordinate system.
    static func content(for trip: Trip, filter: MapFilter = .all, permissions: SharingPermissions? = nil) -> MapContent {
        let p = permissions ?? .all
        var content = MapContent()
        var seenPlaces = Set<UUID>()

        if filter.includes(.transport) && p.itinerary {
            for j in trip.journeys.sorted(by: { $0.departureDayKey < $1.departureDayKey }) {
                guard let geometry = j.routeGeometry else { continue }
                let target = MapTarget.item(.journey(j.id))
                let points = Geo.unwrapped(geometry.points).map(MapProjection.project)
                content.routes.append(MapRoute(id: "r-\(j.id)", target: target, mode: j.mode, points: points,
                                               source: geometry.source, isMuted: j.status == .cancelled))
                for place in [j.origin, j.destination].compactMap({ $0 }) where !seenPlaces.contains(place.id) {
                    guard place.hasValidCoordinate, j.mode != .drive || place.kind != .city else { continue }
                    seenPlaces.insert(place.id)
                    content.markers.append(MapMarker(
                        id: "e-\(place.id)", target: target, kind: .endpoint,
                        point: MapProjection.project(place.coordinate), coordinate: place.coordinate,
                        symbol: j.mode.symbol, color: j.mode.color, title: place.name, subtitle: place.locality,
                        cityKey: place.cityKey, cityName: place.city, label: place.code ?? (j.mode == .flight ? nil : place.city)))
                }
            }
        }

        func addPOI(_ place: Place?, target: MapTarget, symbol: String, color: Color, subtitle: String, muted: Bool) {
            guard let place, place.hasValidCoordinate, !seenPlaces.contains(place.id) else { return }
            seenPlaces.insert(place.id)
            content.markers.append(MapMarker(
                id: "m-\(place.id)", target: target, kind: .poi, point: MapProjection.project(place.coordinate),
                coordinate: place.coordinate, symbol: symbol, color: color, title: place.name, subtitle: subtitle,
                cityKey: place.cityKey, cityName: place.city, isMuted: muted))
        }

        if filter.includes(.stay) && p.stays {
            for s in trip.stays {
                addPOI(s.place, target: .item(.stay(s.id)), symbol: s.category.symbol, color: Palette.stay,
                       subtitle: "\(s.category.title) · \(Format.count(s.nights, "night"))", muted: s.bookingStatus == .cancelled)
            }
        }
        if filter.includes(.place) && p.places {
            for v in trip.visits {
                let cat = v.place?.attractionCategory ?? .other
                addPOI(v.place, target: .item(.visit(v.id)), symbol: cat.symbol, color: Palette.place,
                       subtitle: cat.title, muted: v.status == .skipped)
            }
        }
        if filter.includes(.dining) && p.dining {
            for d in trip.diningVisits {
                let cat = d.place?.diningCategory ?? .restaurant
                addPOI(d.place, target: .item(.dining(d.id)), symbol: cat.symbol, color: Palette.dining,
                       subtitle: d.place?.cuisine ?? cat.title, muted: d.status == .skipped)
            }
        }
        // A brand-new trip still shows where it's going.
        if content.isEmpty && filter == .all {
            for d in trip.destinations where d.kind != PlaceKind.country.rawValue {
                content.markers.append(MapMarker(
                    id: "d-\(d.id)", target: nil, kind: .endpoint, point: MapProjection.project(d.coordinate),
                    coordinate: d.coordinate, symbol: "mappin", color: Palette.accent, title: d.name, subtitle: d.country,
                    cityKey: "\(d.name)|\(d.countryCode)", cityName: d.name, label: d.name))
            }
        }
        return content
    }

    /// Routes of the given journeys (Footprints lifetime map).
    static func routes(for journeys: [Journey]) -> [MapRoute] {
        journeys.compactMap { j in
            guard let g = j.routeGeometry else { return nil }
            return MapRoute(id: "r-\(j.id)", target: .item(.journey(j.id)), mode: j.mode,
                            points: Geo.unwrapped(g.points).map(MapProjection.project), source: g.source)
        }
    }
}
