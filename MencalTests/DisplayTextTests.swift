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

    @Test(arguments: ["\u{200C}", "\u{200D}", "\u{200E}", "\u{200F}", "\u{061C}"])
    func joinersAndMarksRealTextNeedsAreKept(mark: String) {
        #expect(DisplayText.line("a\(mark)b") == "a\(mark)b")
    }

    @Test(arguments: [
        "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}",
        "\u{1F441}\u{FE0F}\u{200D}\u{1F5E8}\u{FE0F}",
        "\u{1F3F4}\u{200D}\u{2620}\u{FE0F}",
        "\u{1F3F3}\u{FE0F}\u{200D}\u{1F308}",
        "\u{1F469}\u{1F3FD}\u{200D}\u{1F4BB}",
        "\u{1F9D1}\u{1F3FB}\u{200D}\u{2764}\u{FE0F}\u{200D}\u{1F48B}\u{200D}\u{1F9D1}\u{1F3FF}",
    ])
    func emojiSequencesStayWhole(emoji: String) {
        #expect(DisplayText.line(emoji) == emoji)
        #expect(DisplayText.line(emoji).count == 1)
    }

    @Test(arguments: [
        "\u{0645}\u{06CC}\u{200C}\u{062E}\u{0648}\u{0627}\u{0647}\u{0645}",
        "\u{062C}\u{0644}\u{0633}\u{0647}\u{200C}\u{06CC} \u{0647}\u{0641}\u{062A}\u{06AF}\u{06CC}",
        "\u{0915}\u{094D}\u{200C}\u{0937}",
        "\u{0930}\u{094D}\u{200D}\u{092F}",
        "\u{0DC1}\u{0DCA}\u{200D}\u{0DBB}\u{0DD3}",
        "\u{0D05}\u{0D35}\u{0D28}\u{0D4D}\u{200D} \u{0D35}\u{0D28}\u{0D4D}\u{0D28}\u{0D41}",
        "Auf\u{200C}lage",
    ])
    func joinersInPersianAndIndicTextAreKept(text: String) {
        #expect(DisplayText.line(text) == text)
    }

    @Test(arguments: [
        "\u{05E4}\u{05D2}\u{05D9}\u{05E9}\u{05D4}\u{200F} (Zoom)",
        "\u{200F}123 \u{05E9}\u{05DC}\u{05D5}\u{05DD}",
        "\u{061C}\u{0661}\u{0662}:\u{0663}\u{0660} \u{0627}\u{062C}\u{062A}\u{0645}\u{0627}\u{0639}",
    ])
    func directionMarksInRightToLeftTextAreKept(text: String) {
        #expect(DisplayText.line(text) == text)
    }

    @Test func joinersThatJoinNothingAreDropped() {
        #expect(DisplayText.line("\u{200D}\u{200C}abc") == "abc")
        #expect(DisplayText.line("a \u{200D}b") == "a b")
        #expect(DisplayText.line("a\u{200D}\u{200D}\u{200D}b") == "a\u{200D}b")
        #expect(DisplayText.line("a\u{200F}\u{200D}b") == "a\u{200F}b")
    }

    @Test func repeatedDirectionMarksCollapseToOne() {
        #expect(DisplayText.line("a\u{200F}\u{200F}\u{200E}\u{200F}b") == "a\u{200F}b")
        #expect(DisplayText.line("a\u{200D}\u{200F}b") == "a\u{200D}b")
        #expect(DisplayText.line("a \u{200F}\u{200F}b") == "a \u{200F}b")
    }

    @Test func wordJoinersAreDropped() {
        #expect(DisplayText.line("a\u{2060}b") == "ab")
    }

    @Test func runsOfJoinersDontUseUpTheCap() {
        #expect(DisplayText.line(String(repeating: "\u{200D}", count: 500) + "Board meeting") == "Board meeting")
        #expect(DisplayText.line("a" + String(repeating: "\u{200D}", count: 1000) + "b") == "a\u{200D}b")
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
