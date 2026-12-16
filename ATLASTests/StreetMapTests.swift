import CoreGraphics
import Foundation
import Testing
@testable import ATLAS

@MainActor
@Suite("Offline street map")
struct StreetMapTests {
    private let map = StreetMap(bundle: .main)

    private func key(_ lat: Double, _ lon: Double, zoom: Int) -> TileKey {
        let p = MapProjection.project(GeoCoordinate(lat, lon)), n = CGFloat(1 << zoom)
        return TileKey(z: zoom, x: Int(p.x * n), y: Int(p.y * n))
    }

    @Test("Every sample place in Tokyo has street-level data")
    func tokyoPlacesCovered() {
        let places = PlaceCatalog.shared.entries.filter { $0.city == "Tokyo" && ($0.id.hasPrefix("poi-") || $0.id.hasPrefix("dine-") || $0.id.hasPrefix("stay-")) }
        #expect(places.count > 10)
        for place in places {
            let k = key(place.lat, place.lon, zoom: 15)
            #expect(map.source(for: k) == k, "\(place.name)")
        }
    }

    @Test("A street tile has roads, buildings and English names")
    func tileContents() throws {
        let k = key(35.6595, 139.7005, zoom: 15)  // Shibuya Crossing
        let tile = try #require(map.tile(k))
        #expect(tile.shapes[.building] != nil)
        #expect(tile.shapes[.major] != nil || tile.shapes[.medium] != nil)
        #expect(!tile.labels.isEmpty)
        for label in tile.labels {
            #expect(label.name.unicodeScalars.allSatisfy { $0.value < 0x250 || (0x2010...0x2020).contains($0.value) }, "\(label.name)")
            #expect(k.unitRect.insetBy(dx: -1e-9, dy: -1e-9).contains(label.point))
        }
    }

    @Test("Missing detail falls back to a less detailed tile, and unknown areas have none")
    func fallback() throws {
        let deep = key(35.6595, 139.7005, zoom: 16)
        #expect(map.source(for: deep) == deep.parent)
        #expect(map.source(for: key(51.5, -0.12, zoom: 15)) == nil)  // London isn't included yet
    }

    @Test("Tiles draw into an image, also when zoomed past the data")
    func rendering() throws {
        let deep = key(35.6595, 139.7005, zoom: 16)
        let source = try #require(map.source(for: deep))
        let image = StreetTileRenderer.image(for: deep, source: source, tile: try #require(map.tile(source)), fading: [.left], scale: 1)
        #expect(image?.width == 512)
    }

    @Test("Damaged or missing files give an empty map instead of a crash")
    func damagedData() {
        #expect(StreetMap(data: Data()).isEmpty)
        #expect(StreetMap(data: Data("ATSM\u{1}".utf8) + Data([255, 255, 255, 127, 0, 0])).isEmpty)
        var truncated = Data("ATSM\u{1}".utf8) + Data([1, 0, 0, 0])
        truncated += Data([0, 0, 0, 0, 0, 0, 0, 0, 0, 26, 0, 0, 0, 3, 0, 0, 0]) + Data([9, 9, 9])
        let map = StreetMap(data: truncated)
        #expect(map.tileCount == 1)
        _ = map.tile(TileKey(z: 0, x: 0, y: 0))
    }
}
