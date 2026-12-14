// Draws the app icon and writes Support/AppIcon.icns. Run: swift scripts/make-icon.swift
import AppKit

func color(_ hex: Int) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

/// Draws on a 1024-point canvas, origin bottom left.
func draw() {
    // Rounded square on Apple's icon grid: 824 of 1024.
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(colors: [color(0x5B5BF0), color(0x2A1E78)])!.draw(in: tile, angle: -90)

    NSColor.white.setStroke()
    NSColor.white.setFill()

    let band = NSBezierPath()
    band.lineWidth = 58
    band.lineCapStyle = .round
    band.move(to: NSPoint(x: 292, y: 400))
    band.line(to: NSPoint(x: 292, y: 450))
    band.appendArc(withCenter: NSPoint(x: 512, y: 450), radius: 220, startAngle: 180, endAngle: 0, clockwise: true)
    band.line(to: NSPoint(x: 732, y: 400))
    band.stroke()

    for x in [236.0, 640.0] {
        NSBezierPath(roundedRect: NSRect(x: x, y: 246, width: 148, height: 220), xRadius: 66, yRadius: 66).fill()
    }

    // The hop: three dots rising and falling from one cup to the other.
    for (x, y, radius) in [(442.0, 330.0, 20.0), (512.0, 386.0, 28.0), (582.0, 330.0, 20.0)] {
        color(0x7CF0D0).setFill()
        NSBezierPath(ovalIn: NSRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)).fill()
    }
}

func png(pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appending(path: "AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try png(pixels: size).write(to: iconset.appending(path: "icon_\(size)x\(size).png"))
    try png(pixels: size * 2).write(to: iconset.appending(path: "icon_\(size)x\(size)@2x.png"))
}
if CommandLine.arguments.count > 1 {
    try png(pixels: 512).write(to: URL(filePath: CommandLine.arguments[1]))
}
let iconutil = try Process.run(
    URL(filePath: "/usr/bin/iconutil"),
    arguments: ["-c", "icns", iconset.path, "-o", root.appending(path: "Support/AppIcon.icns").path])
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
