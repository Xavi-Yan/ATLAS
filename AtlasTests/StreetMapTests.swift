import CoreGraphics
import Foundation
import SwiftData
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

    @Test("Every place in the sample trips has building-level data")
    func samplePlacesCovered() throws {
        let container = try Fixture.container()
        let context = container.mainContext
        SampleDataSeeder.seed(context: context, today: Fixture.day("2026-12-16"))
        let trips = try context.fetch(FetchDescriptor<Trip>())
        var checked = Set<UUID>()
        for trip in trips {
            let places = trip.stays.compactMap(\.place) + trip.visits.compactMap(\.place) + trip.diningVisits.compactMap(\.place)
            for place in places where checked.insert(place.id).inserted {
                let k = key(place.latitude, place.longitude, zoom: 15)
                #expect(map.source(for: k) == k, "\(place.name), \(place.city)")
            }
        }
        #expect(checked.count > 100)
    }

    @Test("Sample drives and trains follow real roads and tracks from start to finish")
    func sampleRoutesAreTraced() throws {
        let container = try Fixture.container()
        SampleDataSeeder.seed(context: container.mainContext, today: Fixture.day("2026-12-16"))
        let journeys = try container.mainContext.fetch(FetchDescriptor<Journey>()).filter { $0.mode == .drive || $0.mode == .train }
        #expect(journeys.count == 12)
        for j in journeys {
            let route = j.storedRoute
            #expect(route.count > 30, "\(j.title)")
            #expect(j.routeSource == .approximate)
            let start = try #require(j.origin?.coordinate), end = try #require(j.destination?.coordinate)
            #expect(Geo.distanceKm(try #require(route.first), start) < 3, "\(j.title)")
            #expect(Geo.distanceKm(try #require(route.last), end) < 3, "\(j.title)")
        }
    }

    @Test("The whole world has coastlines, so no trip lands on an empty map")
    func worldCovered() throws {
        for x in 0..<32 {
            for y in 0..<32 { #expect(map.source(for: TileKey(z: 5, x: x, y: y)) != nil) }
        }
        let cairo = try #require(map.tile(key(30.04, 31.24, zoom: 5)))
        #expect(cairo.shapes[.land] != nil)
        #expect(cairo.labels.contains { $0.name == "Cairo" })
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

    @Test("Missing detail falls back to a less detailed tile")
    func fallback() throws {
        let deep = key(35.6595, 139.7005, zoom: 16)
        #expect(map.source(for: deep) == deep.parent)
        let cairo = key(30.04, 31.24, zoom: 15)  // Not in the sample trips: world detail only
        #expect(try #require(map.source(for: cairo)).z == 5)
    }

    @Test("Tiles draw into an image, also when zoomed past the data")
    func rendering() throws {
        let deep = key(35.6595, 139.7005, zoom: 16)
        let source = try #require(map.source(for: deep))
        let image = StreetTileRenderer.image(for: deep, source: source, tile: try #require(map.tile(source)), fading: [.left], scale: 1)
        #expect(image?.width == 512)
    }

    @Test("Two maps on screen at once both get all their tiles")
    func sharedQueue() async throws {
        let store = StreetTileStore(map: map)
        store.displayScale = 1
        func view(_ lat: Double, _ lon: Double) -> CGRect {
            let p = MapProjection.project(GeoCoordinate(lat, lon)), side = 400 / (256 * pow(2, 11.0))
            return CGRect(x: p.x - side / 2, y: p.y - side / 2, width: side, height: side)
        }
        let kyoto = view(35.0, 135.76), paris = view(48.86, 2.35)
        // Ask once each; the second request must not cancel the first.
        _ = store.frame(visible: kyoto, zoom: 11)
        _ = store.frame(visible: paris, zoom: 11)
        for _ in 0..<200 where !(store.frameIsReady(kyoto, zoom: 11) && store.frameIsReady(paris, zoom: 11)) {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(store.frameIsReady(kyoto, zoom: 11))
        #expect(store.frameIsReady(paris, zoom: 11))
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
