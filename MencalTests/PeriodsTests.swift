import Foundation
import Testing
@testable import Mencal

@Suite struct PeriodsTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int = 1) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func year(_ date: Date) -> Int { calendar.component(.year, from: date) }

    @Test(arguments: [(2026, 2020), (2020, 2020), (2029, 2020), (2030, 2030)])
    func decadeStartsOnAYearEndingInZero(year: Int, start: Int) {
        #expect(self.year(Periods.decadeStart(of: date(year, 6), calendar: calendar)) == start)
    }

    @Test func decadeShowsTwelveYearsWithTheOuterTwoDimmed() {
        let today = date(2026, 11, 20)
        let items = Periods.years(around: date(2027, 3), calendar: calendar, today: today, displayedMonth: date(2028, 5))
        #expect(items.map { year($0.date) } == Array(2019...2030))
        #expect(items.filter(\.isDimmed).map { year($0.date) } == [2019, 2030])
        #expect(items.filter(\.isCurrent).map { year($0.date) } == [2026])
        #expect(items.filter(\.isSelected).map { year($0.date) } == [2028])
    }

    @Test func yearShowsTwelveMonthsMarkingTodayAndTheShownMonth() {
        let today = date(2026, 11, 20)
        let items = Periods.months(of: date(2026, 1), calendar: calendar, today: today, displayedMonth: date(2026, 3))
        #expect(items.count == 12)
        #expect(items.first?.title == "Jan")
        #expect(items.filter(\.isCurrent).map(\.id) == [10])
        #expect(items.filter(\.isSelected).map(\.id) == [2])
    }

    @Test func anotherYearHasNoCurrentMonth() {
        let items = Periods.months(of: date(2025, 1), calendar: calendar, today: date(2026, 11, 20), displayedMonth: date(2026, 11))
        #expect(items.allSatisfy { !$0.isCurrent && !$0.isSelected })
    }

    // MARK: - Eras

    private let japanese: Calendar = {
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return japanese
    }()
    private let heisei = 235, reiwa = 236

    private func japaneseDate(era: Int, year: Int, month: Int = 6, day: Int = 1) -> Date {
        japanese.date(from: DateComponents(era: era, year: year, month: month, day: day))!
    }

    private func eraYear(_ date: Date) -> String {
        "\(japanese.component(.era, from: date) == reiwa ? "R" : "H")\(japanese.component(.year, from: date))"
    }

    @Test func theJapaneseCalendarListsReiwa1BetweenHeisei31AndReiwa2() {
        let heisei30 = japaneseDate(era: heisei, year: 30)
        let years = (0...3).map { Periods.year($0, from: heisei30, calendar: japanese) }
        #expect(years.map(eraYear) == ["H30", "H31", "R1", "R2"])
        // And back again, one year at a time.
        let reiwa2 = japaneseDate(era: reiwa, year: 2)
        #expect((0...3).map { eraYear(Periods.year(-$0, from: reiwa2, calendar: japanese)) } == ["R2", "R1", "H31", "H30"])
    }

    @Test func heisei31sMonthsAreJanuaryToAprilAndReiwa1sAreMayToDecember() {
        let month = { (date: Date) in self.japanese.component(.month, from: date) }
        let heisei31 = Periods.months(of: japaneseDate(era: heisei, year: 31, month: 2), calendar: japanese,
                                      today: .distantPast, displayedMonth: .distantPast)
        #expect(heisei31.map { month($0.date) } == [1, 2, 3, 4])
        let reiwa1 = Periods.months(of: japaneseDate(era: reiwa, year: 1, month: 7), calendar: japanese,
                                    today: .distantPast, displayedMonth: .distantPast)
        #expect(reiwa1.map { month($0.date) } == [5, 6, 7, 8, 9, 10, 11, 12])
        #expect(reiwa1.first?.date == japaneseDate(era: reiwa, year: 1, month: 5, day: 1))
    }

    @Test func aJapaneseDecadeStartsAtItsErasFirstYear() {
        let reiwa8 = japaneseDate(era: reiwa, year: 8, month: 11, day: 20)
        #expect(Periods.decadeYears(of: reiwa8, calendar: japanese).map(eraYear) == (1...9).map { "R\($0)" })
        let items = Periods.years(around: reiwa8, calendar: japanese, today: reiwa8, displayedMonth: reiwa8)
        #expect(items.map { eraYear($0.date) } == ["H31"] + (1...10).map { "R\($0)" })
        #expect(items.map(\.isDimmed) == [true] + Array(repeating: false, count: 9) + [true])
        #expect(items.filter(\.isCurrent).map { eraYear($0.date) } == ["R8"])
        // The decade before is Heisei's last, cut short by Reiwa; the one after is Reiwa 10–19.
        let before = Periods.decade(-1, from: reiwa8, calendar: japanese)
        #expect(Periods.decadeYears(of: before, calendar: japanese).map(eraYear) == ["H30", "H31"])
        #expect(Periods.decadeYears(of: Periods.decade(-1, from: before, calendar: japanese), calendar: japanese).map(eraYear)
            == (20...29).map { "H\($0)" })
        let after = Periods.decade(1, from: reiwa8, calendar: japanese)
        #expect(eraYear(after) == "R18")
        #expect(Periods.decadeYears(of: after, calendar: japanese).map(eraYear) == (10...19).map { "R\($0)" })
    }

    @Test func gregorianYearsAndDecadesAreUnchanged() {
        let year = { (date: Date) in self.calendar.component(.year, from: date) }
        let items = Periods.years(around: date(2026, 6), calendar: calendar, today: date(2026, 11, 20), displayedMonth: date(2026, 11))
        #expect(items.map { year($0.date) } == Array(2019...2030))
        #expect(items.map(\.isDimmed) == [true] + Array(repeating: false, count: 10) + [true])
        #expect(year(Periods.decade(-1, from: date(2027, 3), calendar: calendar)) == 2017)
        #expect(year(Periods.decade(2, from: date(2027, 3), calendar: calendar)) == 2047)
        #expect(Periods.months(of: date(2026, 6), calendar: calendar, today: date(2026, 11, 20), displayedMonth: date(2026, 11))
            .map(\.date) == (1...12).map { date(2026, $0) })
    }

    @Test func hebrewLeapYearShowsThirteenMonths() {
        var hebrew = Calendar(identifier: .hebrew)
        hebrew.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
        // 5784 (2023–24) is a leap year.
        let leapYear = hebrew.date(from: DateComponents(year: 5784, month: 1, day: 1))!
        let items = Periods.months(of: leapYear, calendar: hebrew, today: Date.distantPast, displayedMonth: leapYear)
        #expect(items.count == 13)
        #expect(Set(items.map(\.date)).count == 13)
    }

    /// The month names match the stand-alone "LLL" template the pickers used before, in languages
    /// whose stand-alone and in-date forms differ, and in other calendars.
    @Test(arguments: ["ru_RU", "pl_PL", "cs_CZ", "uk_UA", "ja_JP", "he_IL@calendar=hebrew", "ar_SA@calendar=islamic-umalqura"])
    func monthNamesAreTheStandAloneForm(identifier: String) {
        let locale = Locale(identifier: identifier)
        var calendar = Calendar(identifier: locale.calendar.identifier)
        calendar.locale = locale
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let template = DateFormatter()
        template.calendar = calendar
        template.locale = locale
        template.timeZone = calendar.timeZone
        template.setLocalizedDateFormatFromTemplate("LLL")
        let items = Periods.months(of: Date(timeIntervalSince1970: 1_795_348_800), calendar: calendar,
                                      today: .distantPast, displayedMonth: .distantPast)
        #expect(items.map(\.title) == items.map { template.string(from: $0.date) })
    }
}
