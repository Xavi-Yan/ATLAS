import SwiftUI

/// Procedurally drawn illustrations used for sample memories. They ship as code, so the
/// app needs no bundled photo files and no image licensing.
struct SampleArtwork: View {
    let key: String

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let rect = CGRect(origin: .zero, size: size)
            switch key {
            case "pacific-clouds":
                sky(&ctx, rect, [.init(red: 0.10, green: 0.14, blue: 0.32), .init(red: 0.95, green: 0.55, blue: 0.35)])
                sun(&ctx, CGPoint(x: w * 0.7, y: h * 0.72), r: h * 0.12, .init(red: 1, green: 0.85, blue: 0.6))
                for i in 0..<6 {
                    let y = h * (0.75 + Double(i % 3) * 0.07)
                    ctx.fill(Path(ellipseIn: CGRect(x: w * Double(i) * 0.2 - 30, y: y, width: w * 0.45, height: h * 0.12)), with: .color(.white.opacity(0.75)))
                }
                var wing = Path()
                wing.move(to: CGPoint(x: 0, y: h * 0.32)); wing.addLine(to: CGPoint(x: w * 0.62, y: h * 0.5))
                wing.addLine(to: CGPoint(x: w * 0.6, y: h * 0.56)); wing.addLine(to: CGPoint(x: 0, y: h * 0.48)); wing.closeSubpath()
                ctx.fill(wing, with: .color(.init(white: 0.12)))
            case "temple-smoke":
                sky(&ctx, rect, [.init(red: 0.98, green: 0.82, blue: 0.62), .init(red: 0.86, green: 0.45, blue: 0.32)])
                sun(&ctx, CGPoint(x: w * 0.25, y: h * 0.3), r: h * 0.1, .init(red: 1, green: 0.95, blue: 0.8))
                for tier in 0..<4 {
                    let tw = w * (0.55 - Double(tier) * 0.1), y = h * (0.78 - Double(tier) * 0.15)
                    var roof = Path()
                    roof.move(to: CGPoint(x: w / 2 - tw / 2 - 12, y: y)); roof.addLine(to: CGPoint(x: w / 2 + tw / 2 + 12, y: y))
                    roof.addLine(to: CGPoint(x: w / 2 + tw / 3, y: y - h * 0.06)); roof.addLine(to: CGPoint(x: w / 2 - tw / 3, y: y - h * 0.06)); roof.closeSubpath()
                    ctx.fill(roof, with: .color(.init(red: 0.25, green: 0.08, blue: 0.08)))
                    ctx.fill(Path(CGRect(x: w / 2 - tw / 3, y: y, width: tw * 2 / 3, height: h * 0.09)), with: .color(.init(red: 0.55, green: 0.12, blue: 0.1)))
                }
                ctx.fill(Path(CGRect(x: 0, y: h * 0.87, width: w, height: h * 0.13)), with: .color(.init(red: 0.3, green: 0.18, blue: 0.14)))
            case "lantern-alley":
                sky(&ctx, rect, [.init(red: 0.06, green: 0.04, blue: 0.08), .init(red: 0.22, green: 0.08, blue: 0.06)])
                for row in 0..<3 {
                    for i in 0..<5 {
                        let c = CGPoint(x: w * (0.1 + Double(i) * 0.2), y: h * (0.2 + Double(row) * 0.22))
                        ctx.fill(Path(ellipseIn: CGRect(x: c.x - 26, y: c.y - 26, width: 52, height: 52)), with: .color(.orange.opacity(0.18)))
                        ctx.fill(Path(roundedRect: CGRect(x: c.x - 11, y: c.y - 15, width: 22, height: 30), cornerRadius: 10), with: .color(.init(red: 1, green: 0.55, blue: 0.2)))
                    }
                }
                ctx.fill(Path(CGRect(x: 0, y: h * 0.82, width: w, height: h * 0.18)), with: .color(.init(red: 0.12, green: 0.06, blue: 0.05)))
            case "sushi-counter":
                sky(&ctx, rect, [.init(red: 0.85, green: 0.72, blue: 0.55), .init(red: 0.62, green: 0.45, blue: 0.3)])
                let colors: [Color] = [.init(red: 0.95, green: 0.45, blue: 0.35), .init(red: 0.98, green: 0.7, blue: 0.4), .init(red: 0.85, green: 0.25, blue: 0.3), .init(red: 0.95, green: 0.55, blue: 0.45)]
                ctx.fill(Path(roundedRect: CGRect(x: w * 0.08, y: h * 0.4, width: w * 0.84, height: h * 0.3), cornerRadius: 8), with: .color(.init(red: 0.2, green: 0.22, blue: 0.2)))
                for i in 0..<5 {
                    let x = w * (0.13 + Double(i) * 0.15)
                    ctx.fill(Path(roundedRect: CGRect(x: x, y: h * 0.52, width: w * 0.12, height: h * 0.1), cornerRadius: 10), with: .color(.white))
                    ctx.fill(Path(roundedRect: CGRect(x: x - 2, y: h * 0.47, width: w * 0.12 + 4, height: h * 0.08), cornerRadius: 10), with: .color(colors[i % colors.count]))
                }
            case "coast-bridge":
                sky(&ctx, rect, [.init(white: 0.86), .init(red: 0.6, green: 0.68, blue: 0.74)])
                ctx.fill(Path(CGRect(x: 0, y: h * 0.72, width: w, height: h * 0.28)), with: .color(.init(red: 0.25, green: 0.4, blue: 0.5)))
                var arch = Path()
                arch.move(to: CGPoint(x: w * 0.15, y: h * 0.72))
                arch.addQuadCurve(to: CGPoint(x: w * 0.85, y: h * 0.72), control: CGPoint(x: w * 0.5, y: h * 0.25))
                ctx.stroke(arch, with: .color(.init(white: 0.95)), lineWidth: 6)
                ctx.fill(Path(CGRect(x: 0, y: h * 0.42, width: w, height: h * 0.04)), with: .color(.init(white: 0.93)))
                for i in 0..<9 { ctx.fill(Path(CGRect(x: w * (0.18 + Double(i) * 0.08), y: h * 0.46, width: 3, height: h * 0.26)), with: .color(.init(white: 0.9))) }
                ctx.fill(Path(CGRect(x: 0, y: h * 0.3, width: w, height: h * 0.3)), with: .color(.white.opacity(0.25)))
            case "cliff-sunset":
                sky(&ctx, rect, [.init(red: 0.35, green: 0.2, blue: 0.45), .init(red: 0.98, green: 0.5, blue: 0.3), .init(red: 1, green: 0.8, blue: 0.45)])
                sun(&ctx, CGPoint(x: w * 0.6, y: h * 0.66), r: h * 0.13, .init(red: 1, green: 0.9, blue: 0.6))
                ctx.fill(Path(CGRect(x: 0, y: h * 0.68, width: w, height: h * 0.32)), with: .color(.init(red: 0.22, green: 0.22, blue: 0.4)))
                var cliff = Path()
                cliff.move(to: CGPoint(x: 0, y: h * 0.4)); cliff.addLine(to: CGPoint(x: w * 0.22, y: h * 0.45))
                cliff.addLine(to: CGPoint(x: w * 0.32, y: h * 0.7)); cliff.addLine(to: CGPoint(x: w * 0.36, y: h)); cliff.addLine(to: CGPoint(x: 0, y: h)); cliff.closeSubpath()
                ctx.fill(cliff, with: .color(.init(red: 0.1, green: 0.08, blue: 0.14)))
            case "aegean-blue":
                sky(&ctx, rect, [.init(red: 0.45, green: 0.72, blue: 0.95), .init(red: 0.85, green: 0.92, blue: 1)])
                ctx.fill(Path(CGRect(x: 0, y: h * 0.55, width: w, height: h * 0.45)), with: .color(.init(red: 0.05, green: 0.3, blue: 0.6)))
                for i in 0..<5 {
                    let x = w * (0.05 + Double(i) * 0.19), y = h * (0.42 + Double(i % 2) * 0.06)
                    ctx.fill(Path(CGRect(x: x, y: y, width: w * 0.16, height: h * 0.2)), with: .color(.white))
                    if i % 2 == 0 {
                        ctx.fill(Path(ellipseIn: CGRect(x: x + w * 0.02, y: y - h * 0.07, width: w * 0.12, height: h * 0.14)), with: .color(.init(red: 0.1, green: 0.35, blue: 0.75)))
                    }
                    ctx.fill(Path(CGRect(x: x + w * 0.06, y: y + h * 0.1, width: w * 0.04, height: h * 0.06)), with: .color(.init(red: 0.1, green: 0.35, blue: 0.75)))
                }
            case "city-lights":
                sky(&ctx, rect, [.init(red: 0.05, green: 0.06, blue: 0.15), .init(red: 0.2, green: 0.12, blue: 0.3)])
                var seed: UInt64 = 7
                for i in 0..<9 {
                    let bw = w * 0.1, bh = h * (0.3 + Double((i * 37) % 40) / 100)
                    let x = Double(i) * w * 0.11
                    ctx.fill(Path(CGRect(x: x, y: h - bh, width: bw, height: bh)), with: .color(.init(white: 0.08)))
                    for wy in stride(from: h - bh + 8, to: h - 6, by: 12) {
                        for wx in stride(from: x + 5, to: x + bw - 5, by: 9) {
                            seed = seed &* 6364136223846793005 &+ 1442695040888963407
                            if seed >> 61 > 3 { ctx.fill(Path(CGRect(x: wx, y: wy, width: 4, height: 5)), with: .color(.yellow.opacity(0.8))) }
                        }
                    }
                }
            case "aurora":
                sky(&ctx, rect, [.init(red: 0.02, green: 0.04, blue: 0.1), .init(red: 0.05, green: 0.12, blue: 0.2)])
                for band in 0..<3 {
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: h * (0.35 + Double(band) * 0.08)))
                    for x in stride(from: 0.0, through: w, by: 8) {
                        p.addLine(to: CGPoint(x: x, y: h * (0.35 + Double(band) * 0.08) + sin(x / 40 + Double(band)) * 18))
                    }
                    ctx.stroke(p, with: .color(.green.opacity(0.45 - Double(band) * 0.1)), lineWidth: 26)
                }
                var hills = Path()
                hills.move(to: CGPoint(x: 0, y: h * 0.8)); hills.addLine(to: CGPoint(x: w * 0.3, y: h * 0.68))
                hills.addLine(to: CGPoint(x: w * 0.55, y: h * 0.78)); hills.addLine(to: CGPoint(x: w * 0.8, y: h * 0.66))
                hills.addLine(to: CGPoint(x: w, y: h * 0.76)); hills.addLine(to: CGPoint(x: w, y: h)); hills.addLine(to: CGPoint(x: 0, y: h)); hills.closeSubpath()
                ctx.fill(hills, with: .color(.black))
            default:
                sky(&ctx, rect, [.init(red: 0.3, green: 0.45, blue: 0.7), .init(red: 0.9, green: 0.75, blue: 0.6)])
                sun(&ctx, CGPoint(x: w * 0.7, y: h * 0.4), r: h * 0.1, .white)
                var m = Path()
                m.move(to: CGPoint(x: 0, y: h)); m.addLine(to: CGPoint(x: w * 0.35, y: h * 0.5)); m.addLine(to: CGPoint(x: w * 0.6, y: h * 0.8))
                m.addLine(to: CGPoint(x: w * 0.8, y: h * 0.6)); m.addLine(to: CGPoint(x: w, y: h)); m.closeSubpath()
                ctx.fill(m, with: .color(.init(red: 0.15, green: 0.2, blue: 0.3)))
            }
        }
        .accessibilityLabel("Sample illustration")
    }

    private func sky(_ ctx: inout GraphicsContext, _ rect: CGRect, _ colors: [Color]) {
        ctx.fill(Path(rect), with: .linearGradient(Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: 0, y: rect.height)))
    }

    private func sun(_ ctx: inout GraphicsContext, _ c: CGPoint, r: CGFloat, _ color: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 2, y: c.y - r * 2, width: r * 4, height: r * 4)), with: .color(color.opacity(0.2)))
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(color))
    }
}

/// Renders a media asset: sample artwork or an imported photo.
struct MediaImageView: View {
    let asset: MediaAsset

    var body: some View {
        switch asset.kind {
        case .artwork:
            SampleArtwork(key: asset.artworkKey ?? "")
        case .photo:
            if let data = asset.imageData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
                    .accessibilityLabel(asset.caption.isEmpty ? "Photo" : asset.caption)
            } else {
                Color(.tertiarySystemFill).overlay(Image(systemName: "photo").foregroundStyle(.secondary))
            }
        }
    }
}
