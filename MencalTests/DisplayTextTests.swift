import Foundation
import Testing
@testable import Mencal

@Suite struct DisplayTextTests {
    @Test func linesAreFlattenedAndCollapsed() {
        #expect(DisplayText.line("  Board\n\n meeting\t ") == "Board meeting")
    }

    @Test func leadingSpacesDontUseUpTheCap() {
        let title = String(repeating: " ", count: 500) + "Board meeting"
        #expect(DisplayText.line(title) == "Board meeting")
    }

    @Test func bidiOverridesAreDroppedButJoinersKept() {
        #expect(DisplayText.line("abc\u{202E}def\u{202C}") == "abcdef")
        let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
        #expect(DisplayText.line(family) == family)
    }

    @Test func heavyCombiningMarksAreCappedByScalar() {
        let zalgo = String(repeating: "a" + String(repeating: "\u{0301}", count: 1000), count: 50)
        let line = DisplayText.line(zalgo)
        // The cap, plus the "…" that says something was cut.
        #expect(line.unicodeScalars.count == DisplayText.maxEventTextLength + 1)
        #expect(line.hasSuffix("…"))
    }

    @Test func subdivisionFlagsStayWhole() {
        let england = "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}"
        #expect(DisplayText.line("Match \(england)") == "Match \(england)")
    }

    @Test func nothingJoinsAFlagAfterItsCancelTag() {
        let england = "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}"
        #expect(DisplayText.line(england + "\u{E0067}\u{E0067}") == england)
    }

    @Test func tagsAnywhereElseAreDropped() {
        #expect(DisplayText.line("a\u{E0067}\u{E0062}b") == "ab")
    }

    @Test(arguments: ["\u{061C}", "\u{2060}"])
    func joinersAndMarksRealTextNeedsAreKept(mark: String) {
        #expect(DisplayText.line("a\(mark)b") == "a\(mark)b")
    }

    @Test func aFlagTheCapWouldSplitIsLeftOutWhole() {
        let england = "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}"
        let line = DisplayText.line("ab\(england)", limit: 5)
        #expect(line == "ab…")
    }

    @Test func anAccentTheCapWouldSplitFromItsLetterIsLeftOutWithIt() {
        #expect(DisplayText.line("abce\u{0301}", limit: 4) == "abc…")
    }

    @Test(arguments: ["", "   ", "\n\t", "\u{200B}\u{200B}", "\u{3164}", "\u{200D}"])
    func blankLookingTextIsNotVisible(text: String) {
        #expect(!DisplayText.isVisible(DisplayText.line(text)))
    }

    @Test func realTextIsVisible() {
        #expect(DisplayText.isVisible("A"))
        #expect(DisplayText.isVisible("\u{1F600}"))
    }

    @Test func hugeWhitespaceAndDroppedScalarsReturnEmptyQuickly() {
        #expect(DisplayText.maxScanFactor == 8)
        #expect(DisplayText.line(String(repeating: " ", count: 100_000)) == "")
        #expect(DisplayText.line(String(repeating: "\u{200B}", count: 100_000)) == "")
    }

    @Test func scanCapMarksCutOnlyWhenTextWasKept() {
        let trailingSpaces = "a" + String(repeating: " ", count: 100)
        #expect(DisplayText.line(trailingSpaces, limit: 5) == "a…")
        let trailingInvisible = "a" + String(repeating: "\u{200B}", count: 100)
        #expect(DisplayText.line(trailingInvisible, limit: 5) == "a…")
        #expect(DisplayText.line(trailingInvisible, limit: 5, marksCut: false) == "a")
    }

    @Test func nonPositiveAndExtremeLimitsAreSafe() {
        #expect(DisplayText.line("abc", limit: 0) == "")
        #expect(DisplayText.line("abc", limit: -10) == "")
        #expect(DisplayText.line("abc", limit: Int.max) == "abc")
    }
}
