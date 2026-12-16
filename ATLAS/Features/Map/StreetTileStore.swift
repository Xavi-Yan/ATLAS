import SwiftUI

/// Draws street tiles in the background and keeps recent ones in memory, shared by every map.
@Observable
final class StreetTileStore {
    static let shared = StreetTileStore(map: StreetMap(bundle: ResourceBundle.current))

    /// Street detail appears from this camera zoom on; below it the world map is enough.
    static let minCameraZoom = 6.5
    private static let maxTileZoom = 16
    private static let cacheLimit = 36
    private static let workerLimit = 3

    /// Changes when a new tile is ready, so maps redraw.
    private(set) var revision = 0

    @ObservationIgnored let map: StreetMap
    @ObservationIgnored private var images: [TileKey: Image] = [:]
    @ObservationIgnored private var lastUsed: [TileKey: Int] = [:]
    @ObservationIgnored private var data: [TileKey: StreetMap.Tile] = [:]
    @ObservationIgnored private var wanted: [TileKey] = []
    @ObservationIgnored private var rendering: Set<TileKey> = []
    /// Tiles that couldn't be read; the world map shows there instead.
    @ObservationIgnored private var failed: Set<TileKey> = []
    @ObservationIgnored private var clock = 0

    init(map: StreetMap) { self.map = map }

    struct Frame {
        var tiles: [(image: Image, rect: CGRect)] = []
        var labels: [StreetLabel] = []
        /// True when street tiles cover the whole view, so the world map needn't be drawn.
        var coversView = false
    }

    /// Everything to draw for a camera position, using whatever is ready. Starts work on the rest.
    /// `visible` is in unit coordinates and may extend past the date line.
    func frame(visible: CGRect, zoom: Double) -> Frame {
        guard !map.isEmpty, zoom >= Self.minCameraZoom else { return Frame() }
        let z = min(max(Int((zoom - 1).rounded()), 0), Self.maxTileZoom)
        let n = 1 << z
        var frame = Frame(coversView: true)
        var missing: [TileKey] = []
        var sources: Set<TileKey> = []
        var underlay: [TileKey: CGFloat] = [:]
        clock += 1

        for column in Int(floor(visible.minX * CGFloat(n)))...Int(floor(visible.maxX * CGFloat(n))) {
            let wrap = Int(floor(Double(column) / Double(n)))
            for y in max(0, Int(floor(visible.minY * CGFloat(n))))...min(n - 1, max(0, Int(floor(visible.maxY * CGFloat(n))))) {
                let key = TileKey(z: z, x: column - wrap * n, y: y)
                guard let source = map.source(for: key), !failed.contains(key) else { frame.coversView = false; continue }
                if !fadingEdges(of: key).isEmpty { frame.coversView = false }
                sources.insert(source)
                let shift = CGFloat(wrap)
                if let image = images[key] {
                    lastUsed[key] = clock
                    frame.tiles.append((image, key.unitRect.offsetBy(dx: shift, dy: 0)))
                } else {
                    frame.coversView = false
                    missing.append(key)
                    // Until it's ready, show the nearest less detailed tile, or more detailed ones.
                    var ancestor = key
                    while ancestor.z > 4, images[ancestor] == nil { ancestor = ancestor.parent }
                    if images[ancestor] != nil { underlay[ancestor] = shift }
                    for child in key.children where images[child] != nil { underlay[child] = shift }
                }
            }
        }
        let filler = underlay.sorted { $0.key.z < $1.key.z }.compactMap { key, shift in
            images[key].map { (image: $0, rect: key.unitRect.offsetBy(dx: shift, dy: 0)) }
        }
        for key in underlay.keys { lastUsed[key] = clock }
        frame.tiles = filler + frame.tiles
        for source in sources { if let tile = data[source] { frame.labels += tile.labels } }

        let center = CGPoint(x: visible.midX, y: visible.midY)
        wanted = missing.sorted { distance($0, center) < distance($1, center) }
        if !wanted.isEmpty { Task { self.work() } }
        return frame
    }

    /// Whether street data is drawn at the middle of the map.
    func showsStreets(at camera: MapCamera) -> Bool {
        guard camera.zoom >= Self.minCameraZoom else { return false }
        let n = Double(1 << Self.maxTileZoom)
        let x = camera.center.x - floor(camera.center.x)
        return map.source(for: TileKey(z: Self.maxTileZoom, x: min(Int(x * n), Int(n) - 1), y: min(max(Int(camera.center.y * n), 0), Int(n) - 1))) != nil
    }

    private func distance(_ key: TileKey, _ point: CGPoint) -> CGFloat {
        hypot(key.unitRect.midX - point.x, key.unitRect.midY - point.y)
    }

    private func fadingEdges(of key: TileKey) -> StreetTileRenderer.Edges {
        var edges: StreetTileRenderer.Edges = []
        if map.source(for: TileKey(z: key.z, x: key.x - 1, y: key.y)) == nil { edges.insert(.left) }
        if map.source(for: TileKey(z: key.z, x: key.x + 1, y: key.y)) == nil { edges.insert(.right) }
        if map.source(for: TileKey(z: key.z, x: key.x, y: key.y - 1)) == nil { edges.insert(.top) }
        if map.source(for: TileKey(z: key.z, x: key.x, y: key.y + 1)) == nil { edges.insert(.bottom) }
        return edges
    }

    private func work() {
        while rendering.count < Self.workerLimit, let i = wanted.firstIndex(where: { !rendering.contains($0) }) {
            let key = wanted.remove(at: i)
            guard images[key] == nil, let source = map.source(for: key) else { continue }
            rendering.insert(key)
            let map = map, known = data[source], edges = fadingEdges(of: key)
            Task {
                let result = await Self.render(key, source: source, known: known, edges: edges, map: map)
                self.finish(key, source: source, tile: result.tile, image: result.image)
            }
        }
    }

    @concurrent
    private nonisolated static func render(_ key: TileKey, source: TileKey, known: StreetMap.Tile?, edges: StreetTileRenderer.Edges,
                                           map: StreetMap) async -> (tile: StreetMap.Tile, image: CGImage?) {
        guard let tile = known ?? map.tile(source) else { return (StreetMap.Tile(), nil) }
        return (tile, StreetTileRenderer.image(for: key, source: source, tile: tile, fading: edges, scale: 3))
    }

    private func finish(_ key: TileKey, source: TileKey, tile: StreetMap.Tile, image: CGImage?) {
        rendering.remove(key)
        if let image {
            data[source] = tile
            images[key] = Image(decorative: image, scale: 1)
            lastUsed[key] = clock
        } else {
            failed.insert(key)
        }
        if images.count > Self.cacheLimit {
            for (old, _) in lastUsed.sorted(by: { $0.value < $1.value }).prefix(images.count - Self.cacheLimit) where old != key {
                images[old] = nil
                lastUsed[old] = nil
            }
            let needed = Set(images.keys.compactMap { map.source(for: $0) })
            data = data.filter { needed.contains($0.key) }
        }
        revision += 1
        work()
    }
}
