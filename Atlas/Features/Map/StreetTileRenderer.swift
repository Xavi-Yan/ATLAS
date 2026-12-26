import CoreGraphics
import Foundation

/// Colours of the street map. The world map uses the same land and water colours, so zooming in
/// feels like one continuous map.
nonisolated struct StreetMapStyle: Sendable, Equatable {
    // Parchment, the default.
    var water = rgb(0xC9D8D3), land = rgb(0xEFE6CF), farm = rgb(0xEBE2C5), built = rgb(0xE9DFC7)
    var green = rgb(0xD2DBB6), sand = rgb(0xF3E4BD), ice = rgb(0xF7F5EE), paved = rgb(0xE1D6BC), building = rgb(0xDDD0B3), buildingEdge = rgb(0xC6B690)
    var casing = rgb(0xCDBD98), path = rgb(0xC9B88F), service = rgb(0xF6F0DF), minor = rgb(0xFBF7EC)
    var medium = rgb(0xFFFDF6), major = rgb(0xF3DBA0), highway = rgb(0xDFA768)
    var rail = rgb(0x8E8468), runway = rgb(0xD5C8AA), border = rgb(0x8C8468)

    /// Parchment, for the light appearance.
    static let day = StreetMapStyle()
    /// The same map by lamplight, for the dark appearance.
    static let dusk = StreetMapStyle(
        water: rgb(0x18282B), land: rgb(0x2B2D27), farm: rgb(0x2E3129), built: rgb(0x33342C),
        green: rgb(0x2D3D2C), sand: rgb(0x3B382B), ice: rgb(0x4A4D49), paved: rgb(0x393A31), building: rgb(0x3E3F35), buildingEdge: rgb(0x4D4D41),
        casing: rgb(0x20221D), path: rgb(0x4E4D41), service: rgb(0x49493E), minor: rgb(0x545347),
        medium: rgb(0x625F50), major: rgb(0x767058), highway: rgb(0x9C7B4B),
        rail: rgb(0x625F50), runway: rgb(0x4E4D42), border: rgb(0x847C66))

    static func rgb(_ hex: Int) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

/// Draws one map tile into an image. Runs off the main thread.
nonisolated enum StreetTileRenderer {
    /// Size at which a tile is meant to be shown, before fractional zoom.
    static let tilePoints: CGFloat = 512

    /// Sides of a tile that border on nothing; they fade into the world map underneath.
    struct Edges: OptionSet, Sendable {
        let rawValue: Int
        static let left = Edges(rawValue: 1), right = Edges(rawValue: 2), top = Edges(rawValue: 4), bottom = Edges(rawValue: 8)
    }

    /// - Parameter source: The data tile to draw from: `key` itself or a less detailed one containing it.
    static func image(for key: TileKey, source: TileKey, tile: StreetMap.Tile, fading: Edges, scale: CGFloat,
                      style: StreetMapStyle = .day) -> CGImage? {
        let pixels = Int(tilePoints * scale)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        let full = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        ctx.setFillColor(style.water)
        ctx.fill(full)

        // Tile units → pixels, with y pointing down.
        let depth = key.z - source.z
        let unit = CGFloat(pixels) * CGFloat(1 << depth) / StreetMap.extent
        ctx.translateBy(x: 0, y: CGFloat(pixels))
        ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: -CGFloat(key.x - source.x << depth) * CGFloat(pixels), y: -CGFloat(key.y - source.y << depth) * CGFloat(pixels))
        ctx.scaleBy(x: unit, y: unit)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        let point = scale / unit
        let z = Double(key.z)

        func fill(_ shape: StreetShape, _ color: CGColor) {
            guard let path = tile.shapes[shape] else { return }
            ctx.addPath(path)
            ctx.setFillColor(color)
            ctx.fillPath(using: .winding)
        }
        func stroke(_ shape: StreetShape, _ color: CGColor, _ width: Double) {
            guard width > 0, let path = tile.shapes[shape] else { return }
            ctx.addPath(path)
            ctx.setStrokeColor(color)
            ctx.setLineWidth(CGFloat(width) * point)
            ctx.strokePath()
        }

        fill(.land, style.land)
        fill(.farm, style.farm)
        fill(.built, style.built)
        fill(.green, style.green)
        fill(.sand, style.sand)
        fill(.ice, style.ice)
        fill(.paved, style.paved)
        fill(.water, style.water)
        stroke(.river, style.water, width(z, [(8, 0.5), (11, 1), (14, 2.5), (16, 6)]))
        if z >= 14 {
            fill(.building, style.building)
            if z >= 15 { stroke(.building, style.buildingEdge, 0.5) }
        }
        stroke(.runway, style.runway, width(z, [(9, 1), (11, 3), (13, 9), (15, 30)]))
        stroke(.taxiway, style.runway, width(z, [(12, 0.6), (14, 3), (16, 10)]))

        ctx.saveGState()
        ctx.setLineCap(.butt)
        stroke(.border, style.border, z < 4 ? 0.5 : z < 8 ? 0.7 : 0.9)
        ctx.restoreGState()

        let roads: [(StreetShape, CGColor, [(Double, Double)])] = [
            (.path, style.path, [(14, 0.4), (15, 0.8), (16, 1.5)]),
            (.service, style.service, [(13, 0.3), (14, 0.7), (15, 1.5), (16, 3.5)]),
            (.minor, style.minor, [(11, 0.3), (12, 0.5), (13, 0.9), (14, 1.8), (15, 3.4), (16, 7)]),
            (.medium, style.medium, [(8, 0.4), (10, 0.6), (12, 1.2), (14, 3.2), (15, 5), (16, 10)]),
            (.major, style.major, [(6, 0.4), (8, 0.7), (10, 1), (12, 2), (14, 4.4), (15, 7), (16, 13)]),
            (.highway, style.highway, [(5, 0.5), (6, 0.7), (8, 1.1), (10, 1.6), (12, 2.8), (14, 5.2), (15, 8), (16, 14)]),
        ]
        if z >= 12 {
            for (shape, _, widths) in roads.dropFirst(2) { stroke(shape, style.casing, width(z, widths) + (z >= 14 ? 1.6 : 1)) }
        }
        // Quieter from far away, where hundreds of roads share the screen.
        let strength = min(1, max(0.45, (z - 6) / 7))
        for (shape, color, widths) in roads {
            stroke(shape, color.copy(alpha: shape == .highway ? (1 + strength) / 2 : strength) ?? color, width(z, widths))
        }

        // Railways: a thin line with small cross ties close up.
        stroke(.rail, style.rail, width(z, [(9, 0.4), (12, 0.7), (14, 1.1), (16, 1.8)]))
        if z >= 14, let rail = tile.shapes[.rail] {
            ctx.saveGState()
            ctx.setLineCap(.butt)
            ctx.setLineDash(phase: 0, lengths: [1.2 * point, 7 * point])
            ctx.addPath(rail)
            ctx.setStrokeColor(style.rail)
            ctx.setLineWidth(CGFloat(width(z, [(14, 3.6), (16, 6)])) * point)
            ctx.strokePath()
            ctx.restoreGState()
        }

        if !fading.isEmpty { fade(fading, in: ctx, size: CGFloat(pixels), space: space) }
        return ctx.makeImage()
    }

    /// Line width in points at a zoom level, interpolated between stops; 0 before the first stop.
    static func width(_ z: Double, _ stops: [(Double, Double)]) -> Double {
        guard let first = stops.first, let last = stops.last, z >= first.0 else { return 0 }
        guard z < last.0 else { return last.1 }
        for (a, b) in zip(stops, stops.dropFirst()) where z <= b.0 {
            return a.1 + (b.1 - a.1) * (z - a.0) / (b.0 - a.0)
        }
        return last.1
    }

    private static func fade(_ edges: Edges, in ctx: CGContext, size: CGFloat, space: CGColorSpace) {
        let clear = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0), solid = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        guard let gradient = CGGradient(colorsSpace: space, colors: [clear, solid] as CFArray, locations: [0, 1]) else { return }
        ctx.concatenate(ctx.ctm.inverted())
        ctx.setBlendMode(.destinationIn)
        let reach = size * 0.35
        // Bitmap coordinates: y points up here.
        func apply(_ edge: Edges, _ start: CGPoint, _ end: CGPoint) {
            guard edges.contains(edge) else { return }
            ctx.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        apply(.left, .zero, CGPoint(x: reach, y: 0))
        apply(.right, CGPoint(x: size, y: 0), CGPoint(x: size - reach, y: 0))
        apply(.bottom, .zero, CGPoint(x: 0, y: reach))
        apply(.top, CGPoint(x: 0, y: size), CGPoint(x: 0, y: size - reach))
    }
}
