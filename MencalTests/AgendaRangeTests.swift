import CoreGraphics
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

    @Test func returnsAllUpcomingEventsAcrossSevenDaysAndCarriesBeyondCap() {
        let today = date(calendar, 2026, 11, 20)
        var eventsByDay: [Date: DayEvents] = [:]
        var expectedTitles: [String] = []
        for offset in 1...7 {
            let day = date(calendar, 2026, 11, 20 + offset)
            let hours = offset <= 1 ? [8, 9, 10] : [10, 12]
            eventsByDay[day] = dayEvents(hours, on: day)
            expectedTitles.append(contentsOf: hours.map { "Event \($0)" })
        }

        // 2 upcoming on selected day + 15 events across 7 lookahead days -> all 15 returned.
        let groups = AgendaRange.upcomingGroups(
            mode: .upcomingWeek, selectedDay: today, today: today,
            selectedUpcomingCount: 2, eventsByDay: eventsByDay, calendar: calendar, locale: locale
        )
        #expect(groups.count == 7)
        #expect(groups.flatMap(\.events).map(\.title) == expectedTitles)
        #expect(groups.allSatisfy { $0.beyondCap == 0 })

        // Days beyond EventLayout.maxEventsPerDay carry beyondCap.
        let day1 = date(calendar, 2026, 11, 21)
        var capped = DayEvents()
        for hour in 0..<5 {
            let start = date(calendar, 2026, 11, 21, 9 + hour)
            capped.append(event(start, start.addingTimeInterval(1800), title: "Capped \(hour)"), cap: 2)
        }
        let cappedGroups = AgendaRange.upcomingGroups(
            mode: .upcomingWeek, selectedDay: today, today: today,
            selectedUpcomingCount: 0, eventsByDay: [day1: capped], calendar: calendar, locale: locale
        )
        #expect(cappedGroups.count == 1)
        #expect(cappedGroups[0].events.count == 2)
        #expect(cappedGroups[0].beyondCap == 3)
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

    // MARK: - Each occurrence once

    /// Groups `events` into today and its lookahead days the way the app does, so a multi-day
    /// event lands in every day it overlaps.
    private func eventsByDay(_ events: [CalendarEvent], today: Date, calendar: Calendar) -> [Date: DayEvents] {
        let dayStarts = [today] + AgendaRange.windowDays(after: today, calendar: calendar)
        let end = EventLayout.nextDay(after: dayStarts.last!, calendar: calendar)
        return EventLayout.group(events, dayStarts: dayStarts, end: end)
    }

    private func groups(
        _ events: [CalendarEvent],
        today: Date,
        selectedUpcomingCount: Int = 0,
        calendar: Calendar? = nil
    ) -> [AgendaRange.UpcomingDayGroup] {
        let calendar = calendar ?? self.calendar
        return AgendaRange.upcomingGroups(
            mode: .upcomingWeek, selectedDay: today, today: today,
            selectedUpcomingCount: selectedUpcomingCount,
            eventsByDay: eventsByDay(events, today: today, calendar: calendar),
            calendar: calendar, locale: locale
        )
    }

    @Test func aMultiDayAllDayEventIsListedOnceOnItsFirstLookaheadDay() {
        let today = date(calendar, 2026, 11, 20)
        let vacation = event(date(calendar, 2026, 11, 21), date(calendar, 2026, 11, 28), allDay: true, title: "Vacation")
        let dentist = event(date(calendar, 2026, 11, 23, 10), date(calendar, 2026, 11, 23, 11), title: "Dentist")
        let result = groups([vacation, dentist], today: today)
        #expect(result.map(\.day) == [date(calendar, 2026, 11, 21), date(calendar, 2026, 11, 23)])
        #expect(result.map { $0.events.map(\.title) } == [["Vacation"], ["Dentist"]])
        #expect(result.flatMap(\.events).count == 2)
    }

    @Test func aMultiDayTimedEventIsListedOnlyOnTheDayItStarts() {
        let today = date(calendar, 2026, 11, 20)
        let hotel = event(date(calendar, 2026, 11, 23, 15), date(calendar, 2026, 11, 26, 11), title: "Hotel")
        let result = groups([hotel], today: today)
        #expect(result.map(\.day) == [date(calendar, 2026, 11, 23)])
        #expect(result.map { $0.events.map(\.title) } == [["Hotel"]])
    }

    @Test func aMultiDayEventAlreadyOnTheSelectedDayIsNotRepeated() {
        let today = date(calendar, 2026, 11, 20)
        let retreat = event(date(calendar, 2026, 11, 19), date(calendar, 2026, 11, 26), allDay: true, title: "Retreat")
        let dentist = event(date(calendar, 2026, 11, 22, 10), date(calendar, 2026, 11, 22, 11), title: "Dentist")
        let result = groups([retreat, dentist], today: today, selectedUpcomingCount: 1)
        #expect(result.map(\.day) == [date(calendar, 2026, 11, 22)])
        #expect(result.map { $0.events.map(\.title) } == [["Dentist"]])
    }

    @Test func eachOccurrenceOfARepeatingEventIsStillListed() {
        let today = date(calendar, 2026, 11, 20)
        let occurrences = (21...23).map { day in
            event(date(calendar, 2026, 11, day), date(calendar, 2026, 11, day + 1), allDay: true, title: "On call", itemID: "series")
        }
        let result = groups(occurrences, today: today)
        #expect(result.map(\.day) == (21...23).map { date(calendar, 2026, 11, $0) })
        #expect(result.map { $0.events.map(\.title) } == [["On call"], ["On call"], ["On call"]])
    }

    @Test func listingAMultiDayEventOnceIncludesAllDailyEventsAcrossTheWeek() {
        let today = date(calendar, 2026, 11, 20)
        let vacation = event(date(calendar, 2026, 11, 21), date(calendar, 2026, 11, 28), allDay: true, title: "Vacation")
        let daily = (21...27).map { day in
            event(date(calendar, 2026, 11, day, 10), date(calendar, 2026, 11, day, 11), title: "Event \(day)")
        }
        let result = groups([vacation] + daily, today: today, selectedUpcomingCount: 2)
        let listed = result.flatMap(\.events).map(\.title)
        #expect(listed == ["Vacation", "Event 21", "Event 22", "Event 23", "Event 24", "Event 25", "Event 26", "Event 27"])
        #expect(result.map(\.day) == (21...27).map { date(calendar, 2026, 11, $0) })
    }

    @Test func aMultiDayEventIsListedOnceAcrossASpringForwardChange() {
        // Europe/London springs forward on Sunday 2026-03-29 (a 23-hour day).
        let today = date(calendar, 2026, 3, 27)
        let trip = event(date(calendar, 2026, 3, 28), date(calendar, 2026, 4, 1), allDay: true, title: "Trip")
        let result = groups([trip], today: today)
        #expect(result.map(\.day) == [date(calendar, 2026, 3, 28)])
        #expect(result.flatMap(\.events).count == 1)
    }

    @Test func aMultiDayEventIsListedOnceInATimeZoneEastOfUTC() {
        let tokyo = gregorian("Asia/Tokyo")
        let today = date(tokyo, 2026, 11, 20)
        let trip = event(date(tokyo, 2026, 11, 21), date(tokyo, 2026, 11, 24), allDay: true, title: "Trip")
        let result = groups([trip], today: today, calendar: tokyo)
        #expect(result.map(\.day) == [date(tokyo, 2026, 11, 21)])
        #expect(result.flatMap(\.events).count == 1)
    }

    @Test func anEventEndingAtMidnightIsNotCarriedIntoTheNextDay() {
        let today = date(calendar, 2026, 11, 20)
        let late = event(date(calendar, 2026, 11, 21, 22), date(calendar, 2026, 11, 22), title: "Late")
        let early = event(date(calendar, 2026, 11, 22, 9), date(calendar, 2026, 11, 22, 10), title: "Early")
        let result = groups([late, early], today: today)
        #expect(result.map { $0.events.map(\.title) } == [["Late"], ["Early"]])
    }

    @Test func theSameOccurrenceFromTwoReadsIsRecognized() {
        let today = date(calendar, 2026, 11, 20)
        let day1 = date(calendar, 2026, 11, 21)
        let day2 = date(calendar, 2026, 11, 22)
        let fromGrid = event(day1, date(calendar, 2026, 11, 23), allDay: true, title: "Trip", itemID: "trip")
        // The lookahead's own read of the same occurrence: equal key, different color.
        let fromLookahead = CalendarEvent(
            calendarItemIdentifier: fromGrid.calendarItemIdentifier, calendarID: fromGrid.calendarID,
            calendarTitle: fromGrid.calendarTitle, title: fromGrid.title, start: fromGrid.start, end: fromGrid.end,
            isAllDay: true, location: nil, color: CGColor(red: 1, green: 0, blue: 0, alpha: 1)
        )
        var first = DayEvents()
        first.append(fromGrid, cap: EventLayout.maxEventsPerDay)
        var second = DayEvents()
        second.append(fromLookahead, cap: EventLayout.maxEventsPerDay)
        let result = AgendaRange.upcomingGroups(
            mode: .upcomingWeek, selectedDay: today, today: today, selectedUpcomingCount: 0,
            eventsByDay: [day1: first, day2: second], calendar: calendar, locale: locale
        )
        #expect(result.map(\.day) == [day1])
    }
}
