import AppKit

/// Draws the app icon (1024×1024 PNG) used by the release script.
enum IconGen {
    static func write(to url: URL) {
        let side = 1024
        guard let representation = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: side,
            pixelsHigh: side,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: representation) else { return }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context

        let canvas = NSRect(x: 0, y: 0, width: side, height: side)
        NSColor.clear.setFill()
        canvas.fill()

        let tile = NSBezierPath(roundedRect: canvas.insetBy(dx: 91, dy: 91), xRadius: 194, yRadius: 194)
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 24
        shadow.shadowOffset = NSSize(width: 0, height: -12)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        NSColor.black.setFill()
        tile.fill()
        NSGraphicsContext.restoreGraphicsState()
        tile.addClip()
        NSGradient(colors: [
            NSColor(srgbRed: 0.21, green: 0.78, blue: 1, alpha: 1),
            NSColor(srgbRed: 0.25, green: 0.34, blue: 1, alpha: 1),
            NSColor(srgbRed: 0.33, green: 0.06, blue: 0.72, alpha: 1)
        ])?.draw(in: tile, angle: -59)
        let glow = NSBezierPath(ovalIn: NSRect(x: -340, y: 378, width: 1570, height: 890))
        NSGradient(colors: [.white.withAlphaComponent(0.02), .white.withAlphaComponent(0.21)])?.draw(in: glow, angle: -84)
        NSColor.white.withAlphaComponent(0.4).setStroke()
        tile.lineWidth = 12
        tile.stroke()

        NSGraphicsContext.saveGraphicsState()
        shadow.shadowBlurRadius = 16
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.23)
        shadow.set()
        for x in [-1.0, 1.0] {
            for y in [-1.0, 1.0] {
                let bracket = NSBezierPath()
                bracket.move(to: NSPoint(x: 512 + x * 120, y: 512 + y * 226))
                bracket.line(to: NSPoint(x: 512 + x * 198, y: 512 + y * 226))
                bracket.curve(to: NSPoint(x: 512 + x * 278, y: 512 + y * 146),
                              controlPoint1: NSPoint(x: 512 + x * 246, y: 512 + y * 226),
                              controlPoint2: NSPoint(x: 512 + x * 278, y: 512 + y * 194))
                bracket.line(to: NSPoint(x: 512 + x * 278, y: 512 + y * 82))
                bracket.lineWidth = 54
                bracket.lineCapStyle = .round
                NSColor.white.setStroke()
                bracket.stroke()
            }
        }
        let lens = NSBezierPath(ovalIn: canvas.insetBy(dx: 353, dy: 353))
        NSColor.white.setFill()
        lens.fill()
        NSGraphicsContext.restoreGraphicsState()
        let center = NSBezierPath(ovalIn: canvas.insetBy(dx: 385, dy: 385))
        NSGradient(colors: [
            NSColor(srgbRed: 1, green: 0.57, blue: 0.43, alpha: 1),
            NSColor(srgbRed: 1, green: 0.14, blue: 0.26, alpha: 1),
            NSColor(srgbRed: 0.85, green: 0.04, blue: 0.27, alpha: 1)
        ])?.draw(in: center, angle: -65)
        NSGraphicsContext.restoreGraphicsState()

        guard let data = representation.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: url)
    }
}
