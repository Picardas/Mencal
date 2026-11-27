import AppKit

/// The rounded bars in the calendars' colors beside event items, as Calendar.app marks events.
/// Each bar is centered on the item's text: it runs from 1 pt above the title's cap top to 1 pt
/// below the last line's baseline (the owner's choice, 22 November 2026). Made once per color,
/// line count and calendar for one opening; the calendar's name is the bar's accessibility
/// description.
@MainActor
final class BarImages {
    private struct Key: Hashable {
        let color: CGColor
        let subtitleLines: Int
        let description: String
    }

    private var images: [Key: NSImage] = [:]

    /// Measured on macOS 27.2, since AppKit has no metric for them: the pitch between a menu
    /// item's title and subtitle lines, and the image height for a title alone. NSMenu centers the
    /// image in the row, where the last baseline sits 6 pt above the row's bottom and the title's
    /// cap top a little further below its top; drawing the bar flush with the bottom of this
    /// whole-point canvas lines it up with the text, and the canvas is never taller than the text.
    nonisolated static let linePitch: CGFloat = 14
    nonisolated static let titleOnlyCanvas: CGFloat = 12

    /// The canvas and bar heights for an item of `lines` lines (title included), from the menu
    /// font's cap height.
    nonisolated static func geometry(lines: Int, capHeight: CGFloat) -> (canvas: CGFloat, bar: CGFloat) {
        let below = linePitch * CGFloat(max(lines, 1) - 1)
        return (titleOnlyCanvas + below, capHeight + below + 2)
    }

    func image(_ color: CGColor, subtitleLines: Int, description: String) -> NSImage {
        let key = Key(color: color, subtitleLines: subtitleLines, description: description)
        if let image = images[key] { return image }
        let size = Self.geometry(lines: subtitleLines + 1, capHeight: NSFont.menuFont(ofSize: 0).capHeight)
        let image = NSImage(size: NSSize(width: 3, height: size.canvas), flipped: false) { rect in
            (NSColor(cgColor: color) ?? .controlAccentColor).setFill()
            // Flush with the bottom; the strip left above it makes up for the text sitting a
            // fraction of a point low in the row.
            let bar = NSRect(x: 0, y: 0, width: rect.width, height: size.bar)
            NSBezierPath(roundedRect: bar, xRadius: bar.width / 2, yRadius: bar.width / 2).fill()
            return true
        }
        image.accessibilityDescription = description
        images[key] = image
        return image
    }
}
