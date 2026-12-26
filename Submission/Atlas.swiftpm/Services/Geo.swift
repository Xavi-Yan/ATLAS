import Foundation

/// Pure geographic calculations. No UI and no persistence.
nonisolated enum Geo {
    static let earthRadiusKm = 6371.0088

    private static func rad(_ d: Double) -> Double { d * .pi / 180 }
    private static func deg(_ r: Double) -> Double { r * 180 / .pi }

    /// Haversine great-circle distance.
    static func distanceKm(_ a: GeoCoordinate, _ b: GeoCoordinate) -> Double {
        let dLat = rad(b.latitude - a.latitude)
        let dLon = rad(b.longitude - a.longitude)
        let h = sin(dLat / 2) * sin(dLat / 2)
            + cos(rad(a.latitude)) * cos(rad(b.latitude)) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadiusKm * asin(min(1, sqrt(h)))
    }

    static func pathLengthKm(_ points: [GeoCoordinate]) -> Double {
        guard points.count > 1 else { return 0 }
        return zip(points, points.dropFirst()).reduce(0) { $0 + distanceKm($1.0, $1.1) }
    }

    /// Points along the great circle from `a` to `b` (spherical linear interpolation).
    static func greatCircle(_ a: GeoCoordinate, _ b: GeoCoordinate, segments: Int = 64) -> [GeoCoordinate] {
        let lat1 = rad(a.latitude), lon1 = rad(a.longitude)
        let lat2 = rad(b.latitude), lon2 = rad(b.longitude)
        let d = 2 * asin(sqrt(pow(sin((lat2 - lat1) / 2), 2) + cos(lat1) * cos(lat2) * pow(sin((lon2 - lon1) / 2), 2)))
        guard d > 1e-9 else { return [a, b] }
        return (0...segments).map { i in
            let f = Double(i) / Double(segments)
            let A = sin((1 - f) * d) / sin(d)
            let B = sin(f * d) / sin(d)
            let x = A * cos(lat1) * cos(lon1) + B * cos(lat2) * cos(lon2)
            let y = A * cos(lat1) * sin(lon1) + B * cos(lat2) * sin(lon2)
            let z = A * sin(lat1) + B * sin(lat2)
            return GeoCoordinate(deg(atan2(z, sqrt(x * x + y * y))), deg(atan2(y, x)))
        }
    }

    /// Makes longitudes continuous so a path crossing the antimeridian (e.g. Houston → Tokyo
    /// over the Pacific) does not jump across the whole map. Results may exceed ±180°.
    static func unwrapped(_ points: [GeoCoordinate]) -> [GeoCoordinate] {
        guard var previous = points.first else { return [] }
        var result = [previous]
        for p in points.dropFirst() {
            var lon = p.longitude
            while lon - previous.longitude > 180 { lon -= 360 }
            while lon - previous.longitude < -180 { lon += 360 }
            let q = GeoCoordinate(p.latitude, lon)
            result.append(q)
            previous = q
        }
        return result
    }

    static func midpoint(_ a: GeoCoordinate, _ b: GeoCoordinate) -> GeoCoordinate {
        let path = greatCircle(a, b, segments: 2)
        return path.count == 3 ? path[1] : GeoCoordinate((a.latitude + b.latitude) / 2, (a.longitude + b.longitude) / 2)
    }
}

/// Route geometry for a journey, honest about how it was derived.
nonisolated struct RouteGeometry: Sendable {
    var points: [GeoCoordinate]
    var source: RouteSource
}

extension Journey {
    /// The geometry used for drawing and distance. Never upgrades an approximation to "recorded".
    var routeGeometry: RouteGeometry? {
        guard let o = origin?.coordinate, let d = destination?.coordinate, o.isValid, d.isValid else { return nil }
        let stored = storedRoute
        if stored.count >= 2 {
            return RouteGeometry(points: stored, source: routeSource == .straight ? .approximate : routeSource)
        }
        if mode == .flight {
            return RouteGeometry(points: Geo.greatCircle(o, d), source: .greatCircle)
        }
        let via = waypoints.map(\.coordinate).filter(\.isValid)
        if via.isEmpty {
            return RouteGeometry(points: [o, d], source: .straight)
        }
        return RouteGeometry(points: [o] + via + [d], source: .approximate)
    }

    /// Distance computed from the available geometry.
    var computedDistanceKm: Double? {
        guard let geometry = routeGeometry else { return nil }
        return Geo.pathLengthKm(geometry.points)
    }

    /// Stored distance if the user provided one, else computed.
    var effectiveDistanceKm: Double? { distanceKm ?? computedDistanceKm }

    /// Recomputes the stored distance from geometry (call after editing endpoints).
    func refreshDistance() {
        distanceKm = computedDistanceKm
        if storedRoute.isEmpty { routeSource = routeGeometry?.source ?? mode.defaultRouteSource }
    }
}
