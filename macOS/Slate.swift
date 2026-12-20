import AppKit

/// The same 36-point drawing is used for the monochrome title mark and the Dock icon.
enum Slate {
    static func draw(in context: CGContext) {
        context.saveGState()
        context.setLineWidth(2.15)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.setStrokeColor(NSColor.white.cgColor)
        context.addPath(
            CGPath(
                roundedRect: CGRect(x: 3.5, y: 3, width: 29, height: 18.5),
                cornerWidth: 4.5, cornerHeight: 4.5, transform: nil))
        context.move(to: CGPoint(x: 3.5, y: 15.3))
        context.addLine(to: CGPoint(x: 32.5, y: 15.3))
        for x in [7.0, 16, 25] {
            context.move(to: CGPoint(x: x, y: 21.5))
            context.addLine(to: CGPoint(x: x + 4.4, y: 15.3))
        }
        context.strokePath()
        context.translateBy(x: 3.5, y: 21.7)
        context.rotate(by: .pi / 13)
        context.addPath(
            CGPath(
                roundedRect: CGRect(x: 0, y: 0, width: 29, height: 6.1),
                cornerWidth: 2.1, cornerHeight: 2.1, transform: nil))
        for x in [4.0, 13, 22] {
            context.move(to: CGPoint(x: x, y: 0))
            context.addLine(to: CGPoint(x: x + 4, y: 6.1))
        }
        context.strokePath()
        context.restoreGState()
    }

    static func image(size: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: rect.width / 36, y: rect.height / 36)
            draw(in: context)
            return true
        }
        image.isTemplate = true
        return image
    }
}
