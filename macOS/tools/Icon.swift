import AppKit

@main
struct IconMaker {
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    static func color(_ rgb: Int, alpha: CGFloat = 1) -> CGColor {
        let channels = [16, 8, 0].map { CGFloat((rgb >> $0) & 255) / 255 }
        return CGColor(colorSpace: space, components: channels + [alpha])!
    }

    static func canvas(_ size: Int) -> CGContext {
        CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    // Four identical, gently eased corners inside the macOS icon safe area.
    static func tilePath() -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 102, y: 316))
        var turn = CGAffineTransform(translationX: 512, y: 512)
        for _ in 0..<4 {
            path.addCurve(to: CGPoint(x: -196, y: -410),
                          control1: CGPoint(x: -410, y: -346),
                          control2: CGPoint(x: -346, y: -410), transform: turn)
            path.addLine(to: CGPoint(x: 196, y: -410), transform: turn)
            turn = turn.rotated(by: .pi / 2)
        }
        path.closeSubpath()
        return path
    }

    static func drawScreen(in context: CGContext) {
        // Let the bright end of the film frame illuminate the glass around it.
        let frame = CGRect(x: 188, y: 376, width: 648, height: 284)
        let screen = CGPath(roundedRect: frame, cornerWidth: 14, cornerHeight: 14, transform: nil)
        let left = CGPoint(x: frame.minX, y: frame.midY)
        let right = CGPoint(x: frame.maxX, y: frame.midY)
        let light = [0.0, 0.0, 0.18, 0.47, 1.0].map { color(0xffdec1, alpha: $0) }
        let mask = CGGradient(colorsSpace: space, colors: light as CFArray, locations: nil)!
        for (blur, opacity) in [(166.0, 0.73), (58.0, 0.56), (12.0, 0.46)] {
            context.saveGState()
            context.setShadow(offset: .zero, blur: blur, color: color(0xffd7b6, alpha: opacity))
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.addPath(screen)
            context.clip()
            context.drawLinearGradient(mask, start: left, end: right, options: [])
            context.endTransparencyLayer()
            context.restoreGState()
        }
        let glow = [0.28, 0.10, 0.0].map { color(0xffb36c, alpha: $0) }
        let halo = CGGradient(colorsSpace: space, colors: glow as CFArray, locations: nil)!
        context.drawRadialGradient(halo, startCenter: right, startRadius: 0,
                                   endCenter: right, endRadius: 212, options: [])

        // Danru · 显影. A single widescreen exposure fading in from black.
        let exposure = [0x0d0e11, 0x16171c, 0x23262e, 0x393c43, 0x505055, 0x6b686b,
                        0x8d8684, 0xb5a89f, 0xdfcdbd, 0xffecd8, 0xfffef5]
        let tones = exposure.enumerated().map { color($1, alpha: $0 == 0 ? 0 : 1) }
        let film = CGGradient(colorsSpace: space, colors: tones as CFArray, locations: nil)!
        context.saveGState()
        context.addPath(screen)
        context.clip()
        context.drawLinearGradient(film, start: left, end: right, options: [])
        context.restoreGState()
    }

    static func artwork() -> CGImage {
        let context = canvas(1024)
        let tile = tilePath()
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -16), blur: 28,
                          color: color(0x000000, alpha: 0.23))
        context.addPath(tile)
        context.fillPath()
        context.restoreGState()

        context.addPath(tile)
        context.clip()
        let graphite = [0x2a2b2f, 0x17181c, 0x0f1013, 0x0a0b0e, 0x07070a, 0x050506]
        let surface = CGGradient(colorsSpace: space, colors: graphite.map { color($0) } as CFArray,
                                 locations: nil)!
        let top = CGPoint(x: 512, y: 922)
        let bottom = CGPoint(x: 512, y: 102)
        context.drawLinearGradient(surface, start: top, end: bottom, options: [])
        drawScreen(in: context)

        // A soft inner reflection and a fine highlight along the polished edge.
        context.saveGState()
        context.setShadow(offset: .zero, blur: 15, color: color(0xd7e3ff, alpha: 0.14))
        context.addRect(CGRect(x: 0, y: 0, width: 1024, height: 1024))
        context.addPath(tile)
        context.fillPath(using: .evenOdd)
        context.restoreGState()
        let glints = [0.41, 0.10, 0.045, 0.08, 0.15].map { color(0xffffff, alpha: $0) }
        let rim = CGGradient(colorsSpace: space, colors: glints as CFArray, locations: nil)!
        context.addPath(tile)
        context.setLineWidth(6)
        context.replacePathWithStrokedPath()
        context.clip()
        context.drawLinearGradient(rim, start: top, end: bottom, options: [])
        return context.makeImage()!
    }

    static func write(_ image: CGImage, pixels: Int, to url: URL) throws {
        let context = canvas(pixels)
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
    }

    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        // The launch fade uses only the exposure and its halo, on transparent pixels.
        let opening = canvas(1024)
        drawScreen(in: opening)
        try write(opening.makeImage()!, pixels: 128, to: URL(fileURLWithPath: CommandLine.arguments[2]))

        // Render the light falloff once so it stays proportional at every Dock size.
        let master = artwork()
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let name = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
                try write(master, pixels: size * scale, to: folder.appendingPathComponent(name))
            }
        }
    }
}
