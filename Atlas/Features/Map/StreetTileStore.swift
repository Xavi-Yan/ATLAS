import SwiftUI

/// Draws street tiles in the background and keeps recent ones in memory, shared by every map.
@Observable
final class StreetTileStore {
    static let shared = StreetTileStore(map: StreetMap(bundle: ResourceBundle.current))

    /// From this camera zoom on, cities are named and OpenStreetMap is credited on the map.
    static let labelCameraZoom = 5.0
    private static let maxTileZoom = 16
    private static let workerLimit = 3

    /// Changes when a new tile is ready, so maps redraw.
    private(set) var revision = 0

    /// Screen pixels per point; set by the maps on screen.
    @ObservationIgnored var displayScale: CGFloat = 3
    /// Colours to draw with; set by the maps on screen. A change redraws every tile.
    @ObservationIgnored var style = StreetMapStyle.day {
        didSet {
            guard style != oldValue else { return }
            images = [:]
            lastUsed = [:]
            revision += 1
        }
    }
    /// Room for what's on screen plus some to pan back to. Grows with bigger screens.
    @ObservationIgnored private var cacheLimit = 16
    @ObservationIgnored let map: StreetMap
    @ObservationIgnored private var images: [TileKey: Image] = [:]
    @ObservationIgnored private var lastUsed: [TileKey: Int] = [:]
    @ObservationIgnored private var data: [TileKey: StreetMap.Tile] = [:]
    @ObservationIgnored private var wanted: [TileKey] = []
    @ObservationIgnored private var rendering: Set<TileKey> = []
    /// Tiles that couldn't be read; the world map shows there instead.
    @ObservationIgnored private var failed: Set<TileKey> = []
    @ObservationIgnored private var clock = 0

    init(map: StreetMap) {
        self.map = map
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didReceiveMemoryWarningNotification).map({ _ in () }) {
                self?.dropUnusedTiles(keeping: 0)
            }
        }
    }

    struct Frame {
        var tiles: [(image: Image, rect: CGRect)] = []
        var labels: [StreetLabel] = []
        /// True when street tiles cover the whole view, so the world map needn't be drawn.
        var coversView = false
    }

    /// Everything to draw for a camera position, using whatever is ready. Starts work on the rest.
    /// `visible` is in unit coordinates and may extend past the date line.
    func frame(visible: CGRect, zoom: Double) -> Frame {
        guard !map.isEmpty else { return Frame() }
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
                    while ancestor.z > 0, images[ancestor] == nil { ancestor = ancestor.parent }
                    if images[ancestor] != nil { underlay[ancestor] = shift }
                    for child in key.children where images[child] != nil { underlay[child] = shift }
                }
            }
        }
        let filler = underlay.sorted { $0.key.z < $1.key.z }.compactMap { key, shift in
            images[key].map { (image: $0, rect: key.unitRect.offsetBy(dx: shift, dy: 0)) }
        }
        for key in underlay.keys { lastUsed[key] = clock }
        cacheLimit = max(cacheLimit, (frame.tiles.count + missing.count) * 3 / 2)
        frame.tiles = filler + frame.tiles
        for source in sources { if let tile = data[source] { frame.labels += tile.labels } }

        let center = CGPoint(x: visible.midX, y: visible.midY)
        // Add to the queue instead of replacing it: several maps can be on screen at once, and each
        // must get its tiles. Old requests fall off the end.
        let nearestFirst = missing.sorted { distance($0, center) < distance($1, center) }
        let requested = Set(nearestFirst)
        wanted = Array((nearestFirst + wanted.filter { !requested.contains($0) }).prefix(32))
        if !wanted.isEmpty { Task { self.work() } }
        return frame
    }

    /// Whether every tile for a view is drawn, without asking for any (used by tests).
    func frameIsReady(_ visible: CGRect, zoom: Double) -> Bool {
        let z = Int((zoom - 1).rounded()), n = CGFloat(1 << z)
        for x in Int(floor(visible.minX * n))...Int(floor(visible.maxX * n)) {
            for y in Int(floor(visible.minY * n))...Int(floor(visible.maxY * n)) where images[TileKey(z: z, x: x, y: y)] == nil { return false }
        }
        return true
    }

    /// Whether street data is drawn at the middle of the map.
    func showsStreets(at camera: MapCamera) -> Bool {
        guard camera.zoom >= Self.labelCameraZoom else { return false }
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
            let map = map, known = data[source], edges = fadingEdges(of: key), scale = min(max(displayScale, 1), 2.5), style = style
            Task {
                let result = await Self.render(key, source: source, known: known, edges: edges, scale: scale, style: style, map: map)
                self.finish(key, source: source, tile: result.tile, image: result.image, style: style)
            }
        }
    }

    @concurrent
    private nonisolated static func render(_ key: TileKey, source: TileKey, known: StreetMap.Tile?, edges: StreetTileRenderer.Edges, scale: CGFloat,
                                           style: StreetMapStyle, map: StreetMap) async -> (tile: StreetMap.Tile, image: CGImage?) {
        guard let tile = known ?? map.tile(source) else { return (StreetMap.Tile(), nil) }
        return (tile, StreetTileRenderer.image(for: key, source: source, tile: tile, fading: edges, scale: scale, style: style))
    }

    private func finish(_ key: TileKey, source: TileKey, tile: StreetMap.Tile, image: CGImage?, style drawnStyle: StreetMapStyle) {
        rendering.remove(key)
        if drawnStyle != style {
            // Drawn before the appearance changed; ask again in the new colours.
            wanted.insert(key, at: 0)
        } else if let image {
            data[source] = tile
            images[key] = Image(decorative: image, scale: 1)
            lastUsed[key] = clock
        } else {
            failed.insert(key)
        }
        dropUnusedTiles(keeping: cacheLimit)
        revision += 1
        work()
    }

    /// Forgets the tiles used longest ago, but never ones drawn in the latest frames.
    private func dropUnusedTiles(keeping limit: Int) {
        guard images.count > limit else { return }
        for (old, used) in lastUsed.sorted(by: { $0.value < $1.value }).prefix(images.count - limit) where used < clock - 4 {
            images[old] = nil
            lastUsed[old] = nil
        }
        let needed = Set(images.keys.compactMap { map.source(for: $0) })
        data = data.filter { needed.contains($0.key) }
    }
}
