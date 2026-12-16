import CoreGraphics
import Foundation

/// One square of the Web Mercator map: zoom `z` has 2^z × 2^z tiles.
nonisolated struct TileKey: Hashable, Sendable {
    let z: Int, x: Int, y: Int

    var parent: TileKey { TileKey(z: z - 1, x: x >> 1, y: y >> 1) }
    var children: [TileKey] {
        [TileKey(z: z + 1, x: x * 2, y: y * 2), TileKey(z: z + 1, x: x * 2 + 1, y: y * 2),
         TileKey(z: z + 1, x: x * 2, y: y * 2 + 1), TileKey(z: z + 1, x: x * 2 + 1, y: y * 2 + 1)]
    }
    /// Area in projected unit coordinates.
    var unitRect: CGRect {
        let s = 1 / CGFloat(1 << z)
        return CGRect(x: CGFloat(x) * s, y: CGFloat(y) * s, width: s, height: s)
    }
}

/// Shapes in the street map, in drawing order. Raw values match `Tools/build_street_map.py`.
nonisolated enum StreetShape: UInt8, CaseIterable, Sendable {
    case land, farm, built, green, sand, paved, water, river, building, runway, taxiway
    case path, service, minor, medium, major, highway, rail, border, ice

    var isArea: Bool {
        switch self {
        case .land, .farm, .built, .green, .sand, .paved, .water, .building, .ice: true
        default: false
        }
    }
}

nonisolated struct StreetLabel: Sendable {
    enum Kind: UInt8, Sendable { case city, district, neighbourhood, station, park, water, road, airport }
    let kind: Kind
    let name: String
    /// Map zoom from which the label is useful.
    let minZoom: Double
    /// Lower is more important.
    let priority: Int
    /// Along a street, in radians, always readable left to right; nil for level text.
    let angle: Double?
    /// Projected unit coordinates.
    let point: CGPoint
}

/// Detailed map data bundled with the app (`streets.atlasmap`), made from OpenStreetMap.
/// The whole world has coastlines, land cover and big cities; the areas listed in
/// `Tools/street_map_areas.json` go down to streets or buildings.
nonisolated final class StreetMap: Sendable {
    /// Tile coordinates run 0...extent.
    static let extent: CGFloat = 2048

    /// Unchecked because CGPath isn't marked Sendable; these are immutable copies.
    struct Tile: @unchecked Sendable {
        var shapes: [StreetShape: CGPath] = [:]
        var labels: [StreetLabel] = []
    }

    private let data: Data
    private let index: [TileKey: Range<Int>]

    init(data: Data) {
        self.data = data
        index = Self.readIndex(data)
    }

    convenience init(bundle: Bundle) {
        let url = bundle.url(forResource: "streets", withExtension: "atlasmap")
        self.init(data: url.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) } ?? Data())
    }

    var isEmpty: Bool { index.isEmpty }
    var tileCount: Int { index.count }

    /// The most detailed tile that contains `key`: itself, or a less detailed one around it.
    func source(for key: TileKey) -> TileKey? {
        var k = key
        while k.z >= 0 {
            if index[k] != nil { return k }
            k = k.parent
        }
        return nil
    }

    func tile(_ key: TileKey) -> Tile? {
        guard let range = index[key],
              let body = try? (data.subdata(in: range) as NSData).decompressed(using: .zlib) as Data else { return nil }
        return Self.decode(body, key: key)
    }

    // MARK: Reading

    private static func readIndex(_ data: Data) -> [TileKey: Range<Int>] {
        guard data.count > 9, data.prefix(4).elementsEqual("ATSM".utf8), data[data.startIndex + 4] == 1 else { return [:] }
        var r = ByteReader(data)
        r.position = 5
        let count = r.u32()
        guard data.count >= 9 + count * 17 else { return [:] }
        var index: [TileKey: Range<Int>] = [:]
        index.reserveCapacity(count)
        for _ in 0..<count {
            let key = TileKey(z: r.u8(), x: r.u32(), y: r.u32())
            let offset = r.u32(), length = r.u32()
            if offset + length <= data.count { index[key] = offset..<(offset + length) }
        }
        return index
    }

    private static func decode(_ body: Data, key: TileKey) -> Tile {
        var tile = Tile()
        var r = ByteReader(body)
        for _ in 0..<r.u8() {
            let shape = StreetShape(rawValue: UInt8(r.u8()))
            let path = CGMutablePath()
            var x = 0, y = 0
            for _ in 0..<r.varint() {
                for i in 0..<r.varint() {
                    x += r.zigzag(); y += r.zigzag()
                    let p = CGPoint(x: x, y: y)
                    if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                if shape?.isArea == true { path.closeSubpath() }
            }
            if let shape { tile.shapes[shape] = path.copy() }
        }
        let rect = key.unitRect
        for _ in 0..<r.varint() {
            let kind = StreetLabel.Kind(rawValue: UInt8(r.u8()))
            let minZoom = Double(r.u8()) / 8
            let priority = r.u8(), angle = r.u8(), x = r.u16(), y = r.u16()
            let name = r.string(r.u8())
            guard let kind else { continue }
            tile.labels.append(StreetLabel(
                kind: kind, name: name, minZoom: minZoom, priority: priority,
                angle: angle == 255 ? nil : Double(angle > 90 ? angle - 180 : angle) * .pi / 180,
                point: CGPoint(x: rect.minX + CGFloat(x) / extent * rect.width, y: rect.minY + CGFloat(y) / extent * rect.height)))
        }
        return tile
    }
}

/// Reads little-endian values; returns zeros past the end, so damaged data can't crash the app.
private nonisolated struct ByteReader {
    private let bytes: [UInt8]
    private let source: Data?
    var position = 0

    init(_ data: Data) {
        // The index sits at the front of a large mapped file, so copy no more than it needs.
        if data.count > 4_000_000 { bytes = []; source = data } else { bytes = [UInt8](data); source = nil }
    }

    mutating func u8() -> Int {
        defer { position += 1 }
        if let source { return position < source.count ? Int(source[source.startIndex + position]) : 0 }
        return position < bytes.count ? Int(bytes[position]) : 0
    }
    mutating func u16() -> Int { let a = u8(); return a | u8() << 8 }
    mutating func u32() -> Int { let a = u16(); return a | u16() << 16 }

    mutating func varint() -> Int {
        var value = 0, shift = 0
        while shift < 56 {
            let byte = u8()
            value |= (byte & 127) << shift
            if byte < 128 { break }
            shift += 7
        }
        return value
    }
    mutating func zigzag() -> Int { let v = varint(); return (v >> 1) ^ -(v & 1) }

    mutating func string(_ count: Int) -> String {
        defer { position += count }
        guard position + count <= bytes.count else { return "" }
        return String(decoding: bytes[position..<position + count], as: UTF8.self)
    }
}
