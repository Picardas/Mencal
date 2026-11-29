import Foundation
import Testing
@testable import Mencal

/// Dates in the user's language and calendar while Mencal's own words stay English: macOS does
/// this when the app allows mixed localizations (Config/Mencal-Info.plist), which makes `Locale.current`
/// the user's full locale. These pin locales to check Mencal's own formats under it.
@Suite struct LocalDatesTests {
    @Test func theAppAllowsMixedLocalizations() throws {
        // Inside Mencal.app this is the built app's Info.plist; elsewhere (the SwiftPM harness),
        // the source one it's built from.
        let info: [String: Any]
        if Bundle.main.bundleURL.pathExtension == "app" {
            info = Bundle.main.infoDictionary ?? [:]
        } else {
            let source = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Config/Mencal-Info.plist")
            let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: source), format: nil)
            info = try #require(plist as? [String: Any])
        }
        #expect(info["CFBundleAllowMixedLocalizations"] as? Bool == true)
    }

    private static let noonUTC = Date(timeIntervalSince1970: 1_795_348_800)  // 2026-11-22 12:00 UTC

    private func calendar(_ identifier: String) -> (Calendar, Locale) {
        let locale = Locale(identifier: identifier)
        var calendar = Calendar(identifier: locale.calendar.identifier)
        calendar.locale = locale
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return (calendar, locale)
    }

    @Test(arguments: [("en_GB", "Sun 22 Nov"), ("en_US", "Sun, Nov 22"), ("de_DE", "So. 22. Nov.")])
    func theMenuBarDateFollowsTheLanguage(identifier: String, expected: String) {
        let (calendar, locale) = calendar(identifier)
        #expect(MenuBarFormat.standard.string(for: Self.noonUTC, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                == expected)
    }

    /// The grid shows only the number (as Calendar.app does) in the locale's digits; Japanese
    /// `.day()` would add 日, which doesn't fit the circle.
    @Test(arguments: [("ja_JP@calendar=japanese", "22"), ("ar_SA@calendar=islamic-umalqura", "١٢"), ("he_IL@calendar=hebrew", "12")])
    func dayNumbersAreOnlyTheNumber(identifier: String, expected: String) {
        let (calendar, locale) = calendar(identifier)
        let style = Date.VerbatimFormatStyle(
            format: "\(day: .defaultDigits)", locale: locale, timeZone: calendar.timeZone, calendar: calendar
        )
        #expect(Self.noonUTC.formatted(style) == expected)
    }

    @Test func eventTimesUseTheLocalesDigits() {
        let (calendar, locale) = calendar("ar_SA@calendar=islamic-umalqura")
        let day = calendar.startOfDay(for: Self.noonUTC)
        let text = EventLayout.timeText(for: event(day.addingTimeInterval(-3600), Self.noonUTC), on: day, calendar: calendar, locale: locale)
        #expect(text.contains("١٢"))
    }
}
