// Hera promo kit: draws every promo graphic from the real app screenshots in promo/screens.
//
//   swift promo/make-promo.swift          (run from the repo root, or from promo/)
//
// Output goes to promo/appstore, promo/social and promo/web. Everything is drawn with AppKit and
// Core Graphics, so it needs nothing but macOS and the Swift toolchain. PNGs are written without
// an alpha channel (App Store Connect rejects screenshots with transparency).

import AppKit
import Foundation

// MARK: - Paths

let fm = FileManager.default
let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
let promo: URL = {
    if fm.fileExists(atPath: cwd.appendingPathComponent("promo/screens").path) { return cwd.appendingPathComponent("promo") }
    if fm.fileExists(atPath: cwd.appendingPathComponent("screens").path) { return cwd }
    fatalError("Run from the repo root or from promo/")
}()
let repo = promo.deletingLastPathComponent()
let screens = promo.appendingPathComponent("screens")
let iconURL = repo.appendingPathComponent("app/CyberCompanion/Assets.xcassets/AppIcon.appiconset/icon-1024.png")

func image(_ name: String) -> NSImage {
    let url = name.hasPrefix("/") ? URL(fileURLWithPath: name) : screens.appendingPathComponent(name)
    guard let img = NSImage(contentsOf: url) else { fatalError("Missing \(url.path)") }
    // Use pixel size as the image size so drawing math is in pixels.
    if let rep = img.representations.first { img.size = NSSize(width: rep.pixelsWide, height: rep.pixelsHigh) }
    return img
}

// MARK: - Brand

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

enum Brand {
    static let coral = NSColor(hex: 0xFF6F61)
    static let peach = NSColor(hex: 0xFF9E6D)
    static let gold = NSColor(hex: 0xFFC857)
    static let teal = NSColor(hex: 0x2EC4B6)
    static let cream = NSColor(hex: 0xFFF8F1)
    static let dark = NSColor(hex: 0x1E1416)
    static let ink = NSColor(hex: 0x2B1A17)
    /// Secondary text on light backgrounds (contrast about 8:1 on cream).
    static let inkSoft = NSColor(hex: 0x5A4440)
    /// Coral dark enough for small text on cream (about 4.6:1).
    static let coralDeep = NSColor(hex: 0xC94435)
    static let bezel = NSColor(hex: 0x17100F)
}

func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    if let d = base.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: d, size: size) { return f }
    return base
}

// MARK: - Canvas

final class Canvas {
    let w: CGFloat, h: CGFloat
    let cg: CGContext
    var bounds: CGRect { CGRect(x: 0, y: 0, width: w, height: h) }

    init(_ w: Int, _ h: Int) {
        self.w = CGFloat(w); self.h = CGFloat(h)
        cg = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        cg.interpolationQuality = .high
        // Top-left origin, y down, like a screen.
        cg.translateBy(x: 0, y: CGFloat(h)); cg.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    }

    func save(_ rel: String) {
        let url = promo.appendingPathComponent(rel)
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let img = cg.makeImage()!
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
        print("wrote", rel, "\(Int(w))x\(Int(h))")
    }
}

func withState(_ body: () -> Void) {
    NSGraphicsContext.current!.saveGraphicsState(); body(); NSGraphicsContext.current!.restoreGraphicsState()
}

// MARK: - Backgrounds

enum Background { case cream, sunrise, dark, peachy }

func paint(_ bg: Background, _ c: Canvas) {
    let r = c.bounds
    let big = max(c.w, c.h)
    func blob(_ color: NSColor, _ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ a: CGFloat) {
        NSGradient(colors: [color.withAlphaComponent(a), color.withAlphaComponent(0)])!
            .draw(fromCenter: NSPoint(x: x, y: y), radius: 0, toCenter: NSPoint(x: x, y: y), radius: radius, options: [])
    }
    switch bg {
    case .cream:
        Brand.cream.setFill(); r.fill()
        blob(Brand.peach, c.w * 0.05, c.h * 0.08, big * 0.55, 0.30)
        blob(Brand.gold, c.w * 0.95, c.h * 0.55, big * 0.50, 0.24)
        blob(Brand.coral, c.w * 0.15, c.h * 0.98, big * 0.45, 0.18)
        blob(Brand.teal, c.w * 1.0, c.h * 0.05, big * 0.30, 0.07)
    case .peachy:
        Brand.cream.setFill(); r.fill()
        blob(Brand.coral, c.w * 0.9, c.h * 0.1, big * 0.6, 0.28)
        blob(Brand.gold, c.w * 0.1, c.h * 0.6, big * 0.55, 0.32)
        blob(Brand.peach, c.w * 0.7, c.h * 1.0, big * 0.5, 0.30)
    case .sunrise:
        // Coral → peach → gold, top-left to bottom-right, with a soft light bloom.
        let g = NSGradient(colors: [Brand.coral, Brand.peach, Brand.gold], atLocations: [0, 0.52, 1], colorSpace: .sRGB)!
        g.draw(in: r, angle: c.h > c.w ? 65 : 30)
        blob(.white, c.w * 0.5, c.h * 0.35, big * 0.45, 0.22)
        blob(Brand.cream, c.w * 0.85, c.h * 0.9, big * 0.35, 0.18)
    case .dark:
        Brand.dark.setFill(); r.fill()
        blob(Brand.coral, c.w * 0.15, c.h * 0.1, big * 0.55, 0.30)
        blob(Brand.gold, c.w * 0.95, c.h * 0.75, big * 0.45, 0.16)
        blob(Brand.teal, c.w * 0.0, c.h * 1.0, big * 0.35, 0.10)
    }
}

// MARK: - Text

struct TextStyle {
    var size: CGFloat
    var minSize: CGFloat
    var weight: NSFont.Weight
    var color: NSColor
    var align: NSTextAlignment = .left
    var tracking: CGFloat = 0
    var lineHeight: CGFloat = 1.04
}

func attributed(_ s: String, _ st: TextStyle, size: CGFloat) -> NSAttributedString {
    let p = NSMutableParagraphStyle()
    p.alignment = st.align
    p.lineBreakMode = .byWordWrapping
    p.lineHeightMultiple = st.lineHeight
    return NSAttributedString(string: s, attributes: [
        .font: rounded(size, st.weight), .foregroundColor: st.color, .paragraphStyle: p, .kern: st.tracking * size,
    ])
}

func measure(_ a: NSAttributedString, width: CGFloat) -> CGSize {
    let r = a.boundingRect(with: CGSize(width: width, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading])
    return CGSize(width: ceil(r.width), height: ceil(r.height))
}

/// Draws text in a box, shrinking it until it fits the box and no word has to break. Returns the
/// height used. Crashes loudly if even the smallest size doesn't fit, so nothing is ever cut off.
@discardableResult
func text(_ s: String, _ st: TextStyle, x: CGFloat, y: CGFloat, width: CGFloat, maxHeight: CGFloat, label: String = "") -> CGFloat {
    var size = st.size
    while true {
        let a = attributed(s, st, size: size)
        let m = measure(a, width: width)
        let longestWord = s.split(whereSeparator: { $0 == " " || $0 == "\n" })
            .map { measure(attributed(String($0), st, size: size), width: 100_000).width }.max() ?? 0
        if (m.height <= maxHeight && longestWord <= width) || size <= st.minSize {
            if m.height > maxHeight || longestWord > width {
                fatalError("Text doesn't fit (\(label)): \"\(s.prefix(40))\" needs \(m) in \(width)x\(maxHeight)")
            }
            a.draw(with: CGRect(x: x, y: y, width: width, height: m.height + 4), options: [.usesLineFragmentOrigin, .usesFontLeading])
            return m.height
        }
        size -= 2
    }
}

/// A rounded pill with a label, centered at (cx, y). Returns its rect.
@discardableResult
func pill(_ s: String, cx: CGFloat = 0, left: CGFloat? = nil, y: CGFloat, size: CGFloat, fill: NSColor, color: NSColor, stroke: NSColor? = nil, shadow: Bool = true) -> CGRect {
    let st = TextStyle(size: size, minSize: size, weight: .bold, color: color, align: .center)
    let a = attributed(s, st, size: size)
    let m = measure(a, width: 5000)
    let padX = size * 1.1, padY = size * 0.55
    let pw = m.width + padX * 2
    let r = CGRect(x: left ?? (cx - pw / 2), y: y, width: pw, height: m.height + padY * 2)
    withState {
        if shadow {
            let sh = NSShadow(); sh.shadowColor = Brand.ink.withAlphaComponent(0.22); sh.shadowBlurRadius = size * 0.8
            sh.shadowOffset = NSSize(width: 0, height: -size * 0.25); sh.set()
        }
        fill.setFill(); NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
    }
    if let stroke {
        stroke.setStroke()
        let p = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: r.height / 2, yRadius: r.height / 2); p.lineWidth = 2; p.stroke()
    }
    a.draw(with: CGRect(x: r.minX + padX, y: r.minY + padY, width: m.width + 2, height: m.height + 2), options: [.usesLineFragmentOrigin, .usesFontLeading])
    return r
}

/// Small spaced capitals above a headline ("LAUNCH KIT").
@discardableResult
func eyebrow(_ s: String, x: CGFloat, y: CGFloat, width: CGFloat, size: CGFloat, color: NSColor, align: NSTextAlignment = .left) -> CGFloat {
    text(s.uppercased(), TextStyle(size: size, minSize: size * 0.7, weight: .heavy, color: color, align: align, tracking: 0.12),
         x: x, y: y, width: width, maxHeight: size * 1.6, label: "eyebrow")
}


// MARK: - TikTok line

let tiktokHandle = "@nathanjohnson014"

/// "♪ Follow on TikTok @nathanjohnson014": a music-note symbol and the handle, on one line.
/// `x` is the left edge, or the center when `centered`. Returns the line's rect.
@discardableResult
func tiktokLine(x: CGFloat, y: CGFloat, size: CGFloat, color: NSColor, centered: Bool = false, compact: Bool = false) -> CGRect {
    let label = (compact ? "TikTok " : "Follow on TikTok ") + tiktokHandle
    let a = NSMutableAttributedString(string: label, attributes: [.font: rounded(size, .semibold), .foregroundColor: color])
    a.addAttribute(.font, value: rounded(size, .heavy), range: NSRange(location: label.count - tiktokHandle.count, length: tiktokHandle.count))
    let m = a.size()
    let glyph = size * 1.05, gap = size * 0.4
    let total = glyph + gap + m.width
    let left = centered ? x - total / 2 : x
    if let sym = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?
        .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size * 0.95, weight: .bold).applying(.init(paletteColors: [color]))) {
        let s = sym.size
        let scale = glyph / max(s.width, s.height)
        let gr = CGRect(x: left + (glyph - s.width * scale) / 2, y: y + (m.height - s.height * scale) / 2, width: s.width * scale, height: s.height * scale)
        sym.draw(in: gr, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
    a.draw(with: CGRect(x: left + glyph + gap, y: y, width: m.width + 4, height: m.height + 4), options: [.usesLineFragmentOrigin, .usesFontLeading])
    return CGRect(x: left, y: y, width: total, height: m.height)
}

// MARK: - App icon

let icon = image(iconURL.path)

func drawIcon(x: CGFloat, y: CGFloat, size: CGFloat, shadow: Bool = true) {
    let r = CGRect(x: x, y: y, width: size, height: size)
    let path = NSBezierPath(roundedRect: r, xRadius: size * 0.2237, yRadius: size * 0.2237)
    withState {
        if shadow {
            let sh = NSShadow(); sh.shadowColor = NSColor(hex: 0x8A3A2E, alpha: 0.35); sh.shadowBlurRadius = size * 0.18
            sh.shadowOffset = NSSize(width: 0, height: -size * 0.06); sh.set()
            Brand.coral.setFill(); path.fill()
        }
    }
    withState { path.addClip(); icon.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high]) }
}

/// Icon plus the word "Hera" side by side. Returns the total width.
@discardableResult
func lockup(x: CGFloat, y: CGFloat, iconSize: CGFloat, color: NSColor) -> CGFloat {
    drawIcon(x: x, y: y, size: iconSize)
    let st = TextStyle(size: iconSize * 0.62, minSize: 10, weight: .bold, color: color)
    let a = attributed("Hera", st, size: st.size)
    let m = measure(a, width: 5000)
    a.draw(with: CGRect(x: x + iconSize * 1.25, y: y + (iconSize - m.height) / 2 - iconSize * 0.02, width: m.width + 4, height: m.height + 4),
           options: [.usesLineFragmentOrigin, .usesFontLeading])
    return iconSize * 1.25 + m.width
}

// MARK: - Devices

/// The phone's outer rect for a given screen width (bezel included).
func phoneOuter(screenWidth sw: CGFloat, aspect: CGFloat) -> CGSize {
    let b = sw * 0.035
    return CGSize(width: sw + b * 2, height: sw / aspect + b * 2)
}

/// Draws an iPhone: a dark rounded body with the screenshot inside. `x, y` is the outer top-left.
/// Returns the outer rect.
@discardableResult
func phone(_ shot: NSImage, x: CGFloat, y: CGFloat, width outerW: CGFloat, shadow: Bool = true, rotate: CGFloat = 0) -> CGRect {
    let aspect = shot.size.width / shot.size.height
    let b = outerW / (1 + 0.07) * 0.035
    let sw = outerW - b * 2
    let sh = sw / aspect
    let outer = CGRect(x: x, y: y, width: outerW, height: sh + b * 2)
    let screen = outer.insetBy(dx: b, dy: b)
    let screenRadius = sw * 0.13
    let outerRadius = screenRadius + b
    withState {
        if rotate != 0 {
            let t = NSAffineTransform()
            t.translateX(by: outer.midX, yBy: outer.midY); t.rotate(byDegrees: rotate); t.translateX(by: -outer.midX, yBy: -outer.midY)
            t.concat()
        }
        withState {
            if shadow {
                let s = NSShadow(); s.shadowColor = NSColor(hex: 0x4A1F16, alpha: 0.38); s.shadowBlurRadius = outerW * 0.09
                s.shadowOffset = NSSize(width: 0, height: -outerW * 0.04); s.set()
            }
            Brand.bezel.setFill(); NSBezierPath(roundedRect: outer, xRadius: outerRadius, yRadius: outerRadius).fill()
        }
        // A thin lighter rim so the body reads on dark backgrounds too.
        NSColor(white: 1, alpha: 0.16).setStroke()
        let rim = NSBezierPath(roundedRect: outer.insetBy(dx: b * 0.18, dy: b * 0.18), xRadius: outerRadius - b * 0.18, yRadius: outerRadius - b * 0.18)
        rim.lineWidth = max(1.5, b * 0.12); rim.stroke()
        withState {
            NSBezierPath(roundedRect: screen, xRadius: screenRadius, yRadius: screenRadius).addClip()
            shot.draw(in: screen, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
        }
    }
    return outer
}

func phoneHeight(_ shot: NSImage, width outerW: CGFloat) -> CGFloat {
    let b = outerW / 1.07 * 0.035
    return (outerW - b * 2) / (shot.size.width / shot.size.height) + b * 2
}

/// iPad and Mac renders already have their own rounded outline: draw them with a shadow and a
/// thin bezel that follows their shape.
@discardableResult
func tablet(_ shot: NSImage, x: CGFloat, y: CGFloat, width: CGFloat) -> CGRect {
    let h = width * shot.size.height / shot.size.width
    let b = width * 0.022
    let screen = CGRect(x: x + b, y: y + b, width: width - b * 2, height: h - b * 2 * (width - b * 2) / width)
    let outer = CGRect(x: x, y: y, width: width, height: screen.height + b * 2)
    let r = screen.width * 0.035
    withState {
        let s = NSShadow(); s.shadowColor = NSColor(hex: 0x4A1F16, alpha: 0.35); s.shadowBlurRadius = width * 0.06
        s.shadowOffset = NSSize(width: 0, height: -width * 0.025); s.set()
        Brand.bezel.setFill(); NSBezierPath(roundedRect: outer, xRadius: r + b, yRadius: r + b).fill()
    }
    withState {
        NSBezierPath(roundedRect: screen, xRadius: r, yRadius: r).addClip()
        NSColor.white.setFill(); screen.fill()
        shot.draw(in: screen, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
    }
    return outer
}

@discardableResult
func macWindow(_ shot: NSImage, x: CGFloat, y: CGFloat, width: CGFloat) -> CGRect {
    let h = width * shot.size.height / shot.size.width
    let r = CGRect(x: x, y: y, width: width, height: h)
    withState {
        let s = NSShadow(); s.shadowColor = NSColor(hex: 0x2A0F0A, alpha: 0.45); s.shadowBlurRadius = width * 0.05
        s.shadowOffset = NSSize(width: 0, height: -width * 0.02); s.set()
        shot.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
    }
    return r
}

// MARK: - Screens

let shotCreate = image("sim-create.png")
let shotTyped = image("sim-create-typed.png")
let shotResult1 = image("sim-result-1.png")
let shotSchedule = image("sim-result-2.png")
let shotPoster = image("sim-result-poster.png")
let shotPosterStory = image("sim-result-poster-story.png")
let shotPosterElegant = image("sim-result-poster-elegant.png")
let shotEmail = image("sim-result-3.png")
let shotShare = image("sim-result-4.png")
let shotReview = image("sim-review.png")
let shotReviewPost = image("sim-review-post.png")
let shotDarkCreate = image("sim-dark-create.png")
let shotDarkPoster = image("sim-dark-result-poster.png")
let shotIPad = image("ipad-root.png")

/// The Mac preview's title bar says "Xcode Previews" (the preview host): replace it with "Hera".
let shotMac: NSImage = {
    let src = image("mac-root.png")
    let w = Int(src.size.width), h = Int(src.size.height)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    ctx.cgContext.translateBy(x: 0, y: CGFloat(h)); ctx.cgContext.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx.cgContext, flipped: true)
    src.draw(in: CGRect(x: 0, y: 0, width: w, height: h), from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
    // Cover the title: each row of the title bar is blended from the pixel left of the title to
    // the pixel right of it, so the patch matches the bar's own gradient.
    NSGraphicsContext.current?.flushGraphics()
    let x0 = Int(Double(w) * 0.255), x1 = Int(Double(w) * 0.56)
    let y0 = Int(Double(h) * 0.012), y1 = Int(Double(h) * 0.074)
    if let data = rep.bitmapData {
        let bpr = rep.bytesPerRow
        for yy in y0..<y1 {
            let row = data + yy * bpr
            for ch in 0..<4 {
                let l = Double(row[x0 * 4 + ch]), r = Double(row[x1 * 4 + ch])
                for xx in (x0 + 1)..<x1 {
                    let t = Double(xx - x0) / Double(x1 - x0)
                    row[xx * 4 + ch] = UInt8(max(0, min(255, (l + (r - l) * t).rounded())))
                }
            }
        }
    }
    let a = NSAttributedString(string: "Hera", attributes: [.font: NSFont.systemFont(ofSize: CGFloat(w) * 0.0235, weight: .bold), .foregroundColor: NSColor.white])
    let m = a.size()
    a.draw(at: NSPoint(x: CGFloat(w) * 0.263, y: CGFloat(h) * 0.043 - m.height / 2))
    NSGraphicsContext.restoreGraphicsState()
    let out = NSImage(size: NSSize(width: w, height: h)); out.addRepresentation(rep)
    return out
}()

// MARK: - App Store screenshots (1290 × 2796)

struct StoreSlide {
    let file: String
    let bg: Background
    let eyebrow: String
    let headline: String
    let sub: String
    let shot: NSImage
}

let storeSlides: [StoreSlide] = [
    StoreSlide(file: "01-just-talk", bg: .sunrise, eyebrow: "Your marketing assistant",
               headline: "Just talk.\nHera does the rest.",
               sub: "Say what you need or type it. Hera writes the posts, designs the poster and plans the day.",
               shot: shotCreate),
    StoreSlide(file: "02-posters", bg: .cream, eyebrow: "Studio",
               headline: "Posters and posts in every size",
               sub: "Instagram, Stories, a banner or a printable flyer, in your brand's colors.",
               shot: shotPoster),
    StoreSlide(file: "03-approve", bg: .dark, eyebrow: "You're in charge",
               headline: "Nothing goes out until you approve it",
               sub: "See exactly what will be posted, sent or listed. Approve it, or decline it.",
               shot: shotReviewPost),
    StoreSlide(file: "04-launch-kit", bg: .peachy, eyebrow: "Launch Kit",
               headline: "One request.\nA whole launch.",
               sub: "Posts, a poster, an email and your calendar, ready together for an event or a sale.",
               shot: shotResult1),
    StoreSlide(file: "05-email", bg: .cream, eyebrow: "Emails and invites",
               headline: "The email's written. You press Send.",
               sub: "Hera drafts it in your voice and attaches the calendar invite.",
               shot: shotEmail),
]

func storeSlide(_ s: StoreSlide) {
    let c = Canvas(1290, 2796)
    paint(s.bg, c)
    let dark = s.bg == .dark
    let m: CGFloat = 96
    let tw = c.w - m * 2
    var y: CGFloat = 170
    y += eyebrow(s.eyebrow, x: m, y: y, width: tw, size: 40, color: dark ? Brand.gold : (s.bg == .sunrise ? Brand.ink : Brand.coralDeep), align: .center) + 26
    y += text(s.headline, TextStyle(size: 118, minSize: 84, weight: .heavy, color: dark ? Brand.cream : Brand.ink, align: .center, lineHeight: 1.0),
              x: m, y: y, width: tw, maxHeight: 300, label: s.file) + 30
    y += text(s.sub, TextStyle(size: 50, minSize: 40, weight: .medium, color: dark ? NSColor(hex: 0xF1E4DE) : Brand.inkSoft, align: .center, lineHeight: 1.12),
              x: m + 30, y: y, width: tw - 60, maxHeight: 190, label: s.file + " sub")
    // The phone fills the rest, bleeding off the bottom edge so the screen can be big and legible.
    let top = y + 90
    let pw: CGFloat = 1000
    phone(s.shot, x: (c.w - pw) / 2, y: top, width: pw)
    c.save("appstore/iphone-6.9/\(s.file).png")
}

func storeDevicesSlide() {
    let c = Canvas(1290, 2796)
    paint(.sunrise, c)
    let m: CGFloat = 96, tw = c.w - m * 2
    var y: CGFloat = 170
    y += eyebrow("iPhone · iPad · Mac", x: m, y: y, width: tw, size: 40, color: Brand.ink, align: .center) + 26
    y += text("Wherever you work", TextStyle(size: 118, minSize: 84, weight: .heavy, color: Brand.ink, align: .center, lineHeight: 1.0),
              x: m, y: y, width: tw, maxHeight: 300, label: "devices") + 30
    y += text("One Hera on your phone, your iPad and your Mac. Or just say \u{201C}Siri, talk to Hera.\u{201D}",
              TextStyle(size: 50, minSize: 40, weight: .medium, color: Brand.ink.withAlphaComponent(0.85), align: .center, lineHeight: 1.12),
              x: m + 30, y: y, width: tw - 60, maxHeight: 190, label: "devices sub")
    // Mac window at the back, iPad in front of it, iPhone at the front.
    let macW: CGFloat = 1180
    macWindow(shotMac, x: (c.w - macW) / 2 + 40, y: y + 110, width: macW)
    let padW: CGFloat = 1000
    tablet(shotIPad, x: -70, y: y + 110 + 860, width: padW)
    let pw: CGFloat = 470
    phone(shotCreate, x: c.w - pw - 40, y: y + 110 + 1000, width: pw)
    c.save("appstore/iphone-6.9/06-everywhere.png")
}

// MARK: - Social

/// Instagram post 1: the hero.
func instaHero() {
    let c = Canvas(1080, 1080)
    paint(.sunrise, c)
    let m: CGFloat = 72
    lockup(x: m, y: m, iconSize: 84, color: Brand.ink)
    let tw: CGFloat = 520
    var y: CGFloat = 260
    y += text("Just talk.\nHera does the rest.", TextStyle(size: 84, minSize: 60, weight: .heavy, color: Brand.ink, lineHeight: 1.0),
              x: m, y: y, width: tw, maxHeight: 360, label: "ig1") + 28
    y += text("Posts, posters, emails and plans for your business. Nothing goes out until you approve it.",
              TextStyle(size: 34, minSize: 28, weight: .medium, color: Brand.ink.withAlphaComponent(0.86), lineHeight: 1.12),
              x: m, y: y, width: tw - 20, maxHeight: 230, label: "ig1 sub")
    let cta1 = pill("Join the beta", left: m, y: c.h - m - 84, size: 34, fill: Brand.ink, color: Brand.cream)
    tiktokLine(x: m, y: cta1.minY - 62, size: 27, color: Brand.ink)
    phone(shotCreate, x: 640, y: 150, width: 390)
    c.save("social/instagram-post-1-hero.png")
}

/// Instagram post 2: the promise.
func instaApprove() {
    let c = Canvas(1080, 1080)
    paint(.dark, c)
    let m: CGFloat = 72
    lockup(x: m, y: m, iconSize: 76, color: Brand.cream)
    var y: CGFloat = 250
    y += text("Nothing goes out until you approve it.", TextStyle(size: 78, minSize: 56, weight: .heavy, color: Brand.cream, lineHeight: 1.0),
              x: m, y: y, width: 540, maxHeight: 400, label: "ig2") + 28
    text("Hera writes and designs. You see exactly what will be posted, then you decide.",
         TextStyle(size: 33, minSize: 26, weight: .medium, color: NSColor(hex: 0xF1E4DE), lineHeight: 1.14),
         x: m, y: y, width: 500, maxHeight: 220, label: "ig2 sub")
    tiktokLine(x: m, y: c.h - m - 40, size: 27, color: Brand.cream)
    phone(shotReviewPost, x: 650, y: 130, width: 380)
    c.save("social/instagram-post-2-approve.png")
}

/// Instagram post 3: Launch Kit, two phones.
func instaLaunch() {
    let c = Canvas(1080, 1080)
    paint(.cream, c)
    let m: CGFloat = 72
    var y: CGFloat = 76
    y += eyebrow("Launch Kit", x: m, y: y, width: c.w - m * 2, size: 26, color: Brand.coralDeep, align: .center) + 12
    y += text("One request.\nA whole launch.", TextStyle(size: 68, minSize: 50, weight: .heavy, color: Brand.ink, align: .center, lineHeight: 1.0),
              x: m, y: y, width: c.w - m * 2, maxHeight: 170, label: "ig3") + 14
    y += text("A poster, posts, an email and your calendar, all ready together.",
              TextStyle(size: 31, minSize: 26, weight: .medium, color: Brand.inkSoft, align: .center),
              x: m + 40, y: y, width: c.w - m * 2 - 80, maxHeight: 90, label: "ig3 sub") + 16
    y += tiktokLine(x: c.w / 2, y: y, size: 25, color: Brand.ink, centered: true).height
    let pw: CGFloat = 360
    phone(shotPoster, x: c.w / 2 - pw - 24, y: y + 60, width: pw, rotate: 3)
    phone(shotResult1, x: c.w / 2 + 24, y: y + 100, width: pw, rotate: -3)
    c.save("social/instagram-post-3-launch-kit.png")
}

/// Story 1: hero with the call to action.
func story1() {
    let c = Canvas(1080, 1920)
    paint(.sunrise, c)
    let m: CGFloat = 90
    // Instagram covers roughly the top and bottom 250 px with its own UI: keep text inside.
    let iconSize: CGFloat = 110
    drawIcon(x: (c.w - iconSize) / 2, y: 260, size: iconSize)
    var y: CGFloat = 260 + iconSize + 40
    y += text("Just talk.\nHera does the rest.", TextStyle(size: 96, minSize: 70, weight: .heavy, color: Brand.ink, align: .center, lineHeight: 1.0),
              x: m, y: y, width: c.w - m * 2, maxHeight: 230, label: "story1") + 24
    y += text("Your marketing assistant for posts, posters, emails and plans.",
              TextStyle(size: 40, minSize: 32, weight: .medium, color: Brand.ink.withAlphaComponent(0.86), align: .center, lineHeight: 1.12),
              x: m + 20, y: y, width: c.w - m * 2 - 40, maxHeight: 110, label: "story1 sub")
    let cta = pill("Join the beta", cx: c.w / 2, y: y + 44, size: 44, fill: Brand.ink, color: Brand.cream)
    let tk1 = tiktokLine(x: c.w / 2, y: cta.maxY + 30, size: 32, color: Brand.ink, centered: true)
    let pw: CGFloat = 600
    phone(shotTyped, x: (c.w - pw) / 2, y: tk1.maxY + 60, width: pw)
    c.save("social/story-1-just-talk.png")
}

/// Story 2: posters in every size, dark.
func story2() {
    let c = Canvas(1080, 1920)
    paint(.dark, c)
    let m: CGFloat = 90
    var y: CGFloat = 270
    y += eyebrow("Studio", x: m, y: y, width: c.w - m * 2, size: 34, color: Brand.gold, align: .center) + 16
    y += text("Posters in\nevery size", TextStyle(size: 96, minSize: 70, weight: .heavy, color: Brand.cream, align: .center, lineHeight: 1.0),
              x: m, y: y, width: c.w - m * 2, maxHeight: 230, label: "story2") + 24
    y += text("Square post, Story, banner or printable flyer, in your brand's colors.",
              TextStyle(size: 40, minSize: 32, weight: .medium, color: NSColor(hex: 0xF1E4DE), align: .center, lineHeight: 1.12),
              x: m + 20, y: y, width: c.w - m * 2 - 40, maxHeight: 110, label: "story2 sub")
    let cta = pill("Get early access", cx: c.w / 2, y: y + 44, size: 44, fill: Brand.gold, color: Brand.ink)
    let tk2 = tiktokLine(x: c.w / 2, y: cta.maxY + 30, size: 32, color: Brand.cream, centered: true)
    let pw: CGFloat = 450
    phone(shotPosterStory, x: c.w / 2 - pw + 10, y: tk2.maxY + 70, width: pw, rotate: -3)
    phone(shotPosterElegant, x: c.w / 2 - 10, y: tk2.maxY + 120, width: pw, rotate: 3)
    c.save("social/story-2-posters.png")
}

/// Landscape 1 (X, LinkedIn, Facebook): text left, phone right.
func landscape1() {
    let c = Canvas(1200, 675)
    paint(.cream, c)
    let m: CGFloat = 70
    lockup(x: m, y: 64, iconSize: 64, color: Brand.ink)
    var y: CGFloat = 186
    y += text("Say it. Hera makes it. You approve it.", TextStyle(size: 64, minSize: 46, weight: .heavy, color: Brand.ink, lineHeight: 1.0),
              x: m, y: y, width: 640, maxHeight: 230, label: "land1") + 22
    let subEnd = y + text("Posts, posters, emails and plans for your small business, by voice or by typing. On iPhone, iPad and Mac.",
         TextStyle(size: 27, minSize: 22, weight: .medium, color: Brand.inkSoft, lineHeight: 1.15),
         x: m, y: y, width: 600, maxHeight: 140, label: "land1 sub")
    let cta = pill("Now in beta on TestFlight", left: m, y: c.h - 64 - 58, size: 24, fill: Brand.ink, color: Brand.cream)
    let tk = tiktokLine(x: m, y: cta.minY - 48, size: 22, color: Brand.ink)
    precondition(tk.minY > subEnd + 16, "TikTok line would touch the subline")
    phone(shotPoster, x: 790, y: 50, width: 300, rotate: 0)
    c.save("social/landscape-1-say-it.png")
}

/// Landscape 2: three phones on sunrise.
func landscape2() {
    let c = Canvas(1200, 675)
    paint(.sunrise, c)
    let m: CGFloat = 60
    var y: CGFloat = 46
    y += text("From one sentence to a whole launch", TextStyle(size: 52, minSize: 40, weight: .heavy, color: Brand.ink, align: .center, lineHeight: 1.0),
              x: m, y: y, width: c.w - m * 2, maxHeight: 70, label: "land2") + 8
    y += text("Ask once. Approve what you like. Nothing is posted until you say so.",
              TextStyle(size: 26, minSize: 22, weight: .medium, color: Brand.ink.withAlphaComponent(0.86), align: .center),
              x: m, y: y, width: c.w - m * 2, maxHeight: 40, label: "land2 sub") + 10
    y += tiktokLine(x: c.w / 2, y: y, size: 21, color: Brand.ink, centered: true).height
    let pw: CGFloat = 250, gap: CGFloat = 60
    let total = pw * 3 + gap * 2
    let x0 = (c.w - total) / 2
    phone(shotTyped, x: x0, y: y + 44, width: pw)
    phone(shotPoster, x: x0 + pw + gap, y: y + 24, width: pw)
    phone(shotReviewPost, x: x0 + (pw + gap) * 2, y: y + 44, width: pw)
    c.save("social/landscape-2-one-sentence.png")
}

// MARK: - Web hero (1920 × 1080)

func hero() {
    let c = Canvas(1920, 1080)
    paint(.cream, c)
    let m: CGFloat = 130
    lockup(x: m, y: 150, iconSize: 96, color: Brand.ink)
    var y: CGFloat = 320
    y += text("Say it. Hera makes it.\nYou approve it.", TextStyle(size: 96, minSize: 70, weight: .heavy, color: Brand.ink, lineHeight: 1.0),
              x: m, y: y, width: 800, maxHeight: 220, label: "hero") + 30
    y += text("Your small business's marketing assistant. Posters, posts, emails and plans, by voice or by typing, in your brand's colors.",
              TextStyle(size: 34, minSize: 28, weight: .medium, color: Brand.inkSoft, lineHeight: 1.18),
              x: m, y: y, width: 740, maxHeight: 170, label: "hero sub") + 50
    let p = pill("Join the beta", left: m, y: y, size: 36, fill: Brand.coralDeep, color: .white)
    text("On iPhone, iPad and Mac", TextStyle(size: 28, minSize: 24, weight: .semibold, color: Brand.inkSoft),
         x: p.maxX + 36, y: p.midY - 18, width: 400, maxHeight: 40, label: "hero platforms")
    tiktokLine(x: m, y: p.maxY + 40, size: 28, color: Brand.ink)
    tablet(shotIPad, x: 1000, y: 170, width: 860)
    phone(shotResult1, x: 1010, y: 360, width: 330)
    c.save("web/hero-1920x1080.png")
}

// MARK: - App Store screenshots for iPad (13", 2752 × 2064) and Mac (2880 × 1800)

/// One landscape slide: headline and line above, the device render below at close to its own size.
func wideStoreSlide(width: Int, height: Int, file: String, eyebrowText: String, headline: String, sub: String, draw: (Canvas, CGFloat) -> Void) {
    let c = Canvas(width, height)
    paint(.sunrise, c)
    let m: CGFloat = 160, tw = c.w - m * 2
    var y: CGFloat = 110
    y += eyebrow(eyebrowText, x: m, y: y, width: tw, size: 40, color: Brand.ink, align: .center) + 22
    y += text(headline, TextStyle(size: 112, minSize: 80, weight: .heavy, color: Brand.ink, align: .center, lineHeight: 1.0),
              x: m, y: y, width: tw, maxHeight: 140, label: file) + 22
    y += text(sub, TextStyle(size: 46, minSize: 36, weight: .medium, color: Brand.ink.withAlphaComponent(0.85), align: .center, lineHeight: 1.12),
              x: m + 120, y: y, width: tw - 240, maxHeight: 120, label: file + " sub")
    draw(c, y + 70)
    c.save(file)
}

func storeIPadSlide() {
    wideStoreSlide(width: 2752, height: 2064, file: "appstore/ipad-13/01-just-talk.png", eyebrowText: "Your marketing assistant",
                   headline: "Just talk. Hera does the rest.",
                   sub: "Posters, posts, emails and your schedule. Nothing goes out until you approve it.") { c, top in
        // The render bleeds off the bottom edge, as on the iPhone slides.
        let w: CGFloat = 2000
        tablet(shotIPad, x: (c.w - w) / 2, y: top, width: w)
    }
}

func storeMacSlide() {
    wideStoreSlide(width: 2880, height: 1800, file: "appstore/mac/01-just-talk.png", eyebrowText: "Hera for Mac",
                   headline: "Just talk. Hera does the rest.",
                   sub: "Posters, posts, emails and your schedule. Nothing goes out until you approve it.") { c, top in
        let w: CGFloat = 1500
        macWindow(shotMac, x: (c.w - w) / 2, y: top, width: w)
    }
}

// MARK: - Run

for s in storeSlides { storeSlide(s) }
storeDevicesSlide()
storeIPadSlide(); storeMacSlide()
instaHero(); instaApprove(); instaLaunch()
story1(); story2()
landscape1(); landscape2()
hero()
print("done")
