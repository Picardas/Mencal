import CoreGraphics
import Foundation
import Testing
@testable import Mencal

/// The first day from 2024 on where midnight doesn't exist (clocks jump
/// from 23:59 to 01:00), in the calendar's time zone.
private func skippedMidnightDay(_ calendar: Calendar) -> Date? {
    var day = date(calendar, 2024, 1, 1)
    for _ in 0..<(366 * 3) {
        let start = calendar.startOfDay(for: day)
        if calendar.component(.hour, from: start) != 0 { return start }
        day = EventLayout.nextDay(after: start, calendar: calendar)
    }
    return nil
}

@Suite struct GridDaysTests {
    @Test func monthGridStartsOnTheFirstWeekdayAndCoversTheMonth() {
        let calendar = gregorian("Europe/London", firstWeekday: 2) // Monday
        let days = EventLayout.gridDays(for: date(calendar, 2026, 11, 15), calendar: calendar)
        #expect(days.count == 42)
        #expect(days.first == date(calendar, 2026, 10, 26)) // a Monday
        #expect(days.contains(date(calendar, 2026, 11, 1)))
        #expect(days.contains(date(calendar, 2026, 11, 30)))
    }

    @Test func daysAreConsecutiveStartsOfDayAcrossASkippedMidnight() throws {
        let calendar = gregorian("America/Santiago")
        let skipped = try #require(skippedMidnightDay(calendar))
        let days = EventLayout.gridDays(for: skipped, calendar: calendar)
        #expect(days.count == 42)
        #expect(days.contains(skipped))
        for (day, next) in zip(days, days.dropFirst()) {
            #expect(day == calendar.startOfDay(for: day))
            #expect(next == EventLayout.nextDay(after: day, calendar: calendar))
        }
    }
}

@Suite struct WeekNumberTests {
    /// A US-style region: weeks start on Sunday, week 1 contains 1 January.
    private var usRegion: Calendar {
        var calendar = gregorian("America/New_York", firstWeekday: 1)
        calendar.minimumDaysInFirstWeek = 1
        return calendar
    }

    /// An ISO-style region: weeks start on Monday, week 1 has 4+ days.
    private var isoRegion: Calendar {
        var calendar = gregorian("Europe/London", firstWeekday: 2)
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    @Test func rowsFollowTheRegionsWeeksWhenTheStartDayIsOverridden() {
        let region = usRegion
        var overridden = region
        overridden.firstWeekday = 2 // "Week starts on" Monday
        let rows = EventLayout.gridDays(for: date(region, 2027, 1, 15), calendar: overridden)
        // First row: Mon 28 Dec 2026 – Sun 3 Jan 2027. Its region-start day
        // is Sunday 3 Jan, which the US region counts as week 2 of 2027.
        let first = EventLayout.weekNumber(ofRow: rows[0..<7], regionCalendar: region)
        #expect(first == region.component(.weekOfYear, from: date(region, 2027, 1, 3)))
        #expect(first == 2)
    }

    @Test func rowsMatchTheRegionWhenNotOverridden() {
        let region = isoRegion
        let rows = EventLayout.gridDays(for: date(region, 2027, 1, 15), calendar: region)
        for start in stride(from: 0, to: 42, by: 7) {
            let expected = region.component(.weekOfYear, from: rows[start])
            #expect(EventLayout.weekNumber(ofRow: rows[start..<start + 7], regionCalendar: region) == expected)
        }
        // 28 Dec 2026 is in ISO week 53 of 2026.
        #expect(EventLayout.weekNumber(ofRow: rows[0..<7], regionCalendar: region) == 53)
    }
}

@Suite struct GroupingTests {
    let calendar = gregorian("Europe/London")

    private func days(from start: Date, count: Int) -> [Date] {
        var result = [start]
        while result.count < count {
            result.append(EventLayout.nextDay(after: result.last!, calendar: calendar))
        }
        return result
    }

    @Test func multiDayEventAppearsOnEachDayItOverlaps() {
        let grid = days(from: date(calendar, 2026, 11, 16), count: 7)
        let end = EventLayout.nextDay(after: grid.last!, calendar: calendar)
        let hackathon = event(date(calendar, 2026, 11, 17, 15), date(calendar, 2026, 11, 19, 11))
        let grouped = EventLayout.group([hackathon], dayStarts: grid, end: end)
        #expect(grouped.keys.sorted() == [grid[1], grid[2], grid[3]])
    }

    @Test func eventEndingAtMidnightStaysOnItsDay() {
        let grid = days(from: date(calendar, 2026, 11, 16), count: 3)
        let end = EventLayout.nextDay(after: grid.last!, calendar: calendar)
        let late = event(date(calendar, 2026, 11, 16, 22), date(calendar, 2026, 11, 17))
        let grouped = EventLayout.group([late], dayStarts: grid, end: end)
        #expect(grouped.keys.sorted() == [grid[0]])
    }

    @Test func zeroLengthEventAtMidnightBelongsToThatDay() {
        let grid = days(from: date(calendar, 2026, 11, 16), count: 3)
        let end = EventLayout.nextDay(after: grid.last!, calendar: calendar)
        let reminder = event(grid[1], grid[1])
        let grouped = EventLayout.group([reminder], dayStarts: grid, end: end)
        #expect(grouped.keys.sorted() == [grid[1]])
    }

    @Test func eventsOutsideTheGridAreIgnored() {
        let grid = days(from: date(calendar, 2026, 11, 16), count: 3)
        let end = EventLayout.nextDay(after: grid.last!, calendar: calendar)
        let before = event(date(calendar, 2026, 11, 10, 9), date(calendar, 2026, 11, 10, 10))
        let after = event(end, end.addingTimeInterval(3600))
        #expect(EventLayout.group([before, after], dayStarts: grid, end: end).isEmpty)
    }

    @Test func eachDayIsCappedButKeepsItsFullCount() throws {
        let grid = days(from: date(calendar, 2026, 11, 16), count: 1)
        let end = EventLayout.nextDay(after: grid[0], calendar: calendar)
        let events = (0..<5).map { _ in event(date(calendar, 2026, 11, 16, 9), date(calendar, 2026, 11, 16, 10)) }
        let day = try #require(EventLayout.group(events, dayStarts: grid, end: end, cap: 3)[grid[0]])
        #expect(day.events.count == 3)
        #expect(day.count == 5)
    }

    @Test func spanningEventsOnASkippedMidnightLandOnGridDays() throws {
        let santiago = gregorian("America/Santiago")
        let skipped = try #require(skippedMidnightDay(santiago))
        let grid = EventLayout.gridDays(for: skipped, calendar: santiago)
        let end = EventLayout.nextDay(after: grid.last!, calendar: santiago)
        let trip = event(grid[0], grid[41], allDay: true)
        let grouped = EventLayout.group([trip], dayStarts: grid, end: end)
        #expect(Set(grouped.keys).isSubset(of: Set(grid)))
        #expect(grouped.count == 41)
    }
}

@Suite struct DayTextTests {
    @Test func tomorrowIsOneDayAwayEvenAfterASkippedMidnight() throws {
        let calendar = gregorian("America/Santiago")
        let before = try #require(calendar.date(byAdding: .day, value: -1, to: skippedMidnightDay(calendar)!))
        let today = calendar.startOfDay(for: before)
        let tomorrow = EventLayout.nextDay(after: today, calendar: calendar)
        #expect(EventLayout.dayOffset(from: today, to: tomorrow, calendar: calendar) == 1)
        // The skipped-midnight day itself is only 23 hours long.
        let after = EventLayout.nextDay(after: tomorrow, calendar: calendar)
        #expect(EventLayout.dayOffset(from: tomorrow, to: after, calendar: calendar) == 1)
    }

    @Test func eventEndingAtMidnightShowsJustTimes() {
        let calendar = gregorian("Europe/London")
        let day = date(calendar, 2026, 11, 20)
        let late = event(date(calendar, 2026, 11, 20, 22), date(calendar, 2026, 11, 21))
        let locale = Locale(identifier: "en_GB")
        let text = EventLayout.timeText(for: late, on: day, calendar: calendar, locale: locale)
        let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        // Just the two times, no dates (the locale decides "0:00" vs "00:00").
        #expect(text == "\(late.start.formatted(time)) – \(late.end.formatted(time))")
    }

    @Test func timedEventFillingTheDaySaysAllDay() {
        let calendar = gregorian("Europe/London")
        let day = date(calendar, 2026, 11, 20)
        let wholeDay = event(day, date(calendar, 2026, 11, 21))
        #expect(EventLayout.timeText(for: wholeDay, on: day, calendar: calendar) == String(localized: "All-day"))
    }

    @Test func singleAllDayEventSaysAllDay() {
        let calendar = gregorian("Europe/London")
        let day = date(calendar, 2026, 11, 20)
        let birthday = event(day, date(calendar, 2026, 11, 20, 23, 59), allDay: true)
        #expect(EventLayout.timeText(for: birthday, on: day, calendar: calendar) == String(localized: "All-day"))
    }
}

@Suite struct EventRowTextTests {
    @Test func subtitleIsTheTimeThenTheLocation() {
        let lines = EventLayout.subtitleLines(time: "09:00 – 09:15", location: "Huddle room", calendarTitle: "Work", namesCalendar: false)
        #expect(lines == ["09:00 – 09:15", "Huddle room"])
    }

    @Test(arguments: [nil, ""] as [String?])
    func noLocationGivesOneLine(location: String?) {
        let lines = EventLayout.subtitleLines(time: "09:00 – 09:15", location: location, calendarTitle: "Work", namesCalendar: false)
        #expect(lines == ["09:00 – 09:15"])
    }

    @Test func differentiateWithoutColorNamesTheCalendarOnTheTimeLine() {
        let lines = EventLayout.subtitleLines(time: "09:00 – 09:15", location: "Huddle room", calendarTitle: "Work", namesCalendar: true)
        #expect(lines == ["09:00 – 09:15 · Work", "Huddle room"])
    }

    @Test func anUnnamedCalendarAddsNothingToTheTimeLine() {
        let lines = EventLayout.subtitleLines(time: "All-day", location: nil, calendarTitle: "", namesCalendar: true)
        #expect(lines == ["All-day"])
    }
}

@Suite struct DayEventsTests {
    let calendar = gregorian("Europe/London")

    @Test func allDayAndTimedEventsAreCappedSeparately() throws {
        let day = date(calendar, 2026, 11, 20)
        let next = EventLayout.nextDay(after: day, calendar: calendar)
        let spam = (0..<5).map { _ in event(day, next, allDay: true) }
        let meetings = (0..<2).map { _ in event(date(calendar, 2026, 11, 20, 9), date(calendar, 2026, 11, 20, 10)) }
        let grouped = try #require(EventLayout.group(spam + meetings, dayStarts: [day], end: next, cap: 3)[day])
        #expect(grouped.allDay.count == 3)
        #expect(grouped.timed.count == 2)
        #expect(grouped.count == 7)
        // All-day first, as displayed.
        #expect(grouped.events.prefix(3).allSatisfy { $0.isAllDay })
    }

    @Test func zeroLengthEventAtTheGridsFirstMidnightIsKept() {
        let grid = EventLayout.gridDays(for: date(calendar, 2026, 11, 15), calendar: calendar)
        let end = EventLayout.nextDay(after: grid.last!, calendar: calendar)
        let reminder = event(grid[0], grid[0])
        #expect(EventLayout.group([reminder], dayStarts: grid, end: end).keys.sorted() == [grid[0]])
    }

    @Test func displayOrderIsTheSameWhateverTheReadOrder() {
        let start = date(calendar, 2026, 11, 20, 9)
        let end = date(calendar, 2026, 11, 20, 10)
        let events = (0..<20).map { event(start, end, title: "Standup", itemID: "e\($0)", calendarID: "c\($0 % 3)") }
        let sorted = events.sorted(by: CalendarStore.displayOrder)
        for _ in 0..<10 {
            #expect(events.shuffled().sorted(by: CalendarStore.displayOrder) == sorted)
        }
    }

    @Test func dotColorsGiveAllDayOnlyCalendarsLowestPriority() throws {
        let day = date(calendar, 2026, 11, 20)
        let next = EventLayout.nextDay(after: day, calendar: calendar)
        let workBlue = CGColor(red: 0.1, green: 0.5, blue: 1, alpha: 1)
        let teamGreen = CGColor(red: 0.2, green: 0.8, blue: 0.3, alpha: 1)
        let personalOrange = CGColor(red: 1, green: 0.6, blue: 0, alpha: 1)
        let holidayPurple = CGColor(red: 0.7, green: 0.3, blue: 0.9, alpha: 1)

        func item(id: String, calID: String, color: CGColor, start: Date, end: Date, allDay: Bool = false) -> CalendarEvent {
            CalendarEvent(
                calendarItemIdentifier: id,
                calendarID: calID,
                calendarTitle: calID,
                title: id,
                start: start,
                end: end,
                isAllDay: allDay,
                location: nil,
                color: color
            )
        }

        let holiday = item(id: "holiday", calID: "holidays", color: holidayPurple, start: day, end: next, allDay: true)
        let timed1 = item(id: "t1", calID: "work", color: workBlue, start: date(calendar, 2026, 11, 20, 9), end: date(calendar, 2026, 11, 20, 10))
        let timed2 = item(id: "t2", calID: "team", color: teamGreen, start: date(calendar, 2026, 11, 20, 11), end: date(calendar, 2026, 11, 20, 12))
        let timed3 = item(id: "t3", calID: "personal", color: personalOrange, start: date(calendar, 2026, 11, 20, 14), end: date(calendar, 2026, 11, 20, 15))
        let workAllDay = item(id: "w-allday", calID: "work", color: workBlue, start: day, end: next, allDay: true)
        let multiDayTimed = item(
            id: "conf",
            calID: "personal",
            color: personalOrange,
            start: date(calendar, 2026, 11, 19, 9),
            end: date(calendar, 2026, 11, 21, 17)
        )

        // Timed calendar dot comes before all-day-only calendar dot.
        let oneTimedOneHoliday = try #require(EventLayout.group([holiday, timed1], dayStarts: [day], end: next)[day])
        #expect(oneTimedOneHoliday.dotColors(in: calendar) == [workBlue, holidayPurple])

        // 3 timed calendars take all 3 dot slots; the all-day-only calendar is dropped.
        let threeTimedOneHoliday = try #require(
            EventLayout.group([holiday, timed1, timed2, timed3], dayStarts: [day], end: next)[day]
        )
        #expect(threeTimedOneHoliday.dotColors(in: calendar) == [workBlue, teamGreen, personalOrange])

        // Calendar with both an all-day and timed event keeps timed priority ahead of all-day-only without duplicating.
        let mixedPlusHoliday = try #require(
            EventLayout.group([holiday, workAllDay, timed1], dayStarts: [day], end: next)[day]
        )
        #expect(mixedPlusHoliday.dotColors(in: calendar) == [workBlue, holidayPurple])

        // Multi-day (>= 24h) timed event ranks below short timed events.
        let shortPlusMultiDay = try #require(
            EventLayout.group([multiDayTimed, timed1, holiday], dayStarts: [day], end: next)[day]
        )
        #expect(shortPlusMultiDay.dotColors(in: calendar) == [workBlue, personalOrange, holidayPurple])

        // Day with only an all-day event still displays its dot.
        let onlyHoliday = try #require(EventLayout.group([holiday], dayStarts: [day], end: next)[day])
        #expect(onlyHoliday.dotColors(in: calendar) == [holidayPurple])
    }

    @Test func dotColorsPrioritizeShortTimedOverMultiDayOverAllDayAcrossFourCalendarsAndZeroLimit() throws {
        let day = date(calendar, 2026, 11, 20)
        let next = EventLayout.nextDay(after: day, calendar: calendar)
        let shortColor = CGColor(red: 0.1, green: 0.5, blue: 1, alpha: 1)
        let multiColor = CGColor(red: 0.9, green: 0.4, blue: 0.1, alpha: 1)
        let allDayColorA = CGColor(red: 0.2, green: 0.8, blue: 0.3, alpha: 1)
        let allDayColorB = CGColor(red: 0.7, green: 0.3, blue: 0.9, alpha: 1)

        func makeItem(id: String, calID: String, color: CGColor, start: Date, end: Date, allDay: Bool = false) -> CalendarEvent {
            CalendarEvent(
                calendarItemIdentifier: id,
                calendarID: calID,
                calendarTitle: calID,
                title: id,
                start: start,
                end: end,
                isAllDay: allDay,
                location: nil,
                color: color
            )
        }

        // Insert all-day and multi-day events before the short timed event to verify priority sorting.
        let allDayA = makeItem(id: "a1", calID: "cal-allday-a", color: allDayColorA, start: day, end: next, allDay: true)
        let allDayB = makeItem(id: "a2", calID: "cal-allday-b", color: allDayColorB, start: day, end: next, allDay: true)
        let multiDay = makeItem(
            id: "m1",
            calID: "cal-multi",
            color: multiColor,
            start: date(calendar, 2026, 11, 19, 10),
            end: date(calendar, 2026, 11, 21, 16)
        )
        let shortTimed1 = makeItem(
            id: "s1",
            calID: "cal-short",
            color: shortColor,
            start: date(calendar, 2026, 11, 20, 9),
            end: date(calendar, 2026, 11, 20, 10)
        )
        let shortTimedDuplicateCal = makeItem(
            id: "s2",
            calID: "cal-short",
            color: shortColor,
            start: date(calendar, 2026, 11, 20, 14),
            end: date(calendar, 2026, 11, 20, 15)
        )

        let grouped = try #require(
            EventLayout.group([allDayA, allDayB, multiDay, shortTimed1, shortTimedDuplicateCal], dayStarts: [day], end: next)[day]
        )

        #expect(grouped.dotColors(in: calendar, limit: 0).isEmpty)
        #expect(grouped.dotColors(in: calendar, limit: -1).isEmpty)
        #expect(grouped.dotColors(in: calendar) == [shortColor, multiColor, allDayColorA])
        #expect(grouped.dotColors(in: calendar, limit: 4) == [shortColor, multiColor, allDayColorA, allDayColorB])
    }
}

@Suite struct DayMathTests {
    /// London's clocks go forward at 01:00 on 29 March 2026.
    @Test func todayAndTomorrowAroundTheUKClockChange() {
        let calendar = gregorian("Europe/London")
        for (from, to) in [(28, 29), (29, 30), (30, 31)] {
            let a = date(calendar, 2026, 3, from)
            let b = date(calendar, 2026, 3, to)
            #expect(EventLayout.dayOffset(from: a, to: b, calendar: calendar) == 1)
            #expect(EventLayout.dayOffset(from: b, to: a, calendar: calendar) == -1)
        }
    }

    @Test func tomorrowAcrossAJapaneseEraChange() {
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = japanese.timeZone
        let lastHeiseiDay = gregorian.date(from: DateComponents(year: 2019, month: 4, day: 30))!
        let firstReiwaDay = gregorian.date(from: DateComponents(year: 2019, month: 5, day: 1))!
        #expect(EventLayout.dayOffset(from: lastHeiseiDay, to: firstReiwaDay, calendar: japanese) == 1)
    }

    /// Every calendar's month grid is 42 consecutive days, each 23 to 25
    /// hours long, covering the 1st of the month.
    @Test(arguments: [
        Calendar.Identifier.gregorian, .buddhist, .chinese, .coptic, .ethiopicAmeteMihret, .hebrew,
        .indian, .islamicUmmAlQura, .japanese, .persian, .republicOfChina,
        .gujarati, .kannada, .marathi, .telugu, .vikram,
    ])
    func monthGridsAreConsecutiveDays(identifier: Calendar.Identifier) {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        var month = gregorian.date(from: DateComponents(year: 2028, month: 1, day: 15))!
        for _ in 0..<30 {
            let days = EventLayout.gridDays(for: month, calendar: calendar)
            #expect(days.count == 42)
            for (day, next) in zip(days, days.dropFirst()) {
                let hours = next.timeIntervalSince(day) / 3600
                #expect(hours >= 23 && hours <= 25)
            }
            month = gregorian.date(byAdding: .month, value: 1, to: month)!
        }
    }
}

@Suite struct TimeTextTests {
    let calendar = gregorian("Europe/London")
    let locale = Locale(identifier: "en_GB")

    private func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
    }

    @Test func eventFromAnEarlierDayShowsUntil() {
        let day = date(calendar, 2026, 11, 20)
        let flight = event(date(calendar, 2026, 11, 19, 22), date(calendar, 2026, 11, 20, 6))
        let text = EventLayout.timeText(for: flight, on: day, calendar: calendar, locale: locale)
        #expect(text == String(localized: "Until \(time(flight.end))"))
    }

    @Test func eventFromAnEarlierDayEndingAtMidnightIsAllDay() {
        let day = date(calendar, 2026, 11, 20)
        let conference = event(date(calendar, 2026, 11, 19, 9), date(calendar, 2026, 11, 21))
        #expect(EventLayout.timeText(for: conference, on: day, calendar: calendar, locale: locale) == String(localized: "All-day"))
    }

    @Test func eventRunningIntoALaterDayShowsItsEndDate() {
        let day = date(calendar, 2026, 11, 20)
        let trip = event(date(calendar, 2026, 11, 20, 18), date(calendar, 2026, 11, 22, 9))
        let text = EventLayout.timeText(for: trip, on: day, calendar: calendar, locale: locale)
        #expect(text.hasPrefix(time(trip.start)))
        #expect(text.contains("22"))
    }

    @Test func multiDayAllDayEventShowsItsDates() {
        let day = date(calendar, 2026, 11, 20)
        // EventKit ends all-day events at 23:59:59 on their last day.
        let holiday = event(date(calendar, 2026, 11, 16), date(calendar, 2026, 11, 22, 23, 59), allDay: true)
        let text = EventLayout.timeText(for: holiday, on: day, calendar: calendar, locale: locale)
        #expect(text.contains("16"))
        #expect(text.contains("22"))
        #expect(!text.contains("23"))
    }

    @Test func intermediateDayOfMultiDayTimedEventShowsAllDayAndDates() {
        let day = date(calendar, 2026, 11, 20)
        let conference = event(date(calendar, 2026, 11, 16, 18), date(calendar, 2026, 11, 22, 9))
        let text = EventLayout.timeText(for: conference, on: day, calendar: calendar, locale: locale)
        let allDayText = EventLayout.timeText(
            for: event(date(calendar, 2026, 11, 16), date(calendar, 2026, 11, 22, 23, 59), allDay: true),
            on: day, calendar: calendar, locale: locale
        )
        #expect(text == allDayText)
        #expect(text.contains("16"))
        #expect(text.contains("22"))
    }

    @Test func intermediateDayOfMultiDayTimedEventEndingAtMidnightExcludesFollowingDay() {
        let day = date(calendar, 2026, 11, 20)
        let retreat = event(date(calendar, 2026, 11, 16, 18), date(calendar, 2026, 11, 23))
        let text = EventLayout.timeText(for: retreat, on: day, calendar: calendar, locale: locale)
        #expect(text.contains("16"))
        #expect(text.contains("22"))
        #expect(!text.contains("23"))
    }

    @Test func aDayOrMoreCountsAsMultiDayEvenAcrossAClockChange() {
        // 25 October 2026 is 25 hours long in London.
        let start = date(calendar, 2026, 10, 25)
        let wholeDay = event(start, date(calendar, 2026, 10, 26))
        #expect(wholeDay.isAllDayOrMultiDay(in: calendar))
        let almost = event(start, date(calendar, 2026, 10, 25, 23, 59))
        #expect(!almost.isAllDayOrMultiDay(in: calendar))
        let overnight = event(date(calendar, 2026, 11, 20, 20), date(calendar, 2026, 11, 21, 2))
        #expect(!overnight.isAllDayOrMultiDay(in: calendar))
    }

    @Test func eventTimesUseTheLocalesDigits() {
        let locale = Locale(identifier: "ar_SA@calendar=islamic-umalqura")
        var arabic = Calendar(identifier: locale.calendar.identifier)
        arabic.locale = locale
        arabic.timeZone = TimeZone(identifier: "UTC")!
        let noon = Date(timeIntervalSince1970: 1_795_348_800)
        let day = arabic.startOfDay(for: noon)
        let text = EventLayout.timeText(for: event(day.addingTimeInterval(-3600), noon), on: day, calendar: arabic, locale: locale)
        #expect(text.contains("١٢"))
    }

    @Test func theAppAllowsMixedLocalizations() throws {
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

    @Test(arguments: [("en_GB", "Monday"), ("en_US", "Sunday"), ("de_DE", "Montag")])
    func theWeekStartsOnTheRegionsFirstWeekday(localeID: String, weekday: String) {
        let region = Locale(identifier: localeID).calendar
        let cal = Calendar.mencal(firstWeekday: 0, base: region)
        let first = EventLayout.columnWeekdays(calendar: cal)[0]
        #expect(cal.standaloneWeekdaySymbols[first - 1] == weekday)
    }

    @Test func weekdayColumnsWrapAndOverrideFirstWeekday() {
        let gbRegion = Locale(identifier: "en_GB").calendar
        let usRegion = Locale(identifier: "en_US").calendar
        let gbOverridden = Calendar.mencal(firstWeekday: 1, base: gbRegion)
        #expect(gbOverridden.standaloneWeekdaySymbols[EventLayout.columnWeekdays(calendar: gbOverridden)[0] - 1] == "Sunday")
        let usOverridden = Calendar.mencal(firstWeekday: 7, base: usRegion)
        #expect(usOverridden.standaloneWeekdaySymbols[EventLayout.columnWeekdays(calendar: usOverridden)[0] - 1] == "Saturday")
        #expect(EventLayout.columnWeekdays(calendar: Calendar.mencal(firstWeekday: 4, base: gbRegion)) == [4, 5, 6, 7, 1, 2, 3])
    }

    @Test func calendarMencalFirstWeekdayOverridesAndRestoresRegionDefault() {
        var usBase = gregorian("America/New_York", firstWeekday: 1)
        usBase.minimumDaysInFirstWeek = 1
        var ukBase = gregorian("Europe/London", firstWeekday: 2)
        ukBase.minimumDaysInFirstWeek = 4

        for weekday in 1...7 {
            let usOverridden = Calendar.mencal(firstWeekday: weekday, base: usBase)
            #expect(usOverridden.firstWeekday == weekday && usOverridden.minimumDaysInFirstWeek == 1 && usOverridden.timeZone == usBase.timeZone)
            let ukOverridden = Calendar.mencal(firstWeekday: weekday, base: ukBase)
            #expect(ukOverridden.firstWeekday == weekday && ukOverridden.minimumDaysInFirstWeek == 4 && ukOverridden.timeZone == ukBase.timeZone)
        }
        for regionDefault in [PrefDefault.firstWeekday, -1, 8] {
            #expect(Calendar.mencal(firstWeekday: regionDefault, base: usBase).firstWeekday == 1)
            #expect(Calendar.mencal(firstWeekday: regionDefault, base: ukBase).firstWeekday == 2)
        }
    }
}
