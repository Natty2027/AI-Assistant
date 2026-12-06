// Hera promo video: turns the real screen recording in promo/video/hera-walkthrough-raw.mp4 into
// a captioned promo, vertical (1080 × 1920, Reels/TikTok/Shorts/Stories) and landscape
// (1920 × 1080, X/LinkedIn/YouTube/website).
//
//   swift promo/make-video.swift            (from the repo root, or from promo/)
//   swift promo/make-video.swift --stills   (also writes a few frames to /tmp to check layout)
//
// The recording has no sound; add music or a voiceover (script in COPY.md) in any editor.

import AppKit
import AVFoundation
import VideoToolbox

let fm = FileManager.default
let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
let promo: URL = fm.fileExists(atPath: cwd.appendingPathComponent("promo/video").path) ? cwd.appendingPathComponent("promo") : cwd
let repo = promo.deletingLastPathComponent()
let rawURL = promo.appendingPathComponent("video/hera-walkthrough-raw.mp4")
let iconURL = repo.appendingPathComponent("app/CyberCompanion/Assets.xcassets/AppIcon.appiconset/icon-1024.png")
let writeStills = CommandLine.arguments.contains("--stills")

// MARK: - Timeline (seconds)

/// Parts of the recording to use, in order (the recording's own times).
let segments: [(from: Double, to: Double)] = [(0.0, 26.6), (30.4, 36.68)]
let intro = 2.6, outro = 4.0, fade = 0.45, fps = 30.0

/// Captions, by the recording's own time.
let captions: [(from: Double, to: Double, title: String, sub: String)] = [
    (0.0, 7.4, "Tell Hera what you're promoting", "Type it, or just say it out loud."),
    (7.4, 13.8, "One request builds the whole launch", "Posts, a poster, an email and your calendar."),
    (13.8, 19.8, "A poster in every size", "Square, Story, banner or flyer, in your colors."),
    (19.8, 25.2, "The email and the invite, written", "You press Send in your own email app."),
    (25.2, 31.2, "Posts for every platform", "Ready to approve, schedule or share."),
    (31.2, 99, "Nothing goes out until you approve it", "You see exactly what will be posted."),
]

let clipLength = segments.reduce(0) { $0 + $1.to - $1.from }
let total = intro + clipLength + outro

/// The recording's time shown at clip time t (0...clipLength).
func sourceTime(_ t: Double) -> Double {
    var left = t
    for s in segments {
        let len = s.to - s.from
        if left <= len { return s.from + left }
        left -= len
    }
    return segments.last!.to
}

// MARK: - Brand and drawing helpers

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}
let coral = NSColor(hex: 0xFF6F61), peach = NSColor(hex: 0xFF9E6D), gold = NSColor(hex: 0xFFC857), teal = NSColor(hex: 0x2EC4B6)
let cream = NSColor(hex: 0xFFF8F1), dark = NSColor(hex: 0x1E1416), ink = NSColor(hex: 0x2B1A17), inkSoft = NSColor(hex: 0x5A4440)
let coralDeep = NSColor(hex: 0xC94435), bezel = NSColor(hex: 0x17100F)

func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    if let d = base.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: d, size: size) { return f }
    return base
}

func attributed(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, align: NSTextAlignment) -> NSAttributedString {
    let p = NSMutableParagraphStyle(); p.alignment = align; p.lineBreakMode = .byWordWrapping; p.lineHeightMultiple = 1.04
    return NSAttributedString(string: s, attributes: [.font: rounded(size, weight), .foregroundColor: color, .paragraphStyle: p])
}

func height(_ a: NSAttributedString, _ width: CGFloat) -> CGFloat {
    ceil(a.boundingRect(with: CGSize(width: width, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
}

/// Fits text into a box by shrinking it; never draws outside the box.
@discardableResult
func text(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, align: NSTextAlignment = .center,
          x: CGFloat, y: CGFloat, width: CGFloat, maxHeight: CGFloat) -> CGFloat {
    var sz = size
    while true {
        let a = attributed(s, size: sz, weight: weight, color: color, align: align)
        let h = height(a, width)
        let words = s.split(separator: " ").map { attributed(String($0), size: sz, weight: weight, color: color, align: align).size().width }
        if (h <= maxHeight && (words.max() ?? 0) <= width) || sz < 12 {
            precondition(h <= maxHeight, "Text doesn't fit: \(s)")
            a.draw(with: CGRect(x: x, y: y, width: width, height: h + 4), options: [.usesLineFragmentOrigin, .usesFontLeading])
            return h
        }
        sz -= 2
    }
}

func blob(_ c: NSColor, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ a: CGFloat) {
    NSGradient(colors: [c.withAlphaComponent(a), c.withAlphaComponent(0)])!
        .draw(fromCenter: NSPoint(x: x, y: y), radius: 0, toCenter: NSPoint(x: x, y: y), radius: r, options: [])
}

func paintCream(_ w: CGFloat, _ h: CGFloat) {
    cream.setFill(); CGRect(x: 0, y: 0, width: w, height: h).fill()
    let big = max(w, h)
    blob(peach, w * 0.05, h * 0.08, big * 0.55, 0.30)
    blob(gold, w * 0.95, h * 0.55, big * 0.50, 0.24)
    blob(coral, w * 0.15, h * 0.98, big * 0.45, 0.18)
    blob(teal, w * 1.0, h * 0.05, big * 0.30, 0.07)
}

func paintSunrise(_ w: CGFloat, _ h: CGFloat) {
    NSGradient(colors: [coral, peach, gold], atLocations: [0, 0.52, 1], colorSpace: .sRGB)!
        .draw(in: CGRect(x: 0, y: 0, width: w, height: h), angle: h > w ? 65 : 30)
    blob(.white, w * 0.5, h * 0.35, max(w, h) * 0.45, 0.22)
}

func paintDark(_ w: CGFloat, _ h: CGFloat) {
    dark.setFill(); CGRect(x: 0, y: 0, width: w, height: h).fill()
    let big = max(w, h)
    blob(coral, w * 0.15, h * 0.1, big * 0.55, 0.30)
    blob(gold, w * 0.95, h * 0.75, big * 0.45, 0.16)
    blob(teal, w * 0.0, h * 1.0, big * 0.35, 0.10)
}

let icon: NSImage = {
    let i = NSImage(contentsOf: iconURL)!
    i.size = NSSize(width: 1024, height: 1024)
    return i
}()

func drawIcon(x: CGFloat, y: CGFloat, size: CGFloat) {
    let r = CGRect(x: x, y: y, width: size, height: size)
    let path = NSBezierPath(roundedRect: r, xRadius: size * 0.2237, yRadius: size * 0.2237)
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow(); sh.shadowColor = NSColor(hex: 0x8A3A2E, alpha: 0.35); sh.shadowBlurRadius = size * 0.18
    sh.shadowOffset = NSSize(width: 0, height: -size * 0.06); sh.set()
    coral.setFill(); path.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    icon.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
}

@discardableResult
func pill(_ s: String, cx: CGFloat, y: CGFloat, size: CGFloat, fill: NSColor, color: NSColor) -> CGRect {
    let a = attributed(s, size: size, weight: .bold, color: color, align: .center)
    let m = a.size()
    let padX = size * 1.1, padY = size * 0.55
    let r = CGRect(x: cx - (m.width + padX * 2) / 2, y: y, width: m.width + padX * 2, height: m.height + padY * 2)
    fill.setFill(); NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
    a.draw(with: CGRect(x: r.minX + padX, y: r.minY + padY, width: m.width + 2, height: m.height + 2), options: [.usesLineFragmentOrigin])
    return r
}

/// "♪ Follow on TikTok @nathanjohnson014", centered at cx.
func tiktokLine(cx: CGFloat, y: CGFloat, size: CGFloat, color: NSColor) {
    let handle = "@nathanjohnson014"
    let label = "Follow on TikTok " + handle
    let a = NSMutableAttributedString(string: label, attributes: [.font: rounded(size, .semibold), .foregroundColor: color])
    a.addAttribute(.font, value: rounded(size, .heavy), range: NSRange(location: label.count - handle.count, length: handle.count))
    let m = a.size()
    let glyph = size * 1.05, gap = size * 0.4
    let left = cx - (glyph + gap + m.width) / 2
    if let sym = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?
        .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size * 0.95, weight: .bold).applying(.init(paletteColors: [color]))) {
        let s = sym.size, k = glyph / max(s.width, s.height)
        sym.draw(in: CGRect(x: left + (glyph - s.width * k) / 2, y: y + (m.height - s.height * k) / 2, width: s.width * k, height: s.height * k),
                 from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
    a.draw(with: CGRect(x: left + glyph + gap, y: y, width: m.width + 4, height: m.height + 4), options: [.usesLineFragmentOrigin])
}

// MARK: - Layout

struct Layout {
    let w: CGFloat, h: CGFloat
    let screen: CGRect      // where the recording goes
    let outer: CGRect       // the phone body
    let captionBox: CGRect  // title + subtitle area
    let landscape: Bool
}

let videoAspect: CGFloat = 1320.0 / 2868.0

func layout(_ w: CGFloat, _ h: CGFloat) -> Layout {
    if h > w {
        let captionBox = CGRect(x: 80, y: 250, width: w - 160, height: 250)
        let top: CGFloat = 540, bottomMargin: CGFloat = 80
        let sh = h - top - bottomMargin
        let b = sh * 0.016
        let screenH = sh - b * 2, screenW = screenH * videoAspect
        let outer = CGRect(x: (w - screenW) / 2 - b, y: top, width: screenW + b * 2, height: sh)
        return Layout(w: w, h: h, screen: outer.insetBy(dx: b, dy: b), outer: outer, captionBox: captionBox, landscape: false)
    } else {
        let sh = h - 110
        let b = sh * 0.016
        let screenH = sh - b * 2, screenW = screenH * videoAspect
        let outer = CGRect(x: w - 200 - screenW - b * 2, y: 55, width: screenW + b * 2, height: sh)
        let captionBox = CGRect(x: 140, y: 380, width: outer.minX - 140 - 120, height: 420)
        return Layout(w: w, h: h, screen: outer.insetBy(dx: b, dy: b), outer: outer, captionBox: captionBox, landscape: true)
    }
}

/// Background, logo and phone body for the main part (drawn once).
func baseLayer(_ L: Layout) -> CGImage {
    render(Int(L.w), Int(L.h)) {
        paintCream(L.w, L.h)
        let iconSize: CGFloat = L.landscape ? 76 : 84
        let lx: CGFloat = L.landscape ? 140 : (L.w - iconSize * 2.6) / 2
        let ly: CGFloat = L.landscape ? 140 : 110
        drawIcon(x: lx, y: ly, size: iconSize)
        let a = attributed("Hera", size: iconSize * 0.62, weight: .bold, color: ink, align: .left)
        let m = a.size()
        a.draw(with: CGRect(x: lx + iconSize * 1.25, y: ly + (iconSize - m.height) / 2, width: m.width + 4, height: m.height + 4), options: [.usesLineFragmentOrigin])
        let r = L.screen.width * 0.13
        NSGraphicsContext.saveGraphicsState()
        let s = NSShadow(); s.shadowColor = NSColor(hex: 0x4A1F16, alpha: 0.38); s.shadowBlurRadius = L.outer.width * 0.09
        s.shadowOffset = NSSize(width: 0, height: -L.outer.width * 0.04); s.set()
        bezel.setFill(); NSBezierPath(roundedRect: L.outer, xRadius: r + (L.outer.width - L.screen.width) / 2, yRadius: r + (L.outer.width - L.screen.width) / 2).fill()
        NSGraphicsContext.restoreGraphicsState()
        if L.landscape {
            text("Join the beta on TestFlight", size: 30, weight: .semibold, color: inkSoft, align: .left,
                 x: L.captionBox.minX, y: L.h - 140, width: L.captionBox.width, maxHeight: 44)
        }
    }
}

func introLayer(_ L: Layout) -> CGImage {
    render(Int(L.w), Int(L.h)) {
        paintSunrise(L.w, L.h)
        let iconSize: CGFloat = L.landscape ? 200 : 240
        let block: CGFloat = iconSize + 60 + 130 + 30 + 60
        var y = (L.h - block) / 2
        drawIcon(x: (L.w - iconSize) / 2, y: y, size: iconSize)
        y += iconSize + 60
        y += text("Meet Hera", size: 120, weight: .heavy, color: ink, x: 60, y: y, width: L.w - 120, maxHeight: 140) + 30
        text("Your marketing assistant, by voice or by typing", size: 46, weight: .medium, color: ink.withAlphaComponent(0.86),
             x: 100, y: y, width: L.w - 200, maxHeight: 130)
    }
}

func outroLayer(_ L: Layout) -> CGImage {
    render(Int(L.w), Int(L.h)) {
        paintDark(L.w, L.h)
        let iconSize: CGFloat = L.landscape ? 150 : 180
        var y = L.h / 2 - (L.landscape ? 410 : 380)
        drawIcon(x: (L.w - iconSize) / 2, y: y, size: iconSize)
        y += iconSize + 60
        y += text("Say it. Hera makes it.\nYou approve it.", size: L.landscape ? 96 : 92, weight: .heavy, color: cream,
                  x: 80, y: y, width: L.w - 160, maxHeight: 240) + 30
        y += text("Posts, posters, emails and plans for your business. On iPhone, iPad and Mac.", size: 40, weight: .medium,
                  color: NSColor(hex: 0xF1E4DE), x: L.landscape ? 200 : 110, y: y, width: L.landscape ? L.w - 400 : L.w - 220, maxHeight: 120) + 60
        let p = pill("Join the beta", cx: L.w / 2, y: y, size: 46, fill: gold, color: ink)
        tiktokLine(cx: L.w / 2, y: p.maxY + 44, size: 38, color: cream)
    }
}

func render(_ w: Int, _ h: Int, _ draw: () -> Void) -> CGImage {
    let cg = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    flipAndDraw(cg, CGFloat(h), draw)
    return cg.makeImage()!
}

func flipAndDraw(_ cg: CGContext, _ h: CGFloat, _ draw: () -> Void) {
    cg.saveGState()
    cg.translateBy(x: 0, y: h); cg.scaleBy(x: 1, y: -1)
    let prev = NSGraphicsContext.current
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    draw()
    NSGraphicsContext.current = prev
    cg.restoreGState()
}

/// Draws a CGImage into a top-left-origin rect of the flipped context.
func drawImage(_ img: CGImage, in r: CGRect) {
    let cg = NSGraphicsContext.current!.cgContext
    cg.saveGState()
    cg.translateBy(x: r.minX, y: r.maxY); cg.scaleBy(x: 1, y: -1)
    cg.interpolationQuality = .high
    cg.draw(img, in: CGRect(x: 0, y: 0, width: r.width, height: r.height))
    cg.restoreGState()
}

// MARK: - Source frames

final class Source {
    let reader: AVAssetReader
    let output: AVAssetReaderTrackOutput
    var current: CGImage?
    var nextBuffer: CMSampleBuffer?

    init() async throws {
        let asset = AVURLAsset(url: rawURL)
        let track = try await asset.loadTracks(withMediaType: .video).first!
        reader = try AVAssetReader(asset: asset)
        output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(output)
        reader.startReading()
        nextBuffer = output.copyNextSampleBuffer()
    }

    /// The frame showing at recording time t (times only move forward).
    func frame(at t: Double) -> CGImage? {
        while let b = nextBuffer, CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(b)) <= t + 0.0001 {
            if let px = CMSampleBufferGetImageBuffer(b) {
                var img: CGImage?
                VTCreateCGImageFromCVPixelBuffer(px, options: nil, imageOut: &img)
                current = img
            }
            nextBuffer = output.copyNextSampleBuffer()
        }
        return current
    }
}

// MARK: - Writing

func smooth(_ x: Double) -> CGFloat { CGFloat(max(0, min(1, x))) }

func make(width: Int, height: Int, file: String) async throws {
    let L = layout(CGFloat(width), CGFloat(height))
    let base = baseLayer(L), introImg = introLayer(L), outroImg = outroLayer(L)
    let source = try await Source()

    let url = promo.appendingPathComponent("video/\(file)")
    try? fm.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 10_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
    ])
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)

    let frames = Int((total * fps).rounded())
    let stillTimes: Set<Int> = [Int(1.0 * fps), Int((intro + 3) * fps), Int((intro + 16) * fps), Int((intro + clipLength - 1) * fps), frames - 10]
    for i in 0..<frames {
        let t = Double(i) / fps
        while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
        var pb: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
        guard let px = pb else { fatalError("no pixel buffer") }
        CVPixelBufferLockBaseAddress(px, [])
        let cg = CGContext(data: CVPixelBufferGetBaseAddress(px), width: width, height: height, bitsPerComponent: 8,
                           bytesPerRow: CVPixelBufferGetBytesPerRow(px), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                           bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        let clipT = min(max(t - intro, 0), clipLength)
        let src = sourceTime(clipT)
        let shot = source.frame(at: src)
        flipAndDraw(cg, CGFloat(height)) {
            let full = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
            drawImage(base, in: full)
            if let shot {
                NSGraphicsContext.saveGraphicsState()
                let r = L.screen.width * 0.13
                NSBezierPath(roundedRect: L.screen, xRadius: r, yRadius: r).addClip()
                drawImage(shot, in: L.screen)
                NSGraphicsContext.restoreGraphicsState()
            }
            // Caption for this moment, fading in and out.
            for c in captions where src >= c.from && src < c.to {
                let a = min(smooth((src - c.from) / 0.35 + (c.from == 0 ? 1 : 0)), smooth((c.to - src) / 0.35))
                let cg = NSGraphicsContext.current!.cgContext
                cg.saveGState(); cg.setAlpha(a); cg.beginTransparencyLayer(auxiliaryInfo: nil)
                let box = L.captionBox
                let align: NSTextAlignment = L.landscape ? .left : .center
                let th = text(c.title, size: L.landscape ? 84 : 74, weight: .heavy, color: ink, align: align,
                              x: box.minX, y: box.minY, width: box.width, maxHeight: L.landscape ? 280 : 170)
                text(c.sub, size: L.landscape ? 38 : 40, weight: .medium, color: inkSoft, align: align,
                     x: box.minX, y: box.minY + th + 22, width: box.width, maxHeight: L.landscape ? 110 : 60)
                cg.endTransparencyLayer(); cg.restoreGState()
            }
            // Intro, then the outro, cross-fading over the main part.
            let introAlpha = t < intro - fade ? 1 : smooth((intro - t) / fade)
            if introAlpha > 0 {
                let cg = NSGraphicsContext.current!.cgContext
                cg.saveGState(); cg.setAlpha(introAlpha); drawImage(introImg, in: full); cg.restoreGState()
            }
            let outroStart = intro + clipLength
            let outroAlpha = smooth((t - outroStart) / fade)
            if outroAlpha > 0 {
                let cg = NSGraphicsContext.current!.cgContext
                cg.saveGState(); cg.setAlpha(outroAlpha); drawImage(outroImg, in: full); cg.restoreGState()
            }
        }
        if writeStills && stillTimes.contains(i), let img = cg.makeImage() {
            let rep = NSBitmapImageRep(cgImage: img)
            try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/hera-video-\(file)-\(i).png"))
        }
        CVPixelBufferUnlockBaseAddress(px, [])
        adaptor.append(px, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps)))
    }
    input.markAsFinished()
    await writer.finishWriting()
    if writer.status != .completed { fatalError("Writing failed: \(String(describing: writer.error))") }
    print("wrote video/\(file) \(width)x\(height), \(String(format: "%.1f", total)) s")
}

try await make(width: 1080, height: 1920, file: "hera-promo-vertical.mp4")
try await make(width: 1920, height: 1080, file: "hera-promo-landscape.mp4")
