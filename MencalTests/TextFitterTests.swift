import AppKit
import CoreGraphics
import Testing
@testable import Mencal

/// Unit tests for `TextFitter` truncation, caching, whitespace trimming, and Unicode safety.
@MainActor
@Suite struct TextFitterTests {
    private func measure(_ text: String, font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    @Test func shortTextUnchangedAndLongTextTruncatedWithinMenuWidth() {
        let menuWidth: CGFloat = 294
        let availableWidth = menuWidth - 64
        let fitter = TextFitter(menuWidth: menuWidth)
        let titleFont = NSFont.menuFont(ofSize: 0)
        let subtitleFont = NSFont.menuFont(ofSize: NSFont.smallSystemFontSize)

        #expect(fitter.title("Standup") == "Standup")
        #expect(fitter.subtitle("09:00 – 09:30") == "09:00 – 09:30")

        let longTitle = String(repeating: "Quarterly Architecture Review ", count: 6)
        let fittedTitle = fitter.title(longTitle)
        #expect(fittedTitle != longTitle)
        #expect(fittedTitle.hasSuffix("…"))
        #expect(measure(fittedTitle, font: titleFont) <= availableWidth)

        let longSubtitle = String(repeating: "Building 42 Conference Room North Wing ", count: 6)
        let fittedSubtitle = fitter.subtitle(longSubtitle)
        #expect(fittedSubtitle != longSubtitle)
        #expect(fittedSubtitle.hasSuffix("…"))
        #expect(measure(fittedSubtitle, font: subtitleFont) <= availableWidth)
    }

    @Test func cachesTitleAndSubtitleSeparatelyByFontSize() throws {
        let menuWidth: CGFloat = 294
        let availableWidth = menuWidth - 64
        let fitter = TextFitter(menuWidth: menuWidth)
        let titleFont = NSFont.menuFont(ofSize: 0)
        let subtitleFont = NSFont.menuFont(ofSize: NSFont.smallSystemFontSize)

        // Pick a length that fits in the smaller subtitle font but overflows the larger title font.
        var count = 1
        while measure(String(repeating: "M", count: count), font: titleFont) <= availableWidth {
            count += 1
        }
        let boundaryText = String(repeating: "M", count: count)
        try #require(measure(boundaryText, font: subtitleFont) <= availableWidth)

        let titleFirst = fitter.title(boundaryText)
        let subtitleFirst = fitter.subtitle(boundaryText)
        #expect(titleFirst != boundaryText)
        #expect(titleFirst.hasSuffix("…"))
        #expect(subtitleFirst == boundaryText)

        // Repeated calls hit their respective caches without cross-contamination.
        #expect(fitter.title(boundaryText) == titleFirst)
        #expect(fitter.subtitle(boundaryText) == boundaryText)
    }

    @Test func doesNotDoubleEllipsisAndTrimsTrailingWhitespaceBeforeEllipsis() {
        let fitter = TextFitter(menuWidth: 144) // available width = 80 pt

        let alreadyEllipsized = String(repeating: "Schedule ", count: 6) + "…"
        let fittedEllipsized = fitter.title(alreadyEllipsized)
        #expect(fittedEllipsized.hasSuffix("…"))
        #expect(!fittedEllipsized.hasSuffix("……"))

        // Trailing spaces right before the truncation cut must be stripped before adding "…".
        let spaced = "Sync" + String(repeating: " ", count: 16) + String(repeating: "Overflow", count: 4)
        let fittedSpaced = fitter.title(spaced)
        #expect(fittedSpaced == "Sync…")
        #expect(fittedSpaced.dropLast().last?.isWhitespace == false)
    }

    @Test func clampsMinimumWidthAt80PointsAndPreservesEmojiGraphemeClusters() {
        let zeroWidthFitter = TextFitter(menuWidth: 0)
        let clampedFitter = TextFitter(menuWidth: 144) // 144 - 64 == 80
        let titleFont = NSFont.menuFont(ofSize: 0)

        let shortUnder80 = "MMMM"
        #expect(measure(shortUnder80, font: titleFont) <= 80)
        #expect(zeroWidthFitter.title(shortUnder80) == shortUnder80)

        let longText = String(repeating: "CalendarEvent", count: 5)
        let zeroResult = zeroWidthFitter.title(longText)
        let clampedResult = clampedFitter.title(longText)
        #expect(zeroResult == clampedResult)
        #expect(zeroResult.hasSuffix("…"))
        #expect(measure(zeroResult, font: titleFont) <= 80)

        let emojiText = String(repeating: "👨‍👩‍👧‍👦", count: 20)
        let fittedEmoji = clampedFitter.title(emojiText)
        #expect(fittedEmoji.hasSuffix("…"))
        #expect(measure(fittedEmoji, font: titleFont) <= 80)
        let prefix = fittedEmoji.dropLast()
        #expect(!prefix.isEmpty)
        #expect(prefix.allSatisfy { $0 == "👨‍👩‍👧‍👦" })
    }

    @Test func topLevelTitleTruncatesForKeyEquivalentColumnAndCachesIndependently() throws {
        let menuWidth: CGFloat = 294
        let topLevelAvailableWidth = menuWidth - 82
        let submenuAvailableWidth = menuWidth - 64
        let fitter = TextFitter(menuWidth: menuWidth)
        let titleFont = NSFont.menuFont(ofSize: 0)

        #expect(fitter.topLevelTitle("Open Calendar") == "Open Calendar")
        #expect(fitter.topLevelTitle("Open Microsoft Outlook") == "Open Microsoft Outlook")

        let outlookMore = "99 more events in Microsoft Outlook"
        let fittedOutlookMore = fitter.topLevelTitle(outlookMore)
        #expect(fittedOutlookMore != outlookMore)
        #expect(fittedOutlookMore.hasSuffix("…"))
        #expect(measure(fittedOutlookMore, font: titleFont) <= topLevelAvailableWidth)

        // Pick a length that fits the submenu width (menuWidth - 64) but overflows topLevelWidth (menuWidth - 82).
        var count = 1
        while measure(String(repeating: "M", count: count), font: titleFont) <= topLevelAvailableWidth {
            count += 1
        }
        let boundaryText = String(repeating: "M", count: count)
        try #require(measure(boundaryText, font: titleFont) <= submenuAvailableWidth)

        let topLevelFirst = fitter.topLevelTitle(boundaryText)
        let submenuFirst = fitter.title(boundaryText)
        #expect(topLevelFirst != boundaryText)
        #expect(topLevelFirst.hasSuffix("…"))
        #expect(measure(topLevelFirst, font: titleFont) <= topLevelAvailableWidth)
        #expect(submenuFirst == boundaryText)
        #expect(fitter.topLevelTitle(boundaryText) == topLevelFirst)
        #expect(fitter.title(boundaryText) == boundaryText)
    }
}
