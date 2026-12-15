import AppKit

/// The app icon's motif, so it isn't mistaken for the system's headphones symbol.
/// A template image: macOS tints it for the menu bar.
enum MenuBarIcon {
    static func make() -> NSImage {
        let image = NSImage(size: NSSize(width: 19, height: 18), flipped: false) { _ in
            NSColor.black.set()

            let band = NSBezierPath()
            band.lineWidth = 1.6
            band.lineCapStyle = .round
            band.move(to: NSPoint(x: 2.6, y: 7))
            band.line(to: NSPoint(x: 2.6, y: 9))
            band.appendArc(
                withCenter: NSPoint(x: 9.5, y: 9), radius: 6.9, startAngle: 180, endAngle: 0, clockwise: true)
            band.line(to: NSPoint(x: 16.4, y: 7))
            band.stroke()

            for x in [1.0, 14.4] {
                NSBezierPath(roundedRect: NSRect(x: x, y: 1.5, width: 3.6, height: 7), xRadius: 1.7, yRadius: 1.7)
                    .fill()
            }

            // The hop: three dots rising and falling from one cup to the other.
            for (x, y, radius) in [(6.9, 4.0, 1.0), (9.5, 7.2, 1.35), (12.1, 4.0, 1.0)] {
                NSBezierPath(ovalIn: NSRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "EarHop"
        return image
    }
}
