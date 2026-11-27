import Foundation
import Testing
@testable import Mencal

@MainActor
@Suite struct AgendaRangeTests {
    private let calendar = gregorian("Europe/London")
    private let locale = Locale(identifier: "en_GB")

    private func dayEvents(_ hours: [Int], on day: Date) -> DayEvents {
        var bucket = DayEvents()
        for hour in hours {
            let start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
            let end = calendar.date(byAdding: .hour, value: 1, to: start)!
            bucket.append(event(start, end, title: "Event \(hour)"), cap: EventLayout.maxEventsPerDay)
        }
        return bucket
    }

    @Test func defaultsAndPreferenceKeys() {
        #expect(PrefKey.agendaRange == "calendar.agendaRange")
        #expect(PrefDefault.agendaRange == .selectedDay)
        #expect(AgendaRangeMode.allCases == [.selectedDay, .upcomingWeek])
    }

    @Test func windowDaysReturnsSevenConsecutiveDaysAfterSelectedDayIncludingAcrossMonthEndAndDST() {
        let endOfMarch = date(calendar, 2026, 3, 28)
        let days = AgendaRange.windowDays(after: endOfMarch, calendar: calendar)
        #expect(days.count == 7)
        // Europe/London springs forward on Sunday 2026-03-29; all entries must still be starts of day.
        #expect(days == [
            date(calendar, 2026, 3, 29),
            date(calendar, 2026, 3, 30),
            date(calendar, 2026, 3, 31),
            date(calendar, 2026, 4, 1),
            date(calendar, 2026, 4, 2),
            date(calendar, 2026, 4, 3),
            date(calendar, 2026, 4, 4),
        ])
    }

    @Test func missingIntervalIsNilWhenGridCoversEntireWindow() {
        let selected = date(calendar, 2026, 3, 20)
        let window = AgendaRange.windowDays(after: selected, calendar: calendar)
        let grid = DateInterval(start: date(calendar, 2026, 2, 23), end: date(calendar, 2026, 4, 6))
        #expect(AgendaRange.missingInterval(for: window, coveredBy: grid, calendar: calendar) == nil)
    }

    @Test func missingIntervalIncludesGridEndDayWhenCrossingMonthEnd() {
        // March 2026 grid runs Feb 23 .. Apr 5 (half-open end Apr 6 00:00).
        let selected = date(calendar, 2026, 3, 31)
        let window = AgendaRange.windowDays(after: selected, calendar: calendar)
        let grid = DateInterval(start: date(calendar, 2026, 2, 23), end: date(calendar, 2026, 4, 6))
        let missing = AgendaRange.missingInterval(for: window, coveredBy: grid, calendar: calendar)
        // Apr 6 (equal to grid.end) and Apr 7 are outside [Feb 23, Apr 6).
        #expect(missing == DateInterval(start: date(calendar, 2026, 4, 6), end: date(calendar, 2026, 4, 8)))
    }

    @Test func missingIntervalCoversFullWindowWhenUncovered() {
        let selected = date(calendar, 2026, 3, 31)
        let window = AgendaRange.windowDays(after: selected, calendar: calendar)
        #expect(
            AgendaRange.missingInterval(for: window, coveredBy: nil, calendar: calendar)
                == DateInterval(start: date(calendar, 2026, 4, 1), end: date(calendar, 2026, 4, 8))
        )
        #expect(AgendaRange.missingInterval(for: [], coveredBy: nil, calendar: calendar) == nil)
    }

    @Test func selectedDayModeAndPastDaysNeverLookAhead() {
        let today = date(calendar, 2026, 11, 20)
        let tomorrow = date(calendar, 2026, 11, 21)
        let yesterday = date(calendar, 2026, 11, 19)
        let eventsByDay = [tomorrow: dayEvents([10], on: tomorrow)]

        #expect(AgendaRange.upcomingGroups(
            mode: .selectedDay, selectedDay: today, today: today,
            selectedUpcomingCount: 0, eventsByDay: eventsByDay, calendar: calendar, locale: locale
        ).isEmpty)

        #expect(AgendaRange.upcomingGroups(
            mode: .upcomingWeek, selectedDay: yesterday, today: today,
            selectedUpcomingCount: 0, eventsByDay: eventsByDay, calendar: calendar, locale: locale
        ).isEmpty)

        #expect(AgendaRange.upcomingGroups(
            mode: .upcomingWeek, selectedDay: tomorrow, today: today,
            selectedUpcomingCount: 0, eventsByDay: eventsByDay, calendar: calendar, locale: locale
        ).isEmpty)
    }

    @Test func moreThanTwoSelectedUpcomingEventsSuppressesLookahead() {
        let today = date(calendar, 2026, 11, 20)
        let tomorrow = date(calendar, 2026, 11, 21)
        let eventsByDay = [tomorrow: dayEvents([10], on: tomorrow)]

        #expect(AgendaRange.upcomingGroups(
            mode: .upcomingWeek, selectedDay: today, today: today,
            selectedUpcomingCount: 3, eventsByDay: eventsByDay, calendar: calendar, locale: locale
        ).isEmpty)
    }

    @Test func skipsEmptyDaysStopsAtSevenDaysAndFormatsHeaders() {
        let today = date(calendar, 2026, 12, 29)
        let dec30 = date(calendar, 2026, 12, 30)
        let jan2 = date(calendar, 2027, 1, 2)
        let jan5 = date(calendar, 2027, 1, 5) // 7 days after Dec 29
        let jan6 = date(calendar, 2027, 1, 6) // 8 days after Dec 29 (outside 7-day window)

        let eventsByDay = [
            dec30: dayEvents([9], on: dec30),
            jan2: dayEvents([11, 14], on: jan2),
            jan5: dayEvents([15], on: jan5),
            jan6: dayEvents([16], on: jan6),
        ]

        let groups = AgendaRange.upcomingGroups(
            mode: .upcomingWeek, selectedDay: today, today: today,
            selectedUpcomingCount: 1, eventsByDay: eventsByDay, calendar: calendar, locale: locale
        )
        #expect(groups.map(\.day) == [dec30, jan2, jan5])
        #expect(groups[0].title.hasPrefix("Tomorrow Wednesday 30 December"))
        #expect(groups[1].title == "Saturday, 2 January 2027")
        #expect(groups[2].title == "Tuesday, 5 January 2027")
    }

    @Test func capsCombinedEventsAtEightIncludingSelectedDay() {
        let today = date(calendar, 2026, 11, 20)
        let day1 = date(calendar, 2026, 11, 21)
        let day2 = date(calendar, 2026, 11, 22)
        let day3 = date(calendar, 2026, 11, 23)

        let eventsByDay = [
            day1: dayEvents([8, 9, 10, 11], on: day1),
            day2: dayEvents([12, 13, 14, 15], on: day2),
            day3: dayEvents([16], on: day3),
        ]

        // 2 upcoming on selected day -> at most 6 events across lookahead groups (4 on day1 + 2 on day2).
        let groups = AgendaRange.upcomingGroups(
            mode: .upcomingWeek, selectedDay: today, today: today,
            selectedUpcomingCount: 2, eventsByDay: eventsByDay, calendar: calendar, locale: locale
        )
        #expect(groups.map(\.day) == [day1, day2])
        #expect(groups[0].events.count == 4)
        #expect(groups[1].events.count == 2)
    }

    @Test func syncUpcomingExpandedExpandsOnUpcomingWeekAndLeavesSelectedDayUnchanged() {
        withTestDefaults { defaults in
            defaults.set(false, forKey: PrefKey.upcomingExpanded)
            AgendaRange.syncUpcomingExpanded(for: .selectedDay, defaults: defaults)
            #expect(defaults.object(forKey: PrefKey.upcomingExpanded) as? Bool == false)

            AgendaRange.syncUpcomingExpanded(for: .upcomingWeek, defaults: defaults)
            #expect(defaults.object(forKey: PrefKey.upcomingExpanded) as? Bool == true)

            AgendaRange.syncUpcomingExpanded(for: .selectedDay, defaults: defaults)
            #expect(defaults.object(forKey: PrefKey.upcomingExpanded) as? Bool == true)
        }
    }
}
