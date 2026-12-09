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

// Night-sky background.
let bg = CGGradient(colorsSpace: space, colors: [rgb(14, 20, 38), rgb(28, 36, 78)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])

// Globe.
let center = CGPoint(x: s * 0.5, y: s * 0.46)
let r = s * 0.34
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
ctx.clip()
let sea = CGGradient(colorsSpace: space, colors: [rgb(36, 52, 110), rgb(22, 30, 64)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(sea, startCenter: CGPoint(x: center.x - r * 0.35, y: center.y + r * 0.4), startRadius: 0,
                       endCenter: center, endRadius: r, options: [.drawsAfterEndLocation])
ctx.setStrokeColor(rgb(255, 255, 255, 0.16))
ctx.setLineWidth(s * 0.006)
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
ctx.setStrokeColor(rgb(255, 255, 255, 0.35))
ctx.setLineWidth(s * 0.008)
ctx.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))

// Great-circle route arcing over the globe.
let start = CGPoint(x: s * 0.2, y: s * 0.36)
let end = CGPoint(x: s * 0.8, y: s * 0.5)
let control = CGPoint(x: s * 0.52, y: s * 0.98)
ctx.saveGState()
ctx.setLineCap(.round)
ctx.setLineWidth(s * 0.034)
ctx.setShadow(offset: .zero, blur: s * 0.04, color: rgb(60, 150, 255, 0.9))
ctx.move(to: start); ctx.addQuadCurve(to: end, control: control)
ctx.replacePathWithStrokedPath()
ctx.clip()
let route = CGGradient(colorsSpace: space, colors: [rgb(64, 156, 255), rgb(90, 220, 200)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(route, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
ctx.restoreGState()

// Endpoints.
for (p, c) in [(start, rgb(64, 156, 255)), (end, rgb(90, 220, 200))] {
    let outer = s * 0.042, inner = s * 0.024
    ctx.setFillColor(rgb(255, 255, 255))
    ctx.fillEllipse(in: CGRect(x: p.x - outer, y: p.y - outer, width: 2 * outer, height: 2 * outer))
    ctx.setFillColor(c)
    ctx.fillEllipse(in: CGRect(x: p.x - inner, y: p.y - inner, width: 2 * inner, height: 2 * inner))
}

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
let png = rep.representation(using: .png, properties: [:])!
let out = URL(fileURLWithPath: "ATLAS/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
try png.write(to: out)
print("Wrote \(out.path) (\(png.count / 1024) KB)")
