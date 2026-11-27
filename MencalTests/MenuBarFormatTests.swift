import Foundation
import Testing
@testable import Mencal

@Suite struct MenuBarFormatTests {
    private let london = TimeZone(identifier: "Europe/London")!
    /// Pinned, so the tests don't depend on this Mac's calendar system.
    private let gregorian = Calendar(identifier: .gregorian)
    /// Thursday 19 November 2026, 12:00 in London.
    private let thursday = Date(timeIntervalSince1970: 1_795_089_600)

    @Test(arguments: [
        ("en_GB", "Thu 19 Nov"),
        ("en_US", "Thu, Nov 19"),
    ])
    func standardFormatFollowsTheRegion(locale: String, expected: String) {
        let text = MenuBarFormat().string(for: thursday, locale: Locale(identifier: locale), calendar: gregorian, timeZone: london)
        #expect(text == expected)
    }

    @Test func everythingSwitchedOffIsEmpty() {
        var format = MenuBarFormat()
        format.weekday = .none
        format.showDay = false
        format.month = .none
        #expect(format.string(for: thursday, locale: Locale(identifier: "en_GB"), calendar: gregorian, timeZone: london).isEmpty)
    }

    @Test func customPatternIsUsedAsTyped() {
        var format = MenuBarFormat()
        format.useCustomFormat = true
        format.customFormat = "d MMMM y"
        #expect(format.string(for: thursday, locale: Locale(identifier: "en_GB"), calendar: gregorian, timeZone: london) == "19 November 2026")
    }

    @Test func sanitizingRemovesInvisibleFormattingCharacters() {
        #expect(MenuBarFormat.sanitized("EEE \u{202E}d\u{202C} MMM\u{0}") == "EEE d MMM")
    }

    @Test func sanitizingKeepsEmojiJoiners() {
        let family = "'\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}'"
        #expect(MenuBarFormat.sanitized(family) == family)
    }

    @Test func sanitizingCapsUnicodeScalarsNotCharacters() {
        // Each "á" here is two scalars: a plus a combining accent.
        let stacked = String(repeating: "a\u{0301}", count: 100)
        #expect(MenuBarFormat.sanitized(stacked).unicodeScalars.count == MenuBarFormat.maxCustomFormatLength)
    }

    @Test func blankPatternGivesNoText() {
        var format = MenuBarFormat()
        format.useCustomFormat = true
        format.customFormat = "   "
        #expect(format.string(for: thursday, locale: Locale(identifier: "en_GB"), calendar: gregorian, timeZone: london).isEmpty)
    }

    @Test func displayModesExposeExpectedCasesAndTitles() {
        #expect(MenuBarDisplayMode.allCases == [.date, .iconOnly, .nextEvent])
        #expect(String(localized: MenuBarDisplayMode.date.title) == "Date")
        #expect(String(localized: MenuBarDisplayMode.iconOnly.title) == "Icon only")
        #expect(String(localized: MenuBarDisplayMode.nextEvent.title) == "Next event")
        #expect(MenuBarFormat.standard.displayMode == .date)
        #expect(PrefDefault.displayMode == .date)
    }
}

@Suite struct SavedMenuBarFormatTests {
    @Test func unsetKeysGiveTheStandardFormat() {
        withTestDefaults { defaults in
            let format = MenuBarFormat(defaults: defaults)
            #expect(format.weekday == MenuBarFormat.standard.weekday)
            #expect(format.showDay == MenuBarFormat.standard.showDay)
            #expect(format.month == MenuBarFormat.standard.month)
            #expect(format.showYear == MenuBarFormat.standard.showYear)
            #expect(format.useCustomFormat == MenuBarFormat.standard.useCustomFormat)
            #expect(format.customFormat == MenuBarFormat.standard.customFormat)
            #expect(format.displayMode == MenuBarFormat.standard.displayMode)
        }
    }

    @Test func savedSettingsAreRead() {
        withTestDefaults { defaults in
            defaults.set("full", forKey: PrefKey.weekdayStyle)
            defaults.set(false, forKey: PrefKey.showDay)
            defaults.set("numeric", forKey: PrefKey.monthStyle)
            defaults.set(true, forKey: PrefKey.showYear)
            defaults.set(true, forKey: PrefKey.useCustomFormat)
            defaults.set("d/M", forKey: PrefKey.customFormat)
            defaults.set("nextEvent", forKey: PrefKey.displayMode)
            let format = MenuBarFormat(defaults: defaults)
            #expect(format.weekday == .full)
            #expect(!format.showDay)
            #expect(format.month == .numeric)
            #expect(format.showYear)
            #expect(format.useCustomFormat)
            #expect(format.customFormat == "d/M")
            #expect(format.displayMode == .nextEvent)

            defaults.set("iconOnly", forKey: PrefKey.displayMode)
            #expect(MenuBarFormat(defaults: defaults).displayMode == .iconOnly)
        }
    }

    @Test func anUnknownStyleOrAWrongTypeFallsBack() {
        withTestDefaults { defaults in
            defaults.set("enormous", forKey: PrefKey.weekdayStyle)
            defaults.set("yes", forKey: PrefKey.showYear)
            defaults.set(42, forKey: PrefKey.monthStyle)
            defaults.set("bogus", forKey: PrefKey.displayMode)
            let format = MenuBarFormat(defaults: defaults)
            #expect(format.weekday == MenuBarFormat.standard.weekday)
            #expect(format.showYear == MenuBarFormat.standard.showYear)
            #expect(format.month == MenuBarFormat.standard.month)
            #expect(format.displayMode == MenuBarFormat.standard.displayMode)

            defaults.set(99, forKey: PrefKey.displayMode)
            #expect(MenuBarFormat(defaults: defaults).displayMode == MenuBarFormat.standard.displayMode)
        }
    }
}

