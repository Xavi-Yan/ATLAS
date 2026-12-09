import SwiftUI

/// Web Mercator projection into a unit square: x ∈ [0, 1) west→east, y ∈ [0, 1] north→south.
/// Longitudes outside ±180° (from unwrapped routes) project outside [0, 1) on purpose.
nonisolated enum MapProjection {
    static let maxLatitude = 85.05112878

    static func project(_ c: GeoCoordinate) -> CGPoint {
        let lat = min(max(c.latitude, -maxLatitude), maxLatitude) * .pi / 180
        let x = (c.longitude + 180) / 360
        let y = (1 - log(tan(lat) + 1 / cos(lat)) / .pi) / 2
        return CGPoint(x: x, y: y)
    }

    static func unproject(_ p: CGPoint) -> GeoCoordinate {
        let lon = p.x * 360 - 180
        let n = Double.pi - 2 * .pi * p.y
        let lat = 180 / .pi * atan(0.5 * (exp(n) - exp(-n)))
        return GeoCoordinate(lat, lon)
    }

    /// Smallest rectangle containing the points, choosing the shortest way around the globe.
    static func circularBounds(_ points: [CGPoint]) -> CGRect? {
        guard !points.isEmpty else { return nil }
        let xs = points.map { $0.x - floor($0.x) }.sorted()
        var start = xs[0]
        var largestGap = xs[0] + 1 - xs[xs.count - 1]
        for i in 1..<xs.count where xs[i] - xs[i - 1] > largestGap {
            largestGap = xs[i] - xs[i - 1]
            start = xs[i]
        }
        var minX = CGFloat.infinity, maxX = -CGFloat.infinity
        for x in xs {
            let shifted = x < start ? x + 1 : x
            minX = min(minX, shifted); maxX = max(maxX, shifted)
        }
        let ys = points.map(\.y)
        return CGRect(x: minX, y: ys.min()!, width: maxX - minX, height: ys.max()! - ys.min()!)
    }
}

/// Country outlines decoded from the bundled `world.atlasmap` (derived from Natural Earth,
/// public domain). Everything is drawn locally; no map tiles are downloaded.
final class WorldAtlas {
    static let shared = WorldAtlas()

    struct Country: Identifiable {
        let isoCode: String
        let name: String
        let label: GeoCoordinate
        let labelPoint: CGPoint
        let labelRank: Int
        let bounds: CGRect
        let lowDetail: Path
        let highDetail: Path
        var id: String { isoCode + name }
    }

    let countries: [Country]
    /// All land at low detail in a single path, for fast world-scale drawing.
    let landLowDetail: Path
    let isLoaded: Bool
    private let byCode: [String: [Country]]

    init(bundle: Bundle = ResourceBundle.current) {
        var result: [Country] = []
        if let url = bundle.url(forResource: "world", withExtension: "atlasmap"),
           let data = try? Data(contentsOf: url) {
            result = WorldAtlas.decode(data)
        }
        countries = result
        isLoaded = !result.isEmpty
        var land = Path()
        for c in result { land.addPath(c.lowDetail) }
        landLowDetail = land
        byCode = Dictionary(grouping: result.filter { $0.isoCode != "--" }, by: \.isoCode)
    }

    func countryName(for code: String) -> String? { byCode[code.uppercased()]?.first?.name }
    func shapes(for code: String) -> [Country] { byCode[code.uppercased()] ?? [] }

    private static func decode(_ data: Data) -> [Country] {
        let bytes = [UInt8](data)
        var offset = 0
        func u8() -> Int { defer { offset += 1 }; return Int(bytes[offset]) }
        func u16() -> Int { defer { offset += 2 }; return Int(bytes[offset]) | Int(bytes[offset + 1]) << 8 }
        func i16() -> Double { Double(Int16(bitPattern: UInt16(u16()))) / 100 }

        guard bytes.count > 7, String(bytes: bytes[0..<4], encoding: .ascii) == "ATLM" else { return [] }
        offset = 4
        guard u8() == 1 else { return [] }
        let count = u16()
        var countries: [Country] = []
        countries.reserveCapacity(count)

        for _ in 0..<count {
            guard offset + 3 < bytes.count else { break }
            let iso = String(bytes: bytes[offset..<offset + 2], encoding: .ascii) ?? "--"
            offset += 2
            let nameLength = u8()
            let name = String(bytes: bytes[offset..<offset + nameLength], encoding: .utf8) ?? ""
            offset += nameLength
            let labelLon = i16(), labelLat = i16()
            let rank = u8()
            var paths: [Path] = []
            var minP = CGPoint(x: CGFloat.infinity, y: CGFloat.infinity)
            var maxP = CGPoint(x: -CGFloat.infinity, y: -CGFloat.infinity)
            for level in 0..<2 {
                var path = Path()
                let rings = u16()
                for _ in 0..<rings {
                    let n = u16()
                    for i in 0..<n {
                        let lon = i16(), lat = i16()
                        let p = MapProjection.project(GeoCoordinate(lat, lon))
                        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                        if level == 1 {
                            minP.x = min(minP.x, p.x); minP.y = min(minP.y, p.y)
                            maxP.x = max(maxP.x, p.x); maxP.y = max(maxP.y, p.y)
                        }
                    }
                    path.closeSubpath()
                }
                paths.append(path)
            }
            let label = GeoCoordinate(labelLat, labelLon)
            let bounds = minP.x.isFinite ? CGRect(x: minP.x, y: minP.y, width: maxP.x - minP.x, height: maxP.y - minP.y) : .zero
            countries.append(Country(isoCode: iso, name: name, label: label, labelPoint: MapProjection.project(label),
                                     labelRank: rank, bounds: bounds, lowDetail: paths[0], highDetail: paths[1]))
        }
        return countries
    }
}
