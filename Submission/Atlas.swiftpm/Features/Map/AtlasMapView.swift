import SwiftUI

nonisolated struct MapCamera: Equatable {
    /// Center in projected unit coordinates (x may leave [0, 1) when wrapping around the globe).
    var center: CGPoint
    /// log2 zoom; the world is `256 · 2^zoom` points wide.
    var zoom: Double

    var scale: CGFloat { 256 * pow(2, zoom) }

    static let world = MapCamera(center: CGPoint(x: 0.52, y: 0.40), zoom: 1.2)
}

/// Owns the camera so screens (trip overview, Footprints, Friends) can fit content and animate.
@Observable
final class MapController {
    var camera: MapCamera = .world
    var viewSize: CGSize = .zero
    /// Areas covered by overlapping UI (sheet, header); fitting keeps content inside the rest.
    var insets = EdgeInsets(top: 60, leading: 24, bottom: 60, trailing: 24)
    var reduceMotion = false
    let maxZoom: Double = 17

    var minZoom: Double {
        guard viewSize.height > 0 else { return 0 }
        return max(0, log2(viewSize.width / 256) - 0.2)
    }

    func setCamera(_ target: MapCamera, animated: Bool = true) {
        var t = target
        t.zoom = min(max(t.zoom, minZoom), maxZoom)
        t.center.y = min(max(t.center.y, 0), 1)
        // Take the shortest way around the globe.
        t.center.x += (camera.center.x - t.center.x).rounded()
        if animated && !reduceMotion {
            withAnimation(.smooth(duration: 0.75)) { camera = t }
        } else {
            camera = t
        }
    }

    /// Fits projected points into the visible (uncovered) part of the map.
    func fit(_ points: [CGPoint], maxZoom fitMaxZoom: Double = 14, animated: Bool = true) {
        guard viewSize.width > 0, let rect = MapProjection.circularBounds(points) else { return }
        let availW = max(80, viewSize.width - insets.leading - insets.trailing)
        let availH = max(80, viewSize.height - insets.top - insets.bottom)
        let w = max(rect.width, 1e-7), h = max(rect.height, 1e-7)
        let fitScale = min(availW / w, availH / h) * 0.84
        let zoom = max(min(log2(fitScale / 256), fitMaxZoom), minZoom)
        let s = 256 * pow(2, zoom)
        let visibleCenter = CGPoint(x: insets.leading + availW / 2, y: insets.top + availH / 2)
        let dx = visibleCenter.x - viewSize.width / 2, dy = visibleCenter.y - viewSize.height / 2
        setCamera(MapCamera(center: CGPoint(x: rect.midX - dx / s, y: rect.midY - dy / s), zoom: zoom), animated: animated)
    }

    func fit(coordinates: [GeoCoordinate], maxZoom: Double = 14, animated: Bool = true) {
        fit(coordinates.map(MapProjection.project), maxZoom: maxZoom, animated: animated)
    }

    /// Centers the world in the visible (uncovered) part of the map.
    func showWorld(animated: Bool = true) {
        let zoom = max(MapCamera.world.zoom, minZoom)
        let s = 256 * pow(2, zoom)
        let dx = (insets.leading - insets.trailing) / 2, dy = (insets.top - insets.bottom) / 2
        let c = MapCamera.world.center
        setCamera(MapCamera(center: CGPoint(x: c.x - dx / s, y: c.y - dy / s), zoom: zoom), animated: animated)
    }

    func zoom(by delta: Double) {
        setCamera(MapCamera(center: camera.center, zoom: camera.zoom + delta))
    }
}

/// ATLAS's offline map: Natural Earth land drawn with Canvas, routes and markers on top.
/// Works without any network connection.
struct AtlasMapView: View {
    @Bindable var controller: MapController
    var content: MapContent
    var selection: MapTarget? = nil
    var highlightedCountries: Set<String> = []
    var interactive = true
    var showsCountryLabels = true
    var friendBadges: [UUID: (initials: String, color: Color)] = [:]
    var onSelect: (MapTarget?) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @State private var lastTranslation: CGSize = .zero
    @State private var pinchStart: MapCamera?

    var body: some View {
        GeometryReader { geo in
            MapLayer(camera: controller.camera, size: geo.size, content: content, selection: selection,
                     highlightedCountries: highlightedCountries, showsCountryLabels: showsCountryLabels,
                     friendBadges: friendBadges, onSelect: onSelect, onFocus: { points in
                         controller.fit(points, maxZoom: max(controller.camera.zoom + 2, 6))
                     })
                .contentShape(Rectangle())
                .simultaneousGesture(pan, including: interactive ? .all : .subviews)
                .simultaneousGesture(pinch, including: interactive ? .all : .subviews)
                .onAppear {
                    controller.viewSize = geo.size
                    controller.reduceMotion = reduceMotion
                    StreetTileStore.shared.displayScale = displayScale
                    StreetTileStore.shared.style = colorScheme == .dark ? .dusk : .day
                }
                .onChange(of: colorScheme) { _, scheme in StreetTileStore.shared.style = scheme == .dark ? .dusk : .day }
                .onChange(of: geo.size) { _, size in controller.viewSize = size }
                .onChange(of: reduceMotion) { _, value in controller.reduceMotion = value }
        }
        .background(Palette.mapOcean)
        .clipped()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Map")
    }

    private var pan: some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                let delta = CGSize(width: value.translation.width - lastTranslation.width,
                                   height: value.translation.height - lastTranslation.height)
                lastTranslation = value.translation
                guard pinchStart == nil else { return }
                let s = controller.camera.scale
                var c = controller.camera
                c.center.x -= delta.width / s
                c.center.y = min(max(c.center.y - delta.height / s, 0), 1)
                controller.camera = c
            }
            .onEnded { value in
                lastTranslation = .zero
                guard pinchStart == nil, !reduceMotion else { return }
                let s = controller.camera.scale
                let dx = (value.predictedEndTranslation.width - value.translation.width) * 0.45 / s
                let dy = (value.predictedEndTranslation.height - value.translation.height) * 0.45 / s
                guard !reduceMotion, abs(dx) + abs(dy) > 0.5 / s else { return }
                var c = controller.camera
                c.center.x -= dx
                c.center.y = min(max(c.center.y - dy, 0), 1)
                withAnimation(.easeOut(duration: 0.5)) { controller.camera = c }
            }
    }

    private var pinch: some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.005)
            .onChanged { value in
                if pinchStart == nil { pinchStart = controller.camera }
                guard let start = pinchStart else { return }
                let size = controller.viewSize
                let anchor = value.startLocation
                let s0 = start.scale
                let unitAnchor = CGPoint(x: start.center.x + (anchor.x - size.width / 2) / s0,
                                         y: start.center.y + (anchor.y - size.height / 2) / s0)
                let z = min(max(start.zoom + log2(value.magnification), controller.minZoom), controller.maxZoom)
                let s1 = 256 * pow(2, z)
                controller.camera = MapCamera(
                    center: CGPoint(x: unitAnchor.x - (anchor.x - size.width / 2) / s1,
                                    y: min(max(unitAnchor.y - (anchor.y - size.height / 2) / s1, 0), 1)),
                    zoom: z)
            }
            .onEnded { _ in
                pinchStart = nil
                lastTranslation = .zero
            }
    }
}

// MARK: - Animatable rendering layer

private struct MapLayer: View, Animatable {
    var camera: MapCamera
    let size: CGSize
    let content: MapContent
    let selection: MapTarget?
    let highlightedCountries: Set<String>
    let showsCountryLabels: Bool
    let friendBadges: [UUID: (initials: String, color: Color)]
    let onSelect: (MapTarget?) -> Void
    let onFocus: ([CGPoint]) -> Void

    /// Animates 1/scale rather than zoom. Centre and 1/scale changing together keep the
    /// destination in view, instead of crossing empty ocean at high zoom on the way.
    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, Double> {
        get { AnimatablePair(AnimatablePair(camera.center.x, camera.center.y), 1 / Double(camera.scale)) }
        set {
            camera.center = CGPoint(x: newValue.first.first, y: newValue.first.second)
            if newValue.second > 0 { camera.zoom = log2(1 / newValue.second / 256) }
        }
    }

    private var scale: CGFloat { camera.scale }

    private func screen(_ p: CGPoint, k: CGFloat = 0) -> CGPoint {
        CGPoint(x: (p.x + k - camera.center.x) * scale + size.width / 2,
                y: (p.y - camera.center.y) * scale + size.height / 2)
    }

    /// Screen position of a point using the world copy nearest the camera.
    private func nearestScreen(_ p: CGPoint) -> CGPoint {
        screen(p, k: (camera.center.x - p.x).rounded())
    }

    private var visibleUnitRect: CGRect {
        CGRect(x: camera.center.x - size.width / 2 / scale, y: camera.center.y - size.height / 2 / scale,
               width: size.width / scale, height: size.height / scale)
    }

    var body: some View {
        let store = StreetTileStore.shared
        let _ = store.revision  // Redraw when more street tiles are ready.
        let street = store.frame(visible: visibleUnitRect, zoom: camera.zoom)
        let markers = displayMarkers
        ZStack(alignment: .topLeading) {
            Canvas(rendersAsynchronously: false) { ctx, _ in
                if !street.coversView { drawLand(&ctx) }
                drawStreets(street, &ctx)
                drawGrid(&ctx)
                drawVisitedCountries(&ctx)
                if showsCountryLabels { drawCountryLabels(&ctx) }
                if camera.zoom >= StreetTileStore.labelCameraZoom { drawStreetLabels(street.labels, avoiding: markers, &ctx) }
                drawRoutes(&ctx)
            }
            .onTapGesture(coordinateSpace: .local) { location in
                onSelect(hitTestRoute(at: location))
            }
            .accessibilityHidden(true)

            ForEach(markers) { marker in
                markerView(marker)
                    .position(marker.position)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    // MARK: Land

    /// Runs `draw` once per visible copy of the world, in unit coordinates.
    private func inWorldCopies(_ ctx: GraphicsContext, _ draw: (inout GraphicsContext, CGRect) -> Void) {
        let visible = visibleUnitRect
        for k in Int(floor(visible.minX))...Int(floor(visible.maxX)) {
            var layer = ctx
            layer.concatenate(CGAffineTransform(translationX: size.width / 2 - (camera.center.x - CGFloat(k)) * scale,
                                                y: size.height / 2 - camera.center.y * scale).scaledBy(x: scale, y: scale))
            draw(&layer, visible.offsetBy(dx: -CGFloat(k), dy: 0))
        }
    }

    private var usesLowDetail: Bool { camera.zoom < 3.4 }

    private func drawLand(_ ctx: inout GraphicsContext) {
        let atlas = WorldAtlas.shared
        let hairline = 0.8 / scale
        inWorldCopies(ctx) { layer, visible in
            if usesLowDetail {
                layer.fill(atlas.landLowDetail, with: .color(Palette.mapLand))
                layer.stroke(atlas.landLowDetail, with: .color(Palette.mapBorder), lineWidth: hairline)
            } else {
                for c in atlas.countries where c.bounds.intersects(visible) {
                    layer.fill(c.highDetail, with: .color(Palette.mapLand))
                    layer.stroke(c.highDetail, with: .color(Palette.mapBorder), lineWidth: hairline)
                }
            }
        }
    }

    /// Country outlines are coarse, so the highlight fades out as streets take over.
    private func drawVisitedCountries(_ ctx: inout GraphicsContext) {
        let strength = min(1, max(0, (9 - camera.zoom) / 3))
        guard strength > 0, !highlightedCountries.isEmpty else { return }
        inWorldCopies(ctx) { layer, _ in
            layer.opacity = strength
            for code in highlightedCountries {
                for c in WorldAtlas.shared.shapes(for: code) {
                    layer.fill(usesLowDetail ? c.lowDetail : c.highDetail, with: .color(Palette.mapVisited))
                }
            }
        }
    }

    // MARK: Grid

    /// Lines of latitude and longitude every 15 degrees, as in a printed atlas. They fade out as
    /// streets take over.
    private func drawGrid(_ ctx: inout GraphicsContext) {
        let strength = min(1, max(0, (6 - camera.zoom) / 2))
        guard strength > 0 else { return }
        var path = Path()
        let visible = visibleUnitRect
        for i in Int(floor(visible.minX * 24))...Int(ceil(visible.maxX * 24)) {
            let x = (CGFloat(i) / 24 - camera.center.x) * scale + size.width / 2
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x, y: size.height))
        }
        for latitude in stride(from: -75.0, through: 75, by: 15) {
            let y = screen(MapProjection.project(GeoCoordinate(latitude, 0))).y
            guard y >= 0, y <= size.height else { continue }
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: size.width, y: y))
        }
        ctx.stroke(path, with: .color(Palette.mapGrid.opacity(strength)), lineWidth: 0.6)
    }

    // MARK: Streets

    private func drawStreets(_ street: StreetTileStore.Frame, _ ctx: inout GraphicsContext) {
        for tile in street.tiles {
            let origin = screen(tile.rect.origin)
            // A hair larger than exact, so no gaps show between neighbours.
            let rect = CGRect(x: origin.x, y: origin.y, width: tile.rect.width * scale, height: tile.rect.height * scale)
            ctx.draw(tile.image, in: rect.insetBy(dx: -0.25, dy: -0.25))
        }
    }

    private func drawStreetLabels(_ labels: [StreetLabel], avoiding markers: [DisplayMarker], _ ctx: inout GraphicsContext) {
        let zoom = camera.zoom - 1
        var occupied: [CGRect] = []
        for marker in markers {
            let p = marker.position
            occupied.append(CGRect(x: p.x - 20, y: p.y - 20, width: 40, height: 40))
            // The pin's own name, shown below it close up.
            if case .single(let m) = marker.kind, m.kind == .poi, Self.showsPlaceNames(at: camera.zoom) || m.target == selection {
                let width = CGFloat(m.title.count) * 6.2 + 12
                occupied.append(CGRect(x: p.x - width / 2, y: p.y - 4, width: width, height: 40))
            }
        }
        var seen = Set<String>()
        ctx.drawLayer { layer in
            layer.addFilter(.shadow(color: Palette.mapLand.opacity(0.95), radius: 1.5))
            for label in labels.sorted(by: { ($0.priority, $0.name) < ($1.priority, $1.name) }) {
                guard zoom >= label.minZoom, label.kind.isShown(atZoom: zoom), !seen.contains(label.name) else { continue }
                let p = nearestScreen(label.point)
                guard p.x > -30, p.x < size.width + 30, p.y > -15, p.y < size.height + 15 else { continue }
                let text = layer.resolve(label.styledText)
                let ts = text.measure(in: CGSize(width: label.kind == .road ? 400 : 110, height: 60))
                let hasDot = label.kind == .station
                let angle = label.angle ?? 0
                let w = abs(cos(angle)) * ts.width + abs(sin(angle)) * ts.height
                let h = abs(sin(angle)) * ts.width + abs(cos(angle)) * ts.height
                let center = hasDot ? CGPoint(x: p.x, y: p.y + 6 + ts.height / 2) : p
                var rect = CGRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)
                if hasDot { rect = rect.union(CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)) }
                rect = rect.insetBy(dx: -8, dy: -6)
                guard !occupied.contains(where: { $0.intersects(rect) }) else { continue }
                occupied.append(rect)
                seen.insert(label.name)
                if hasDot {
                    let dot = CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)
                    layer.fill(Path(ellipseIn: dot), with: .color(label.kind.color))
                }
                if angle == 0 {
                    layer.draw(text, in: CGRect(x: center.x - ts.width / 2, y: center.y - ts.height / 2, width: ts.width, height: ts.height))
                } else {
                    var turned = layer
                    turned.translateBy(x: p.x, y: p.y)
                    turned.rotate(by: .radians(angle))
                    turned.draw(text, at: .zero)
                }
            }
        }
    }

    private func drawCountryLabels(_ ctx: inout GraphicsContext) {
        guard camera.zoom > 2.1, camera.zoom < 6.5 else { return }
        let maxRank = Int(camera.zoom * 1.4)
        var occupied: [CGRect] = []
        var seen = Set<String>()
        for c in WorldAtlas.shared.countries where c.labelRank <= maxRank && !c.name.isEmpty {
            guard seen.insert(c.name).inserted else { continue }
            let p = nearestScreen(c.labelPoint)
            guard p.x > -40, p.x < size.width + 40, p.y > -20, p.y < size.height + 20 else { continue }
            let text = ctx.resolve(Text(c.name.uppercased()).font(.system(size: 9.5, weight: .medium, design: .serif)).tracking(1.6)
                .foregroundStyle(Palette.textSecondary))
            let ts = text.measure(in: CGSize(width: 200, height: 20))
            let rect = CGRect(x: p.x - ts.width / 2, y: p.y - ts.height / 2, width: ts.width, height: ts.height).insetBy(dx: -6, dy: -4)
            guard !occupied.contains(where: { $0.intersects(rect) }) else { continue }
            occupied.append(rect)
            ctx.draw(text, at: p)
        }
    }

    // MARK: Routes

    private func drawRoutes(_ ctx: inout GraphicsContext) {
        let visible = visibleUnitRect.insetBy(dx: -0.02, dy: -0.02)
        let ordered = content.routes.sorted { a, _ in a.target != selection }
        for route in ordered {
            guard let bounds = boundingRect(route.points) else { continue }
            let isSelected = selection != nil && route.target == selection
            let dimmed = selection != nil && !isSelected
            for k in Int(floor(visible.minX - bounds.maxX))...Int(ceil(visible.maxX - bounds.minX)) {
                guard bounds.offsetBy(dx: CGFloat(k), dy: 0).intersects(visible) else { continue }
                var path = Path()
                for (i, p) in route.points.enumerated() {
                    let s = screen(p, k: CGFloat(k))
                    if i == 0 { path.move(to: s) } else { path.addLine(to: s) }
                }
                let color = route.mode.color.opacity(route.isMuted ? 0.35 : (dimmed ? 0.3 : 1))
                let width: CGFloat = isSelected ? 4 : 2.4
                let dash: [CGFloat] = switch route.source {
                case .straight: [0.5, 6]
                case .approximate: [8, 5]
                default: []
                }
                if isSelected {
                    ctx.stroke(path, with: .color(route.mode.color.opacity(0.28)), style: StrokeStyle(lineWidth: 12, lineCap: .round, lineJoin: .round))
                }
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
                if isSelected, route.points.count > 1 {
                    let mid = screen(route.points[route.points.count / 2], k: CGFloat(k))
                    var symbol = ctx.resolve(Image(systemName: route.mode.symbol))
                    symbol.shading = .color(Palette.onColor)
                    ctx.fill(Path(ellipseIn: CGRect(x: mid.x - 13, y: mid.y - 13, width: 26, height: 26)), with: .color(route.mode.color))
                    ctx.draw(symbol, in: CGRect(x: mid.x - 7, y: mid.y - 7, width: 14, height: 14))
                }
            }
        }
    }

    private func boundingRect(_ points: [CGPoint]) -> CGRect? {
        guard let first = points.first else { return nil }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) }
        return CGRect(x: minX, y: minY, width: max(maxX - minX, 1e-9), height: max(maxY - minY, 1e-9))
    }

    private func hitTestRoute(at location: CGPoint) -> MapTarget? {
        var best: (MapTarget, CGFloat)?
        for route in content.routes {
            guard let target = route.target, route.points.count > 1 else { continue }
            for k in -1...1 {
                let pts = route.points.map { screen($0, k: CGFloat(k) + (camera.center.x - route.points[0].x).rounded()) }
                for (a, b) in zip(pts, pts.dropFirst()) {
                    let d = distance(location, a, b)
                    if d < 18, d < (best?.1 ?? .infinity) { best = (target, d) }
                }
            }
        }
        return best?.0
    }

    private func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        guard len2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    // MARK: Markers, progressive detail and clustering

    private static func showsPlaceNames(at zoom: Double) -> Bool { zoom > 12.5 }

    private enum DisplayKind {
        case single(MapMarker)
        case cluster([MapMarker])
        case city(String, [MapMarker])
    }

    private struct DisplayMarker: Identifiable {
        let id: String
        let position: CGPoint
        let kind: DisplayKind
    }

    /// World/regional zoom shows city summaries; city zoom shows individual places,
    /// clustered on a screen-space grid so markers never pile up.
    private var displayMarkers: [DisplayMarker] {
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -40, dy: -40)
        var result: [DisplayMarker] = []
        var pois: [(MapMarker, CGPoint)] = []

        for m in content.markers {
            let p = nearestScreen(m.point)
            guard bounds.contains(p) else { continue }
            switch m.kind {
            case .poi:
                if m.badge != nil || (selection != nil && m.target == selection) {
                    result.append(DisplayMarker(id: m.id, position: p, kind: .single(m)))
                } else {
                    pois.append((m, p))
                }
            case .endpoint, .friend:
                result.insert(DisplayMarker(id: m.id, position: p, kind: .single(m)), at: 0)
            }
        }

        if camera.zoom < 6.2 {
            // City summaries, then a greedy screen-space merge so neighbouring cities
            // (Kyoto, Osaka, Nara at country zoom) never draw on top of each other.
            struct Group { var key: String; var name: String; var items: [(MapMarker, CGPoint)]; var position: CGPoint; var cities = 1 }
            let byCity = Dictionary(grouping: pois, by: { $0.0.cityKey })
            var groups: [Group] = []
            for (key, items) in byCity {
                var sx: CGFloat = 0, sy: CGFloat = 0
                for item in items { sx += item.1.x; sy += item.1.y }
                let n = CGFloat(items.count)
                groups.append(Group(key: key, name: items[0].0.cityName, items: items, position: CGPoint(x: sx / n, y: sy / n)))
            }
            groups.sort { a, b in
                if a.items.count != b.items.count { return a.items.count > b.items.count }
                return a.key < b.key
            }
            var merged: [Group] = []
            for g in groups {
                if let i = merged.firstIndex(where: { hypot($0.position.x - g.position.x, $0.position.y - g.position.y) < 76 }) {
                    merged[i].items += g.items
                    merged[i].cities += 1
                } else {
                    merged.append(g)
                }
            }
            for g in merged {
                if g.items.count == 1 {
                    result.append(DisplayMarker(id: g.items[0].0.id, position: g.items[0].1, kind: .single(g.items[0].0)))
                } else {
                    let label = g.cities > 1 ? "\(g.name) +\(g.cities - 1)" : g.name
                    result.append(DisplayMarker(id: "city-\(g.key)", position: g.position, kind: .city(label, g.items.map(\.0))))
                }
            }
        } else {
            let cell: CGFloat = 44
            var grid: [String: [(MapMarker, CGPoint)]] = [:]
            for item in pois {
                grid["\(Int(floor(item.1.x / cell))):\(Int(floor(item.1.y / cell)))", default: []].append(item)
            }
            for (key, items) in grid {
                if items.count == 1 {
                    result.append(DisplayMarker(id: items[0].0.id, position: items[0].1, kind: .single(items[0].0)))
                } else {
                    let avg = CGPoint(x: items.map(\.1.x).reduce(0, +) / CGFloat(items.count),
                                      y: items.map(\.1.y).reduce(0, +) / CGFloat(items.count))
                    result.append(DisplayMarker(id: "cl-\(key)-\(items.map(\.0.id).sorted().first ?? "")", position: avg, kind: .cluster(items.map(\.0))))
                }
            }
        }
        return result.sorted { a, b in
            func rank(_ d: DisplayMarker) -> Int {
                if case .single(let m) = d.kind { return m.target == selection && selection != nil ? 3 : (m.kind == .endpoint ? 0 : 1) }
                return 2
            }
            return rank(a) < rank(b)
        }
    }

    @ViewBuilder
    private func markerView(_ marker: DisplayMarker) -> some View {
        switch marker.kind {
        case .single(let m):
            switch m.kind {
            case .endpoint: EndpointMarkerView(marker: m, showsLabel: camera.zoom > 3.2, isSelected: m.target == selection && selection != nil)
                .onTapGesture { onSelect(m.target) }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(m.title)
            case .poi:
                PlaceMarkerView(marker: m, isSelected: m.target == selection && selection != nil, showsLabel: Self.showsPlaceNames(at: camera.zoom))
                    .onTapGesture { onSelect(m.target) }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("\(m.title), \(m.subtitle)")
            case .friend:
                FriendMarkerView(marker: m, badge: friendBadge(for: m), isSelected: m.target == selection && selection != nil)
                    .onTapGesture { onSelect(m.target) }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(m.title)
            }
        case .cluster(let items):
            ClusterMarkerView(items: items)
                .onTapGesture { onFocus(items.map(\.point)) }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("\(items.count) places. Zoom in")
        case .city(let name, let items):
            CityMarkerView(name: name, items: items)
                .onTapGesture { onFocus(items.map(\.point)) }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("\(name), \(items.count) places. Zoom in")
        }
    }

    private func friendBadge(for marker: MapMarker) -> (initials: String, color: Color)? {
        switch marker.target {
        case .friend(let id), .trip(let id): return friendBadges[id]
        default: return nil
        }
    }
}

// MARK: - Street label styles

private extension StreetLabel {
    var styledText: Text {
        // Cities, towns and city wards are all "cities" in the data; only the big ones get big text.
        kind == .city && priority > 3 ? Text(name).font(.system(size: 12.5, weight: .semibold, design: .serif)).foregroundStyle(Palette.text.opacity(0.9)) : kind.text(name)
    }
}

private extension StreetLabel.Kind {
    var color: Color {
        switch self {
        case .city: Palette.text
        case .district: Palette.text.opacity(0.85)
        case .neighbourhood, .road: Palette.textSecondary
        case .airport, .station: Palette.place
        case .park: Palette.footprints
        case .water: Palette.ferry
        }
    }

    func text(_ name: String) -> Text {
        let styled: Text = switch self {
        case .city: Text(name).font(.system(size: 15, weight: .semibold, design: .serif))
        case .district: Text(name).font(.system(size: 11.5, weight: .semibold, design: .serif)).tracking(0.4)
        case .neighbourhood: Text(name).font(.system(size: 10.5, weight: .medium))
        case .airport: Text(name).font(.system(size: 11, weight: .semibold))
        case .station, .park: Text(name).font(.system(size: 10, weight: .medium))
        case .water: Text(name).font(.system(size: 10.5, weight: .medium, design: .serif)).italic()
        case .road: Text(name).font(.system(size: 9.5, weight: .medium))
        }
        return styled.foregroundStyle(color)
    }

    /// Big-area names step aside once you're close enough to see what's in them.
    func isShown(atZoom zoom: Double) -> Bool {
        switch self {
        case .city: zoom < 13
        case .district: zoom < 15.5
        case .airport: zoom < 15
        case .station: zoom >= 12
        case .park: zoom >= 12
        default: true
        }
    }
}

// MARK: - Marker views

private extension View {
    /// A slip of paper behind a name on the map.
    func mapLabelBackground() -> some View {
        background(Palette.card.opacity(0.94), in: .rect(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.rule, lineWidth: 0.75))
    }
}

private struct PlaceMarkerView: View {
    let marker: MapMarker
    let isSelected: Bool
    let showsLabel: Bool

    var body: some View {
        VStack(spacing: 3) {
            Group {
                if let badge = marker.badge { Text(badge) } else { Image(systemName: marker.symbol) }
            }
                .font(.system(size: isSelected ? 15 : marker.badge == nil ? 11 : 13, weight: marker.badge == nil ? .semibold : .bold))
                .foregroundStyle(Palette.onColor)
                .frame(width: isSelected ? 38 : 26, height: isSelected ? 38 : 26)
                .background(marker.color, in: .circle)
                .overlay(Circle().strokeBorder(Palette.card, lineWidth: isSelected ? 2.5 : 1.5))
                .shadow(color: .black.opacity(0.25), radius: isSelected ? 5 : 1.5, y: 1)
            if isSelected || showsLabel {
                Text(marker.title)
                    .font(.atlas(.caption2))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .mapLabelBackground()
                    .fixedSize()
            }
        }
        .opacity(marker.isMuted ? 0.45 : 1)
        .contentShape(.rect.inset(by: -8))
        .animation(.snappy(duration: 0.25), value: isSelected)
    }
}

private struct EndpointMarkerView: View {
    let marker: MapMarker
    let showsLabel: Bool
    let isSelected: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(marker.color)
                .frame(width: isSelected ? 12 : 9, height: isSelected ? 12 : 9)
                .overlay(Circle().strokeBorder(Palette.card, lineWidth: 2))
            if showsLabel, let label = marker.label {
                Text(label)
                    .font(.atlas(.caption2, .bold))
                    .foregroundStyle(Palette.text)
                    .fixedSize()
                    .offset(x: 0, y: -13)
            }
        }
        .frame(width: 30, height: 30)
        .contentShape(.rect)
    }
}

private struct ClusterMarkerView: View {
    let items: [MapMarker]

    var body: some View {
        Text("\(items.count)")
            .font(.footnote.weight(.bold).monospacedDigit())
            .foregroundStyle(Palette.text)
            .frame(width: 34, height: 34)
            .background(Circle().fill(Palette.card))
            .overlay(Circle().strokeBorder(dominantColor, lineWidth: 2.5))
            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
    }

    private var dominantColor: Color {
        let counts = Dictionary(grouping: items, by: \.symbol)
        return counts.max { $0.value.count < $1.value.count }?.value.first?.color ?? Palette.text
    }
}

private struct CityMarkerView: View {
    let name: String
    let items: [MapMarker]

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: -3) {
                ForEach(Array(uniqueColors.enumerated()), id: \.offset) { _, color in
                    Circle().fill(color).frame(width: 8, height: 8)
                        .overlay(Circle().strokeBorder(Palette.card, lineWidth: 1))
                }
            }
            Text(name.isEmpty ? "Places" : name)
                .font(.atlas(.caption))
            Text("\(items.count)")
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(Palette.textSecondary)
        }
        .foregroundStyle(Palette.text)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .mapLabelBackground()
        .fixedSize()
    }

    private var uniqueColors: [Color] {
        var seen = Set<String>()
        var colors: [Color] = []
        for item in items {
            let key = item.color.description
            if seen.insert(key).inserted { colors.append(item.color) }
        }
        return Array(colors.prefix(4))
    }
}

private struct FriendMarkerView: View {
    let marker: MapMarker
    let badge: (initials: String, color: Color)?
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 3) {
            Text(badge?.initials ?? "•")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: isSelected ? 40 : 32, height: isSelected ? 40 : 32)
                .background(badge?.color ?? marker.color, in: .circle)
                .overlay(Circle().strokeBorder(Palette.card, lineWidth: 2))
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            Text(marker.subtitle)
                .font(.atlas(.caption2))
                .foregroundStyle(Palette.text)
                .padding(.horizontal, 5).padding(.vertical, 1)
                .mapLabelBackground()
                .fixedSize()
        }
        .contentShape(.rect)
    }
}
