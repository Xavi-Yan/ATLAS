// Generates ATLAS/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png (1024×1024).
// Usage (from the repository root):  swift Tools/make_app_icon.swift
import AppKit
import CoreGraphics

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let s = CGFloat(size)

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r / 255, g / 255, b / 255, a])!
}

let ink = rgb(38, 49, 43), brick = rgb(166, 61, 43)

// Parchment background.
ctx.setFillColor(rgb(247, 241, 227))
ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))

// Globe: sea, a grid in thin ink lines, and a double rule around it like a printed map.
let center = CGPoint(x: s * 0.5, y: s * 0.47)
let r = s * 0.335
let globe = CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)
ctx.setFillColor(rgb(201, 216, 211))
ctx.fillEllipse(in: globe)
ctx.saveGState()
ctx.addEllipse(in: globe)
ctx.clip()
ctx.setStrokeColor(rgb(38, 49, 43, 0.42))
ctx.setLineWidth(s * 0.0065)
for i in 1...3 {   // meridians
    let w = r * CGFloat(i) / 3.2
    ctx.strokeEllipse(in: CGRect(x: center.x - w, y: center.y - r, width: 2 * w, height: 2 * r))
}
for lat in [-0.55, 0.0, 0.55] as [CGFloat] {   // parallels
    let y = center.y + r * lat
    let half = r * sqrt(1 - lat * lat)
    ctx.move(to: CGPoint(x: center.x - half, y: y)); ctx.addLine(to: CGPoint(x: center.x + half, y: y))
}
ctx.strokePath()
ctx.restoreGState()
ctx.setStrokeColor(ink)
ctx.setLineWidth(s * 0.016)
ctx.strokeEllipse(in: globe)
ctx.setLineWidth(s * 0.005)
ctx.strokeEllipse(in: globe.insetBy(dx: -s * 0.024, dy: -s * 0.024))

// A route over the globe, inked in brick red with a parchment edge so the grid doesn't touch it.
let start = CGPoint(x: s * 0.2, y: s * 0.37)
let end = CGPoint(x: s * 0.8, y: s * 0.5)
let control = CGPoint(x: s * 0.52, y: s * 0.98)
ctx.setLineCap(.round)
for (color, width) in [(rgb(247, 241, 227), 0.062), (brick, 0.034)] as [(CGColor, CGFloat)] {
    ctx.setStrokeColor(color)
    ctx.setLineWidth(s * width)
    ctx.move(to: start); ctx.addQuadCurve(to: end, control: control)
    ctx.strokePath()
}

// Endpoints.
for p in [start, end] {
    for (color, radius) in [(rgb(247, 241, 227), 0.058), (brick, 0.044), (rgb(247, 241, 227), 0.02)] as [(CGColor, CGFloat)] {
        let q = s * radius
        ctx.setFillColor(color)
        ctx.fillEllipse(in: CGRect(x: p.x - q, y: p.y - q, width: 2 * q, height: 2 * q))
    }
}

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
let png = rep.representation(using: .png, properties: [:])!
let out = URL(fileURLWithPath: "ATLAS/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
try png.write(to: out)
print("Wrote \(out.path) (\(png.count / 1024) KB)")
