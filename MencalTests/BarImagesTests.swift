import AppKit
import Testing
@testable import Mencal

/// The event bar's geometry (the owner's variant F, 22 November 2026): centered on the text, 1 pt
/// beyond the title's cap top and the last baseline, drawn flush with the bottom of a whole-point
/// canvas.
@MainActor
@Suite struct BarImagesTests {
    /// The menu font's cap height on macOS 27.2, as measured for the spec.
    private let capHeight: CGFloat = 9.16

    @Test(arguments: [(2, 26.0, 25.16), (3, 40.0, 39.16)])
    func theBarAndItsCanvasFollowTheLineCount(lines: Int, canvas: CGFloat, bar: CGFloat) {
        let size = BarImages.geometry(lines: lines, capHeight: capHeight)
        #expect(size.canvas == canvas)
        #expect(abs(size.bar - bar) < 0.001)
    }

    @Test(arguments: [2, 3])
    func theStripAboveTheBarIsTheSameForEveryLineCount(lines: Int) {
        let size = BarImages.geometry(lines: lines, capHeight: capHeight)
        #expect(abs((size.canvas - size.bar) - (12 - capHeight - 2)) < 0.001)
    }

    @Test func theCanvasIsWholePoints() {
        for lines in 1...4 {
            let canvas = BarImages.geometry(lines: lines, capHeight: NSFont.menuFont(ofSize: 0).capHeight).canvas
            #expect(canvas == canvas.rounded())
        }
    }

    @Test func imagesUseTheMenuFontsCapHeight() {
        let image = BarImages().image(CGColor(red: 0, green: 0, blue: 1, alpha: 1), subtitleLines: 1, description: "Work")
        #expect(image.size == NSSize(width: 3, height: 26))
        #expect(image.accessibilityDescription == "Work")
    }

    @Test func theSameBarIsMadeOncePerOpening() {
        let bars = BarImages()
        let blue = CGColor(red: 0, green: 0, blue: 1, alpha: 1)
        #expect(bars.image(blue, subtitleLines: 2, description: "Work") === bars.image(blue, subtitleLines: 2, description: "Work"))
    }
}
