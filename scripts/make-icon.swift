// Draws Hera's app icon: a warm "Sunrise" gradient (coral → peach → golden) with a soft white
// sparkle, then writes every size the AppIcon set lists.
//
//   swift scripts/make-icon.swift            (from the repo root)
//
// The icon is opaque and square; the system rounds the corners. The mark stays inside the
// central 60% so it survives every mask.

import AppKit
import CoreGraphics
import Foundation

let side = 1024
let iconSet = URL(fileURLWithPath: "app/CyberCompanion/Assets.xcassets/AppIcon.appiconset", isDirectory: true)

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// A four-point sparkle whose sides curve gently inward. `fullness` (0…1) sets how plump it is.
func sparkle(center c: CGPoint, vertical rv: CGFloat, horizontal rh: CGFloat, fullness: CGFloat) -> CGPath {
    let tips = [CGPoint(x: c.x, y: c.y + rv), CGPoint(x: c.x + rh, y: c.y),
                CGPoint(x: c.x, y: c.y - rv), CGPoint(x: c.x - rh, y: c.y)]
    let path = CGMutablePath()
    path.move(to: tips[0])
    for i in 0..<4 {
        let a = tips[i], b = tips[(i + 1) % 4]
        // The control point sits between the centre and the corner of the two tips.
        let corner = CGPoint(x: a.x + b.x - c.x, y: a.y + b.y - c.y)
        let control = CGPoint(x: c.x + (corner.x - c.x) * fullness, y: c.y + (corner.y - c.y) * fullness)
        path.addQuadCurve(to: b, control: control)
    }
    path.closeSubpath()
    return path
}

func drawIcon() -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let s = CGFloat(side)

    // Full-bleed diagonal sunrise: coral at the top left, golden at the bottom right.
    let sunrise = CGGradient(colorsSpace: space, colors: [rgb(0xFF6F61), rgb(0xFF9E6D), rgb(0xFFC857)] as CFArray,
                             locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(sunrise, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

    // A gentle glow behind the mark, and a little warmth pooling in the lower left.
    let glow = CGGradient(colorsSpace: space, colors: [rgb(0xFFFFFF, 0.26), rgb(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: s * 0.47, y: s * 0.55), startRadius: 0,
                           endCenter: CGPoint(x: s * 0.47, y: s * 0.55), endRadius: s * 0.46, options: [])
    let ember = CGGradient(colorsSpace: space, colors: [rgb(0xF2545B, 0.35), rgb(0xF2545B, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(ember, startCenter: CGPoint(x: 0, y: 0), startRadius: 0,
                           endCenter: CGPoint(x: 0, y: 0), endRadius: s * 0.6, options: [])

    // The sparkles: white, with rounded points (a round-joined stroke) and a soft warm shadow.
    let main = sparkle(center: CGPoint(x: s * 0.47, y: s * 0.47), vertical: s * 0.24, horizontal: s * 0.215, fullness: 0.2)
    let small = sparkle(center: CGPoint(x: s * 0.69, y: s * 0.69), vertical: s * 0.08, horizontal: s * 0.07, fullness: 0.22)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.014), blur: s * 0.05, color: rgb(0xB8322A, 0.35))
    ctx.setFillColor(rgb(0xFFFFFF))
    ctx.setStrokeColor(rgb(0xFFFFFF))
    ctx.setLineJoin(.round)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    for (path, width) in [(main, s * 0.045), (small, s * 0.022)] {
        ctx.addPath(path); ctx.fillPath()
        ctx.setLineWidth(width)
        ctx.addPath(path); ctx.strokePath()
    }
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) {
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
}

let master = iconSet.appending(path: "icon-1024.png")
writePNG(drawIcon(), to: master)

// Every other size named in Contents.json, scaled down from the master with sips.
struct IconSet: Decodable {
    struct Image: Decodable { let filename: String?; let size: String; let scale: String? }
    let images: [Image]
}
let contents = try! JSONDecoder().decode(IconSet.self, from: Data(contentsOf: iconSet.appending(path: "Contents.json")))
for image in contents.images {
    guard let filename = image.filename, filename != "icon-1024.png" else { continue }
    let points = Double(image.size.split(separator: "x")[0])!
    let scale = Double((image.scale ?? "1x").dropLast()) ?? 1
    let pixels = Int(points * scale)
    let sips = Process()
    sips.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
    sips.arguments = ["-z", "\(pixels)", "\(pixels)", master.path, "--out", iconSet.appending(path: filename).path]
    sips.standardOutput = FileHandle.nullDevice
    try! sips.run()
    sips.waitUntilExit()
    print("\(filename): \(pixels)px")
}
