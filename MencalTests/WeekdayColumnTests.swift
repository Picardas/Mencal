import Foundation
import Testing
@testable import Mencal

/// "The week starts on the region's first weekday": the grid's first column, per region, and the
/// Settings override.
@MainActor
@Suite struct WeekdayColumnTests {
    private func firstColumn(_ localeID: String, firstWeekday: Int = 0) -> String {
        let region = Locale(identifier: localeID).calendar
        let calendar = Calendar.mencal(firstWeekday: firstWeekday, base: region)
        let first = EventLayout.columnWeekdays(calendar: calendar)[0]
        return calendar.standaloneWeekdaySymbols[first - 1]
    }

    @Test(arguments: [("en_GB", "Monday"), ("en_US", "Sunday"), ("de_DE", "Montag")])
    func theWeekStartsOnTheRegionsFirstWeekday(locale: String, weekday: String) {
        #expect(firstColumn(locale) == weekday)
    }

    @Test func settingsCanStartTheWeekOnAnotherDay() {
        #expect(firstColumn("en_GB", firstWeekday: 1) == "Sunday")
        #expect(firstColumn("en_US", firstWeekday: 7) == "Saturday")
    }

    @Test func theColumnsRunThroughTheWeekOnce() {
        let calendar = Calendar.mencal(firstWeekday: 4, base: Locale(identifier: "en_GB").calendar)
        #expect(EventLayout.columnWeekdays(calendar: calendar) == [4, 5, 6, 7, 1, 2, 3])
    }
}
