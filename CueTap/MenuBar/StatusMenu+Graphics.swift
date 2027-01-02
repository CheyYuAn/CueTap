import AppKit

/// Everything the menu draws itself: the status bar icon and shortcut glyphs.
extension StatusMenu {
    private static let statusIconHeight: CGFloat = 18

    /// The status bar icon is a template image drawn from the symbol, the "interface icon" the
    /// HIG allows for a menu bar extra. Handing the symbol over with a point size baked in gets
    /// it clipped top and bottom by the status bar button's own symbol layout, the button's
    /// symbolConfiguration property is ignored there, and the bare symbol draws only 14 pt of
    /// glyph while pushing the button past the 22 pt strip. Drawn into an 18 pt image the glyph
    /// is 16 pt high, whole, and the button stays at the strip's height.
    static func statusImage(_ symbol: NSImage) -> NSImage {
        let source = symbol.withSymbolConfiguration(.init(scale: .large)) ?? symbol
        let height = statusIconHeight
        let width = (source.size.width / source.size.height * height).rounded()
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { bounds in
            source.draw(in: bounds)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Key combinations in the usual macOS order and glyphs, for example ⇧⌘R and ⌘ Click.
    static func symbols(_ shortcut: String) -> String {
        let glyphs = ["ctrl": "⌃", "control": "⌃", "option": "⌥", "alt": "⌥", "shift": "⇧", "cmd": "⌘", "command": "⌘"]
        var modifiers: Set<String> = []
        var key = ""
        for part in shortcut.lowercased().split(separator: "+").map(String.init) {
            if let glyph = glyphs[part] { modifiers.insert(glyph) } else { key = part }
        }
        let prefix = ["⌃", "⌥", "⇧", "⌘"].filter { modifiers.contains($0) }.joined()
        return prefix + (key == "click" ? " " + MenuText.click.text : key.uppercased())
    }

    /// An SF Symbol inside the title keeps the icon under this code's control: an item image is
    /// not drawn in this menu at all.
    /// The rectangle the symbol actually paints, in image coordinates. A symbol image carries its
    /// own padding, so centring the image is not the same as centring the glyph.
    static func inkBounds(_ image: NSImage) -> NSRect {
        let width = Int(ceil(image.size.width)), height = Int(ceil(image.size.height))
        let full = NSRect(origin: .zero, size: image.size)
        guard width > 0, height > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return full }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            for x in 0..<width where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.05 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return full }
        // Bitmap rows run from the top; the drawing origin runs from the bottom.
        return NSRect(x: CGFloat(minX), y: CGFloat(height - 1 - maxY),
                      width: CGFloat(maxX - minX + 1), height: CGFloat(maxY - minY + 1))
    }
}
