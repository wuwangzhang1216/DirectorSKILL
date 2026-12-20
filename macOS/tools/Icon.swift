import AppKit

@main
struct IconMaker {
    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let pixels = size * scale
                let bitmap = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
                NSGraphicsContext.current?.cgContext.scaleBy(
                    x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
                let rect = NSRect(x: 102, y: 102, width: 820, height: 820)
                let shape = NSBezierPath(roundedRect: rect, xRadius: 186, yRadius: 186)
                NSGraphicsContext.saveGraphicsState()
                let shadow = NSShadow()
                shadow.shadowOffset = NSSize(width: 0, height: -16)
                shadow.shadowBlurRadius = 28
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.23)
                shadow.set()
                NSColor.black.setFill()
                shape.fill()
                NSGraphicsContext.restoreGraphicsState()
                NSGradient(starting: NSColor(white: 0.26, alpha: 1), ending: NSColor(white: 0.025, alpha: 1))!
                    .draw(
                        in: shape, angle: -65)
                NSColor(white: 1, alpha: 0.2).setStroke()
                shape.lineWidth = 5
                shape.stroke()
                let context = NSGraphicsContext.current!.cgContext
                // The same slate as the composer, embossed on a graphite tile.
                context.saveGState()
                context.translateBy(x: 204, y: 194)
                context.scaleBy(x: 17.1, y: 17.1)
                context.setShadow(
                    offset: CGSize(width: 0, height: -0.8), blur: 1.2,
                    color: NSColor.black.withAlphaComponent(0.55).cgColor)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                Slate.draw(in: context)
                context.endTransparencyLayer()
                context.restoreGState()
                NSGraphicsContext.restoreGraphicsState()
                let name = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
                try bitmap.representation(using: .png, properties: [:])!.write(
                    to: folder.appendingPathComponent(name))
            }
        }
    }
}
