import AppKit

/// The "LZ" logo. Used for the Dock at runtime and by scripts/build-app.sh
/// (`LazyCode --render-icon <png> <size>`) for the bundle's .icns.
enum AppIcon {
    static func image(size: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        let rect = NSRect(x: size * 0.1, y: size * 0.1, width: size * 0.8, height: size * 0.8)
        let shape = NSBezierPath(roundedRect: rect, xRadius: size * 0.18, yRadius: size * 0.18)
        NSGradient(colors: [NSColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 1),
                            NSColor(srgbRed: 0.05, green: 0.05, blue: 0.055, alpha: 1)])?
            .draw(in: shape, angle: -90)
        NSColor(white: 1, alpha: 0.14).setStroke()
        shape.lineWidth = max(1, size * 0.006)
        shape.stroke()

        let base = NSFont.systemFont(ofSize: size * 0.36, weight: .heavy)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size * 0.36) } ?? base
        let text = NSAttributedString(string: "LZ", attributes: [
            .font: font,
            .foregroundColor: NSColor(srgbRed: 0.93, green: 0.93, blue: 0.93, alpha: 1),
            .kern: -size * 0.01,
        ])
        let textSize = text.size()
        let origin = NSPoint(x: (size - textSize.width) / 2, y: (size - textSize.height) / 2 + size * 0.03)
        text.draw(at: origin)

        // Claude-orange cursor bar under the letters.
        let bar = NSRect(x: (size - textSize.width) / 2 + size * 0.01, y: origin.y - size * 0.005,
                         width: textSize.width * 0.42, height: size * 0.045)
        NSColor(srgbRed: 0.85, green: 0.47, blue: 0.34, alpha: 1).setFill()
        NSBezierPath(roundedRect: bar, xRadius: size * 0.02, yRadius: size * 0.02).fill()
        image.unlockFocus()
        return image
    }

    static func writePNG(to path: String, size: Int) {
        let image = self.image(size: CGFloat(size))
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}
