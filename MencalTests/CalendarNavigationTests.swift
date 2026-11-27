import AppKit
import Foundation
import Testing
@testable import Mencal

/// Navigation rules checked on a fixed clock. Each test applies the results as CalendarMenuView does.
@MainActor
@Suite struct CalendarNavigationTests {
    private let calendar: Calendar = {
        var calendar = gregorian("Europe/London")
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }()

    /// The view's state, changed as the view changes it.
    private struct Shown {
        var zoom = CalendarZoom.month
        var displayedMonth: Date
        var selectedDay: Date
        var pickerDate: Date
    }

    /// The fixed clock: 20 November 2026, 10:00.
    private var now: Date { date(calendar, 2026, 11, 20, 10) }
    private var today: Date { calendar.startOfDay(for: now) }

    /// An opening, from the ticker as the menu reads it.
    private func opened() -> Shown {
        let ticker = DateTicker(center: NotificationCenter(), workspaceCenter: NotificationCenter()) { [now] in now }
        let opening = CalendarNavigation.opening(now: ticker.now, calendar: calendar)
        return Shown(displayedMonth: opening.displayedMonth, selectedDay: opening.selectedDay, pickerDate: opening.pickerDate)
    }

    private func isShowingToday(_ shown: Shown) -> Bool {
        CalendarNavigation.isShowingToday(
            zoom: shown.zoom, displayedMonth: shown.displayedMonth, selectedDay: shown.selectedDay, today: today, calendar: calendar
        )
    }

    private func step(_ shown: inout Shown, by offset: Int) -> CalendarNavigation.Step? {
        let step = CalendarNavigation.step(
            by: offset, zoom: shown.zoom, displayedMonth: shown.displayedMonth, pickerDate: shown.pickerDate, calendar: calendar
        )
        switch step {
        case .month(let month, _): shown.displayedMonth = month
        case .period(let date, _): shown.pickerDate = date
        case nil: break
        }
        return step
    }

    private func zoomOut(_ shown: inout Shown) -> Bool {
        guard let next = CalendarNavigation.zoomOut(from: shown.zoom, displayedMonth: shown.displayedMonth, pickerDate: shown.pickerDate)
        else { return false }
        shown.zoom = next.zoom
        shown.pickerDate = next.pickerDate
        return true
    }

    private func items(_ shown: Shown) -> [Periods.Item] {
        CalendarNavigation.periodItems(
            zoom: shown.zoom, pickerDate: shown.pickerDate, displayedMonth: shown.displayedMonth, today: today, calendar: calendar
        )
    }

    private func month(_ date: Date) -> Int { calendar.component(.month, from: date) }
    private func year(_ date: Date) -> Int { calendar.component(.year, from: date) }

    @Test func theMenuOpensOnThisMonth() {
        let shown = opened()
        #expect(calendar.isDate(shown.displayedMonth, equalTo: today, toGranularity: .month))
        #expect(shown.selectedDay == today)
        #expect(shown.zoom == .month)
        #expect(CalendarNavigation.title(zoom: shown.zoom, displayedMonth: shown.displayedMonth, pickerDate: shown.pickerDate, calendar: calendar)
            == today.formatted(Date.FormatStyle(locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone).month(.wide).year()))
    }

    @Test func nextMonthMovesOneMonthOn() {
        var shown = opened()
        let step = step(&shown, by: 1)
        #expect(step == .month(shown.displayedMonth, .forward))
        #expect((year(shown.displayedMonth), month(shown.displayedMonth)) == (2026, 12))
        _ = self.step(&shown, by: 1)
        #expect((year(shown.displayedMonth), month(shown.displayedMonth)) == (2027, 1))
        #expect(self.step(&shown, by: -1) == .month(shown.displayedMonth, .backward))
        #expect((year(shown.displayedMonth), month(shown.displayedMonth)) == (2026, 12))
    }

    @Test func todayIsDimmedOnThisMonthAndAvailableOnAnother() {
        var shown = opened()
        #expect(isShowingToday(shown))
        _ = step(&shown, by: 1)
        #expect(!isShowingToday(shown))
        // Another day of this month, and the pickers, make it available too.
        var otherDay = opened()
        otherDay.selectedDay = date(calendar, 2026, 11, 21)
        #expect(!isShowingToday(otherDay))
        var pickers = opened()
        _ = zoomOut(&pickers)
        #expect(!isShowingToday(pickers))
    }

    @Test func todayGoesBackToThisMonth() {
        var shown = opened()
        _ = step(&shown, by: 1)
        shown.selectedDay = date(calendar, 2026, 12, 3)
        let move = CalendarNavigation.today(today, zoom: shown.zoom, displayedMonth: shown.displayedMonth, calendar: calendar)
        // From the next month it slides back, with the grid's push.
        #expect(move.direction == .backward)
        #expect(move.changesGrid)
        (shown.displayedMonth, shown.selectedDay, shown.zoom) = (today, today, .month)
        #expect(isShowingToday(shown))
        // Within this month only the selection moves; from the pickers the grid comes back.
        let sameMonth = CalendarNavigation.today(today, zoom: .month, displayedMonth: today, calendar: calendar)
        #expect(!sameMonth.changesGrid)
        #expect(CalendarNavigation.today(today, zoom: .year, displayedMonth: today, calendar: calendar).changesGrid)
        #expect(CalendarNavigation.today(today, zoom: .month, displayedMonth: date(calendar, 2026, 10, 1), calendar: calendar).direction == .forward)
    }

    @Test func clickingTheMonthsNameShowsTheMonths() {
        var shown = opened()
        _ = step(&shown, by: 2)
        #expect(zoomOut(&shown))
        #expect(shown.zoom == .year)
        // The pickers open on the shown month's year.
        #expect(year(shown.pickerDate) == 2027)
        let months = items(shown)
        #expect(months.count == 12)
        #expect(months.filter(\.isSelected).map { month($0.date) } == [1])
        #expect(months.filter(\.isCurrent).isEmpty)
        #expect(CalendarNavigation.title(zoom: shown.zoom, displayedMonth: shown.displayedMonth, pickerDate: shown.pickerDate, calendar: calendar)
            == shown.pickerDate.formatted(Date.FormatStyle(locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone).year()))
    }

    @Test func clickingItAgainShowsTheYears() {
        var shown = opened()
        _ = zoomOut(&shown)
        #expect(zoomOut(&shown))
        #expect(shown.zoom == .decade)
        let years = items(shown)
        #expect(years.map { year($0.date) } == Array(2019...2030))
        #expect(years.filter(\.isCurrent).map { year($0.date) } == [2026])
        // There's nothing further out.
        #expect(!zoomOut(&shown))
        #expect(shown.zoom == .decade)
    }

    @Test func theArrowsMoveByAYearOrADecadeInThePickers() {
        var shown = opened()
        _ = zoomOut(&shown)
        #expect(step(&shown, by: 1) == .period(shown.pickerDate, .forward))
        #expect(year(shown.pickerDate) == 2027)
        // Browsing the pickers doesn't move the month grid.
        #expect(month(shown.displayedMonth) == 11 && year(shown.displayedMonth) == 2026)
        _ = zoomOut(&shown)
        #expect(step(&shown, by: -1) == .period(shown.pickerDate, .backward))
        #expect(year(shown.pickerDate) == 2017)
    }

    @Test func pickingAYearShowsItsMonthsAndPickingAMonthOpensIt() throws {
        var shown = opened()
        _ = zoomOut(&shown)
        _ = zoomOut(&shown)
        let year2028 = try #require(items(shown).first { year($0.date) == 2028 })
        #expect(CalendarNavigation.choose(year2028, zoom: .decade, displayedMonth: shown.displayedMonth) == .year(year2028.date))
        (shown.pickerDate, shown.zoom) = (year2028.date, .year)
        let march = try #require(items(shown).first { month($0.date) == 3 })
        #expect(CalendarNavigation.choose(march, zoom: .year, displayedMonth: shown.displayedMonth) == .month(march.date, .forward))
        // An earlier month comes in from the other side.
        let earlier = Periods.Item(id: 0, date: date(calendar, 2025, 3, 1), title: "", isCurrent: false, isSelected: false,
                                   isDimmed: false, accessibilityLabel: "")
        #expect(CalendarNavigation.choose(earlier, zoom: .year, displayedMonth: shown.displayedMonth) == .month(earlier.date, .backward))
    }

    // MARK: - The pickers' titles

    private func title(_ zoom: CalendarZoom, picker: Date) -> String {
        CalendarNavigation.title(zoom: zoom, displayedMonth: now, pickerDate: picker, calendar: calendar)
    }

    @Test func theYearPickersTitleIsTheYear() {
        #expect(title(.year, picker: date(calendar, 2027, 6, 1)) == "2027")
    }

    @Test func theDecadesTitleIsARangeInTheRegionsFormat() throws {
        // The decade's first and last years, joined by the region's own range separator.
        let decade = title(.decade, picker: date(calendar, 2026, 6, 1))
        let match = try #require(decade.wholeMatch(of: /2020(\D+)2029/), "\(decade)")
        #expect(!match.1.isEmpty)
    }

    @Test func theJapaneseDecadeTitleReadsReiwa1To9() {
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let reiwa = { (year: Int) in japanese.date(from: DateComponents(era: 236, year: year, month: 1, day: 1))! }
        let reiwa1 = japanese.date(from: DateComponents(era: 236, year: 1, month: 5, day: 1))!
        let title = CalendarNavigation.title(zoom: .decade, displayedMonth: reiwa(8), pickerDate: reiwa(8), calendar: japanese)
        let range = Date.IntervalFormatStyle(locale: japanese.locale ?? .autoupdatingCurrent, calendar: japanese, timeZone: japanese.timeZone).year()
        #expect(title == (reiwa1..<reiwa(9)).formatted(range))
        // Not the decade that spanned two eras ("30 Heisei – 9 Reiwa").
        let heisei30 = japanese.date(from: DateComponents(era: 235, year: 30, month: 1, day: 1))!
        #expect(title != (heisei30..<reiwa(9)).formatted(range))
    }

    @Test func titleUsesTheCalendarsLocale() {
        var french = calendar
        french.locale = Locale(identifier: "fr_FR")
        let monthTitle = CalendarNavigation.title(zoom: .month, displayedMonth: now, pickerDate: now, calendar: french)
        #expect(monthTitle == now.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR"), calendar: french, timeZone: french.timeZone).month(.wide).year()))

        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        japanese.locale = Locale(identifier: "ja_JP")
        let reiwa8 = japanese.date(from: DateComponents(era: 236, year: 8, month: 5, day: 1))!
        let reiwa1 = japanese.date(from: DateComponents(era: 236, year: 1, month: 5, day: 1))!
        let reiwa9 = japanese.date(from: DateComponents(era: 236, year: 9, month: 1, day: 1))!
        let yearTitle = CalendarNavigation.title(zoom: .year, displayedMonth: reiwa8, pickerDate: reiwa8, calendar: japanese)
        #expect(yearTitle == reiwa8.formatted(Date.FormatStyle(locale: Locale(identifier: "ja_JP"), calendar: japanese, timeZone: japanese.timeZone).year()))
        let decadeTitle = CalendarNavigation.title(zoom: .decade, displayedMonth: reiwa8, pickerDate: reiwa8, calendar: japanese)
        #expect(decadeTitle == (reiwa1..<reiwa9).formatted(Date.IntervalFormatStyle(locale: Locale(identifier: "ja_JP"), calendar: japanese, timeZone: japanese.timeZone).year()))
    }

    @Test func steppingADecadeBackFromReiwaShowsHeiseisLastYears() {
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let reiwa5 = japanese.date(from: DateComponents(era: 236, year: 5, month: 1, day: 1))!
        guard case let .period(date, direction)? = CalendarNavigation.step(
            by: -1, zoom: .decade, displayedMonth: reiwa5, pickerDate: reiwa5, calendar: japanese
        ) else { Issue.record("no step"); return }
        #expect(direction == .backward)
        // Heisei 30–31: there's no Heisei year ending in 5 in it, so its last.
        #expect(japanese.component(.era, from: date) == 235 && japanese.component(.year, from: date) == 31)
    }

    // MARK: - A new day while open

    private func follows(_ shown: Shown, oldToday: Date) -> Bool {
        CalendarNavigation.followsNewDay(oldToday: oldToday, zoom: shown.zoom, displayedMonth: shown.displayedMonth,
                                         selectedDay: shown.selectedDay, calendar: calendar)
    }

    @Test func atMidnightACalendarShowingTodayFollowsToTheNewDay() {
        #expect(follows(opened(), oldToday: today))
    }

    @Test func atMidnightABrowsedMonthASelectionOrThePickersStay() {
        var browsed = opened()
        _ = step(&browsed, by: 1)
        #expect(!follows(browsed, oldToday: today))
        var selected = opened()
        selected.selectedDay = date(calendar, 2026, 11, 12)
        #expect(!follows(selected, oldToday: today))
        var pickers = opened()
        _ = zoomOut(&pickers)
        #expect(!follows(pickers, oldToday: today))
    }

    @Test func aNewDayInTheNextMonthMovesTheGridWhenTodayWasShown() {
        // 30 November, shown and selected; midnight brings 1 December.
        let lastDay = date(calendar, 2026, 11, 30)
        let shown = Shown(displayedMonth: lastDay, selectedDay: lastDay, pickerDate: lastDay)
        #expect(follows(shown, oldToday: lastDay))
        let move = CalendarNavigation.today(date(calendar, 2026, 12, 1), zoom: .month, displayedMonth: lastDay, calendar: calendar)
        #expect(move.changesGrid && move.direction == .forward)
    }
}
