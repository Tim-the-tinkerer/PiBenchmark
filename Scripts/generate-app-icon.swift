#!/usr/bin/env swift

import AppKit
import CoreGraphics

let root = URL(fileURLWithPath: CommandLine.arguments[0])
    .deletingLastPathComponent()
    .deletingLastPathComponent()
let iconsetURL = root.appendingPathComponent("Resources/AppIcon.iconset")
let icnsURL = root.appendingPathComponent("Resources/AppIcon.icns")

let sizes: [(name: String, size: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }

func drawIcon(size: Int) -> NSImage {
    let s = CGFloat(size)
    let image = NSImage(size: NSSize(width: s, height: s))
    image.lockFocus()

    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    let rect = CGRect(x: 0, y: 0, width: s, height: s)

    // Background gradient (matches app UI)
    let bgColors = [
        CGColor(red: 0.06, green: 0.08, blue: 0.14, alpha: 1),
        CGColor(red: 0.10, green: 0.12, blue: 0.20, alpha: 1),
        CGColor(red: 0.08, green: 0.14, blue: 0.24, alpha: 1),
    ] as CFArray
    let bgSpace = CGColorSpaceCreateDeviceRGB()
    if let bgGrad = CGGradient(colorsSpace: bgSpace, colors: bgColors, locations: [0, 0.55, 1]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: 0, y: s),
            end: CGPoint(x: s, y: 0),
            options: []
        )
    }

    // Subtle vignette
    ctx.setFillColor(NSColor.black.withAlphaComponent(0.18).cgColor)
    ctx.fillEllipse(in: rect.insetBy(dx: -s * 0.08, dy: -s * 0.08))

    // Accent ring
    let ringInset = s * 0.10
    let ringRect = rect.insetBy(dx: ringInset, dy: ringInset)
    ctx.saveGState()
    ctx.setLineWidth(max(1, s * 0.018))
    let ringColors = [
        CGColor(red: 0.20, green: 0.85, blue: 1.00, alpha: 0.55),
        CGColor(red: 0.15, green: 0.45, blue: 1.00, alpha: 0.25),
    ] as CFArray
    if let ringGrad = CGGradient(colorsSpace: bgSpace, colors: ringColors, locations: [0, 1]) {
        ctx.addEllipse(in: ringRect)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        ctx.drawLinearGradient(
            ringGrad,
            start: CGPoint(x: ringRect.minX, y: ringRect.maxY),
            end: CGPoint(x: ringRect.maxX, y: ringRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // Pi badge circle
    let badgeDiameter = s * 0.58
    let badgeRect = CGRect(
        x: (s - badgeDiameter) / 2,
        y: (s - badgeDiameter) / 2,
        width: badgeDiameter,
        height: badgeDiameter
    )
    let badgeColors = [
        CGColor(red: 0.10, green: 0.78, blue: 0.95, alpha: 0.95),
        CGColor(red: 0.12, green: 0.42, blue: 0.98, alpha: 0.90),
    ] as CFArray
    if let badgeGrad = CGGradient(colorsSpace: bgSpace, colors: badgeColors, locations: [0, 1]) {
        ctx.saveGState()
        ctx.addEllipse(in: badgeRect)
        ctx.clip()
        ctx.drawLinearGradient(
            badgeGrad,
            start: CGPoint(x: badgeRect.minX, y: badgeRect.maxY),
            end: CGPoint(x: badgeRect.maxX, y: badgeRect.minY),
            options: []
        )
        ctx.restoreGState()
    }

    // Inner highlight
    let highlightRect = badgeRect.insetBy(dx: badgeDiameter * 0.08, dy: badgeDiameter * 0.12)
    ctx.saveGState()
    ctx.addEllipse(in: highlightRect)
    ctx.clip()
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.14).cgColor)
    ctx.fillEllipse(in: highlightRect.offsetBy(dx: 0, dy: badgeDiameter * 0.10))
    ctx.restoreGState()

    // Pi glyph
    let fontSize = badgeDiameter * 0.52
    let font = NSFont(name: "Times New Roman Bold", size: fontSize)
        ?? NSFont.systemFont(ofSize: fontSize, weight: .bold)
    let pi = "π" as NSString
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor.white,
    ]
    let textSize = pi.size(withAttributes: attrs)
    let textPoint = CGPoint(
        x: badgeRect.midX - textSize.width / 2,
        y: badgeRect.midY - textSize.height / 2 - fontSize * 0.04
    )
    pi.draw(at: textPoint, withAttributes: attrs)

    // Benchmark ticks (subtle digit motif)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.22).cgColor)
    ctx.setLineWidth(max(0.5, s * 0.008))
    let tickCount = 8
    let tickRadius = s * 0.44
    for i in 0..<tickCount {
        let angle = CGFloat(i) / CGFloat(tickCount) * .pi * 2 - .pi / 2
        let inner = tickRadius - s * 0.03
        let outer = tickRadius + s * 0.02
        let cx = s / 2
        let cy = s / 2
        ctx.move(to: CGPoint(x: cx + cos(angle) * inner, y: cy + sin(angle) * inner))
        ctx.addLine(to: CGPoint(x: cx + cos(angle) * outer, y: cy + sin(angle) * outer))
        ctx.strokePath()
    }

    image.unlockFocus()
    return image
}

func writePNG(_ image: NSImage, to url: URL) throws {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 1, userInfo: [NSLocalizedDescriptionKey: "PNG encode failed"])
    }
    try data.write(to: url, options: .atomic)
}

try? FileManager.default.removeItem(at: iconsetURL)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

for entry in sizes {
    let image = drawIcon(size: entry.size)
    try writePNG(image, to: iconsetURL.appendingPathComponent(entry.name))
    print("Wrote \(entry.name) (\(entry.size)px)")
}

try? FileManager.default.removeItem(at: icnsURL)

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconsetURL.path, "-o", icnsURL.path]
try process.run()
process.waitUntilExit()

guard process.terminationStatus == 0 else {
    fputs("iconutil failed\n", stderr)
    exit(1)
}

print("Created \(icnsURL.path)")