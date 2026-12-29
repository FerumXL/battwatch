import AppKit
import Foundation

// Usage: swift generate_icon.swift <output_icns_path>
guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output.icns>\n", stderr)
    exit(1)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

func drawIcon(size: CGFloat) -> NSBitmapImageRep {
    let px = Int(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let ctx = NSGraphicsContext.current!.cgContext
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let scale = size / 1024.0
    ctx.scaleBy(x: scale, y: scale)

    // macOS standard icon safe area (100px inset -> 824x824 squircle)
    let bodyRect = NSRect(x: 100, y: 100, width: 824, height: 824)
    let bodyRadius: CGFloat = 186

    // Soft drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: NSColor.black.withAlphaComponent(0.42).cgColor)
    let shadowPath = NSBezierPath(roundedRect: bodyRect, xRadius: bodyRadius, yRadius: bodyRadius)
    NSColor(calibratedRed: 0.07, green: 0.09, blue: 0.12, alpha: 1.0).setFill()
    shadowPath.fill()
    ctx.restoreGState()

    // Background gradient clipped to squircle
    let bgPath = NSBezierPath(roundedRect: bodyRect, xRadius: bodyRadius, yRadius: bodyRadius)
    ctx.saveGState()
    bgPath.addClip()

    let bgGrad = NSGradient(colors: [
        NSColor(calibratedRed: 0.06, green: 0.08, blue: 0.12, alpha: 1.0),
        NSColor(calibratedRed: 0.09, green: 0.13, blue: 0.18, alpha: 1.0),
        NSColor(calibratedRed: 0.05, green: 0.07, blue: 0.10, alpha: 1.0),
    ])!
    bgGrad.draw(in: bodyRect, angle: -90)

    // Subtle radial teal glow behind battery
    let glowCenter = NSPoint(x: 512, y: 520)
    let glowGrad = NSGradient(colors: [
        NSColor(calibratedRed: 0.08, green: 0.78, blue: 0.68, alpha: 0.30),
        NSColor(calibratedRed: 0.08, green: 0.78, blue: 0.68, alpha: 0.0),
    ])!
    glowGrad.draw(fromCenter: glowCenter, radius: 0, toCenter: glowCenter, radius: 360, options: [])

    // Subtle top sheen
    let sheenRect = NSRect(x: 100, y: 560, width: 824, height: 364)
    let sheenGrad = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.10),
        NSColor.white.withAlphaComponent(0.0),
    ])!
    sheenGrad.draw(in: sheenRect, angle: -90)
    ctx.restoreGState()

    // Crisp outer rim stroke
    let rimPath = NSBezierPath(roundedRect: bodyRect.insetBy(dx: 2, dy: 2), xRadius: bodyRadius - 2, yRadius: bodyRadius - 2)
    NSColor.white.withAlphaComponent(0.14).setStroke()
    rimPath.lineWidth = 4
    rimPath.stroke()

    // Horizontal battery silhouette
    let battRect = NSRect(x: 224, y: 374, width: 520, height: 296)
    let battRadius: CGFloat = 58
    let battPath = NSBezierPath(roundedRect: battRect, xRadius: battRadius, yRadius: battRadius)

    // Battery terminal cap
    let capRect = NSRect(x: 760, y: 468, width: 42, height: 108)
    let capPath = NSBezierPath(roundedRect: capRect, xRadius: 18, yRadius: 18)
    NSColor.white.withAlphaComponent(0.82).setFill()
    capPath.fill()

    // Dark interior
    NSColor(calibratedRed: 0.04, green: 0.06, blue: 0.09, alpha: 0.92).setFill()
    battPath.fill()

    // Charge fill (~72%) inside battery with emerald-teal gradient
    let innerRect = battRect.insetBy(dx: 24, dy: 24)
    let fillRect = NSRect(x: innerRect.minX, y: innerRect.minY, width: innerRect.width * 0.72, height: innerRect.height)
    let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: 38, yRadius: 38)
    ctx.saveGState()
    fillPath.addClip()
    let chargeGrad = NSGradient(colors: [
        NSColor(calibratedRed: 0.06, green: 0.72, blue: 0.56, alpha: 1.0),
        NSColor(calibratedRed: 0.14, green: 0.88, blue: 0.72, alpha: 1.0),
        NSColor(calibratedRed: 0.36, green: 0.95, blue: 0.84, alpha: 1.0),
    ])!
    chargeGrad.draw(in: fillRect, angle: 0)
    ctx.restoreGState()

    // Battery outer stroke
    NSColor.white.withAlphaComponent(0.88).setStroke()
    battPath.lineWidth = 22
    battPath.stroke()

    // Live power sparkline across battery center
    let line = NSBezierPath()
    line.lineJoinStyle = .round
    line.lineCapStyle = .round
    let pts: [NSPoint] = [
        NSPoint(x: 266, y: 472),
        NSPoint(x: 344, y: 472),
        NSPoint(x: 392, y: 548),
        NSPoint(x: 446, y: 432),
        NSPoint(x: 506, y: 604),
        NSPoint(x: 564, y: 468),
        NSPoint(x: 616, y: 530),
        NSPoint(x: 696, y: 530),
    ]
    line.move(to: pts[0])
    for p in pts.dropFirst() { line.line(to: p) }

    // Glow under sparkline
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 18, color: NSColor(calibratedRed: 0.03, green: 0.18, blue: 0.16, alpha: 0.85).cgColor)
    NSColor(calibratedRed: 0.04, green: 0.15, blue: 0.15, alpha: 0.75).setStroke()
    line.lineWidth = 28
    line.stroke()
    ctx.restoreGState()

    NSColor.white.setStroke()
    line.lineWidth = 14
    line.stroke()

    // Small glowing dot at sparkline peak
    let peak = NSPoint(x: 506, y: 604)
    let dot = NSBezierPath(ovalIn: NSRect(x: peak.x - 16, y: peak.y - 16, width: 32, height: 32))
    NSColor(calibratedRed: 0.99, green: 0.82, blue: 0.30, alpha: 1.0).setFill()
    dot.fill()
    NSColor.white.setStroke()
    dot.lineWidth = 6
    dot.stroke()

    // Subtle watt bar / baseline ticks under battery
    let barY: CGFloat = 266
    let pill = NSBezierPath(roundedRect: NSRect(x: 356, y: barY, width: 312, height: 22), xRadius: 11, yRadius: 11)
    NSColor.white.withAlphaComponent(0.16).setFill()
    pill.fill()
    let pillActive = NSBezierPath(roundedRect: NSRect(x: 356, y: barY, width: 190, height: 22), xRadius: 11, yRadius: 11)
    NSColor(calibratedRed: 0.25, green: 0.90, blue: 0.78, alpha: 0.85).setFill()
    pillActive.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let specs: [(ostype: String, size: CGFloat)] = [
    ("icp4", 16),   // 16x16
    ("icp5", 32),   // 32x32
    ("ic11", 32),   // 16x16@2x
    ("ic12", 64),   // 32x32@2x
    ("ic07", 128),  // 128x128
    ("ic13", 256),  // 128x128@2x
    ("ic08", 256),  // 256x256
    ("ic14", 512),  // 256x256@2x
    ("ic09", 512),  // 512x512
    ("ic10", 1024), // 512x512@2x
]

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

var body = Data()
for (ostype, sz) in specs {
    let rep = drawIcon(size: sz)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fputs("Failed to encode \(ostype) (\(Int(sz))px)\n", stderr)
        exit(1)
    }
    body.append(ostype.data(using: .ascii)!)
    appendUInt32BE(UInt32(8 + png.count), to: &body)
    body.append(png)
}

var icns = Data()
icns.append("icns".data(using: .ascii)!)
appendUInt32BE(UInt32(8 + body.count), to: &icns)
icns.append(body)

try icns.write(to: outputURL, options: .atomic)
print("Generated icon: \(outputURL.path) (\(icns.count) bytes)")
