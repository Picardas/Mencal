import CoreGraphics
import Foundation
import Testing
@testable import Mencal

@MainActor
@Suite struct DayAgendaLogicTests {
    let calendar = gregorian("Europe/London")

    private func agendaState(
        _ events: [CalendarEvent],
        now: Date,
        cap: Int = EventLayout.maxEventsPerDay,
        limit: Int = DayAgendaLogic.maxInlineEvents,
        locale: Locale? = nil
    ) throws -> DayAgendaLogic.AgendaState {
        let day = calendar.startOfDay(for: now)
        var dayEvents = DayEvents()
        for event in events { dayEvents.append(event, cap: cap) }
        let selection = DaySelection(day: day, today: day, now: now, calendar: calendar, events: dayEvents, width: 294)
        return try #require(DayAgendaLogic.state(for: selection, limit: limit, locale: locale))
    }

    private func meeting(_ hour: Int, title: String = "Meeting") -> CalendarEvent {
        event(date(calendar, 2026, 11, 20, hour), date(calendar, 2026, 11, 20, hour + 1), title: title)
    }

    @Test func noAccessReturnsNilState() {
        let now = date(calendar, 2026, 11, 20, 12)
        let day = calendar.startOfDay(for: now)
        let selection = DaySelection(day: day, today: day, now: now, calendar: calendar, events: nil, width: 294)
        #expect(DayAgendaLogic.state(for: selection) == nil)
    }

    @Test func finishedEventsGoInPast() throws {
        let state = try agendaState([meeting(9), meeting(14)], now: date(calendar, 2026, 11, 20, 12))
        #expect(state.past.count == 1)
        #expect(state.past.first?.start == date(calendar, 2026, 11, 20, 9))
        #expect(state.inlineUpcoming.count == 1)
        #expect(state.inlineUpcoming.first?.start == date(calendar, 2026, 11, 20, 14))
        #expect(state.emptyMessage == nil)
        #expect(DayAgendaLogic.earlierLabel(count: state.past.count) == String(localized: "\(1) earlier events"))
    }

    @Test func anEventEndingNowIsEarlier() throws {
        let state = try agendaState([meeting(9)], now: date(calendar, 2026, 11, 20, 10))
        #expect(state.past.count == 1)
        #expect(state.inlineUpcoming.isEmpty)
        #expect(state.emptyMessage == .noMoreEventsToday)
        #expect(DayAgendaLogic.emptyMessageText(.noMoreEventsToday) == String(localized: "No more events today"))
    }

    @Test func eventsBeyondTheLimitOverflow() throws {
        let state = try agendaState((8..<20).map { meeting($0) }, now: date(calendar, 2026, 11, 20, 7), limit: 3)
        #expect(state.inlineUpcoming.count == 3)
        #expect(state.overflowUpcoming.count == 9)
        let moreCount = state.overflowUpcoming.count + state.beyondCap
        #expect(moreCount == 9)
        #expect(DayAgendaLogic.moreLabel(count: moreCount) == String(localized: "\(9) more events"))
    }

    @Test func earlierRowsKeepTheMostRecentInlineAndOverflowTheRest() {
        let past = (8..<13).map { meeting($0, title: "Past \($0)") }
        let split = DayAgendaLogic.earlierRows(past, inlineLimit: 2)
        #expect(split.overflow.map(\.title) == ["Past 8", "Past 9", "Past 10"])
        #expect(split.inline.map(\.title) == ["Past 11", "Past 12"])

        let all = DayAgendaLogic.earlierRows(past, inlineLimit: 9)
        #expect(all.overflow.isEmpty)
        #expect(all.inline == past)

        let none = DayAgendaLogic.earlierRows(past, inlineLimit: 0)
        #expect(none.overflow == past)
        #expect(none.inline.isEmpty)
        #expect(DayAgendaLogic.moreEarlierLabel(count: 3) == String(localized: "\(3) more earlier events"))
    }

    @Test func largestFittingCountFindsTheMostRowsThatFit() {
        for height in stride(from: 0, through: 500, by: 7) {
            let fits = { (rows: Int) in rows * 40 <= height }
            let linear = (0...10).last(where: fits) ?? 0
            #expect(DayAgendaLogic.largestFittingCount(upTo: 10, fits: fits) == linear)
        }
        #expect(DayAgendaLogic.largestFittingCount(upTo: 0) { _ in true } == 0)
        #expect(DayAgendaLogic.largestFittingCount(upTo: 6) { _ in true } == 6)
        #expect(DayAgendaLogic.largestFittingCount(upTo: 6) { _ in false } == 0)
    }

    @Test func largestFittingCountProbesLogarithmically() {
        var probes = 0
        let limit = DayAgendaLogic.largestFittingCount(upTo: 100) { rows in
            probes += 1
            return rows <= 37
        }
        #expect(limit == 37)
        #expect(probes <= 8)
    }

    @Test func eventsBeyondTheCapCountTowardMoreAndLinkToCalendar() throws {
        let events = (0..<(EventLayout.maxEventsPerDay + 5)).map { _ in meeting(15) }
        let state = try agendaState(events, now: date(calendar, 2026, 11, 20, 7))
        #expect(state.inlineUpcoming.count == DayAgendaLogic.maxInlineEvents)
        #expect(state.beyondCap == 5)
        let expectedMore = EventLayout.maxEventsPerDay - DayAgendaLogic.maxInlineEvents + 5
        let moreCount = state.overflowUpcoming.count + state.beyondCap
        #expect(moreCount == expectedMore)
        #expect(DayAgendaLogic.moreLabel(count: moreCount) == String(localized: "\(expectedMore) more events"))
    }

    @Test func aDayPastItsCapWhoseKeptEventsHaveAllEndedShowsNoEmptyMessage() throws {
        // Two kept, both over by 12:00; three more past the cap, which start later.
        let events = (0..<5).map { _ in meeting(9) }
        let state = try agendaState(events, now: date(calendar, 2026, 11, 20, 12), cap: 2)
        #expect(state.past.count == 2)
        #expect(state.inlineUpcoming.isEmpty)
        #expect(state.overflowUpcoming.isEmpty)
        #expect(state.beyondCap == 3)
        #expect(state.emptyMessage == nil)
    }

    @Test func aDayWithNoEventsShowsNoEvents() throws {
        let state = try agendaState([], now: date(calendar, 2026, 11, 20, 12))
        #expect(state.emptyMessage == .noEvents)
        #expect(DayAgendaLogic.emptyMessageText(.noEvents) == String(localized: "No events"))
    }

    @Test func aDayWhoseEventsHaveAllEndedShowsNoMoreEventsToday() throws {
        let state = try agendaState([meeting(9), meeting(10)], now: date(calendar, 2026, 11, 20, 12))
        #expect(state.past.count == 2)
        #expect(state.emptyMessage == .noMoreEventsToday)
    }

    @Test func theLocationHasItsOwnSubtitleLine() {
        let base = meeting(15)
        let withLocation = CalendarEvent(
            calendarItemIdentifier: "id", calendarID: "c", calendarTitle: "Home",
            title: "Swim training", start: base.start, end: base.end, isAllDay: false,
            location: "Slowbrooke Pool", color: base.color
        )
        let day = calendar.startOfDay(for: base.start)
        let locale = Locale(identifier: "en_GB")

        let withLocLines = DayAgendaLogic.subtitleLines(
            for: withLocation, on: day, calendar: calendar, namesCalendar: false, locale: locale
        )
        #expect(withLocLines.count == 2)
        #expect(withLocLines.last == "Slowbrooke Pool")

        let withoutLocLines = DayAgendaLogic.subtitleLines(
            for: meeting(17), on: day, calendar: calendar, namesCalendar: false, locale: locale
        )
        #expect(withoutLocLines.count == 1)

        let differentiated = DayAgendaLogic.subtitleLines(
            for: withLocation, on: day, calendar: calendar, namesCalendar: true, locale: locale
        )
        #expect(differentiated.count == 2)
        #expect(differentiated[0].contains("Home"))
        #expect(differentiated[1] == "Slowbrooke Pool")
    }

    @Test func aHundredHostileTitlesBuildQuickly() throws {
        let zalgo = DisplayText.line(String(repeating: "Z" + String(repeating: "\u{0336}", count: 40), count: 300))
        let events = (0..<100).map { _ in meeting(15, title: zalgo) }
        let now = date(calendar, 2026, 11, 20, 7)
        let day = calendar.startOfDay(for: now)
        let clock = ContinuousClock()
        let elapsed = try clock.measure {
            let state = try agendaState(events, now: now)
            for item in state.inlineUpcoming + state.overflowUpcoming {
                _ = DayAgendaLogic.subtitleLines(for: item, on: day, calendar: calendar, namesCalendar: false)
            }
        }
        #expect(elapsed < .seconds(3))
    }

    @Test func atMostEightEventsAreListedInlineTheRestOverflow() throws {
        let state = try agendaState((8..<20).map { meeting($0) }, now: date(calendar, 2026, 11, 20, 7))
        #expect(state.inlineUpcoming.count == DayAgendaLogic.maxInlineEvents)
        #expect(state.overflowUpcoming.count == 4)
        #expect(DayAgendaLogic.moreLabel(count: state.overflowUpcoming.count + state.beyondCap) == String(localized: "\(4) more events"))
    }

    @Test func theHeaderSaysTodayTomorrowOrYesterdayBeforeTheDate() {
        let today = date(calendar, 2026, 11, 20)
        func header(_ day: Date) -> String {
            DayAgendaLogic.headerTitle(
                for: DaySelection(day: day, today: today, now: today, calendar: calendar, events: DayEvents(), width: 294),
                locale: Locale(identifier: "en_GB")
            )
        }
        #expect(header(today).hasPrefix("Today Friday 20 November"))
        #expect(header(date(calendar, 2026, 11, 21)).hasPrefix("Tomorrow Saturday 21 November"))
        #expect(header(date(calendar, 2026, 11, 19)).hasPrefix("Yesterday Thursday 19 November"))
        #expect(header(date(calendar, 2026, 11, 25)) == "Wednesday 25 November")
        #expect(header(date(calendar, 2027, 1, 4)) == "Monday, 4 January 2027")
    }

    @Test func dayHeaderTitleFormatsRelativeAndFutureDatesDirectly() {
        let today = date(calendar, 2026, 11, 20)
        let locale = Locale(identifier: "en_GB")
        #expect(
            DayAgendaLogic.dayHeaderTitle(for: date(calendar, 2026, 11, 21), today: today, calendar: calendar, locale: locale)
                .hasPrefix("Tomorrow Saturday 21 November")
        )
        #expect(
            DayAgendaLogic.dayHeaderTitle(for: date(calendar, 2026, 11, 24), today: today, calendar: calendar, locale: locale)
                == "Tuesday 24 November"
        )
    }

    @Test func dayHeaderPartsEmphasizesRelativeWord() {
        let today = date(calendar, 2026, 11, 20)
        let locale = Locale(identifier: "en_GB")

        let todayParts = DayAgendaLogic.dayHeaderParts(for: today, today: today, calendar: calendar, locale: locale)
        #expect(todayParts.full.hasPrefix("Today Friday 20 November"))
        #expect(todayParts.emphasizedRange.map { String(todayParts.full[$0]) } == "Today")

        let later = date(calendar, 2026, 11, 24)
        let laterParts = DayAgendaLogic.dayHeaderParts(for: later, today: today, calendar: calendar, locale: locale)
        #expect(laterParts.emphasizedRange.map { String(laterParts.full[$0]) } == "Tuesday 24 November")
    }

    @Test func compactUpcomingDayTitleAndPartsFollowLocaleCalendarAndTimeZone() {
        let friday = date(calendar, 2026, 11, 20)
        let saturday = date(calendar, 2026, 11, 21)
        let sunday = date(calendar, 2026, 11, 22)
        let nextYear = date(calendar, 2027, 1, 4)

        let tomorrowGB = DayAgendaLogic.compactUpcomingDayParts(
            for: saturday, today: friday, calendar: calendar, locale: Locale(identifier: "en_GB")
        )
        #expect(tomorrowGB.full == "Tomorrow 21 Nov")
        #expect(tomorrowGB.emphasizedRange.map { String(tomorrowGB.full[$0]) } == "Tomorrow")

        let sundayGB = DayAgendaLogic.compactUpcomingDayParts(
            for: sunday, today: friday, calendar: calendar, locale: Locale(identifier: "en_GB")
        )
        #expect(sundayGB.full == "Sunday 22 Nov")
        #expect(sundayGB.emphasizedRange.map { String(sundayGB.full[$0]) } == "Sunday")

        let nextYearGB = DayAgendaLogic.compactUpcomingDayParts(
            for: nextYear, today: friday, calendar: calendar, locale: Locale(identifier: "en_GB")
        )
        #expect(nextYearGB.full == "Monday, 4 Jan 2027")
        #expect(nextYearGB.emphasizedRange.map { String(nextYearGB.full[$0]) } == "Monday")

        for identifier in ["en_GB", "en_US", "de_DE", "fr_FR", "ja_JP", "ar_SA"] {
            let locale = Locale(identifier: identifier)
            for targetDay in [saturday, sunday] {
                let parts = DayAgendaLogic.compactUpcomingDayParts(
                    for: targetDay, today: friday, calendar: calendar, locale: locale
                )
                #expect(!parts.full.isEmpty)
                #expect(!parts.full.contains("·"))
                #expect(parts.emphasizedRange != nil)
                if parts.full.rangeOfCharacter(from: .lowercaseLetters) != nil {
                    #expect(parts.full != parts.full.uppercased(with: locale))
                }
            }
        }

        for calendarID in [Calendar.Identifier.hebrew, .islamicCivil, .buddhist, .japanese] {
            var nonGregorian = Calendar(identifier: calendarID)
            nonGregorian.timeZone = calendar.timeZone
            let locale = Locale(identifier: "en_US")
            let title = DayAgendaLogic.compactUpcomingDayParts(
                for: sunday, today: friday, calendar: nonGregorian, locale: locale
            ).full
            let expected = sunday.formatted(
                Date.FormatStyle(locale: locale, calendar: nonGregorian, timeZone: nonGregorian.timeZone)
                    .weekday(.wide).day().month(.abbreviated)
            )
            #expect(title == expected)
            #expect(!title.isEmpty)
        }

        // Same UTC instant crosses midnight into Saturday in Tokyo while still Friday in London.
        let utcBoundaryInstant = Date(timeIntervalSince1970: 1_795_217_400) // 2026-11-20 23:30:00 UTC
        let london = gregorian("Europe/London")
        let tokyo = gregorian("Asia/Tokyo")
        let gbLocale = Locale(identifier: "en_GB")
        let londonToday = date(london, 2026, 11, 18)
        let tokyoToday = date(tokyo, 2026, 11, 19)
        #expect(
            DayAgendaLogic.compactUpcomingDayParts(
                for: utcBoundaryInstant, today: londonToday, calendar: london, locale: gbLocale
            ).full == "Friday 20 Nov"
        )
        #expect(
            DayAgendaLogic.compactUpcomingDayParts(
                for: utcBoundaryInstant, today: tokyoToday, calendar: tokyo, locale: gbLocale
            ).full == "Saturday 21 Nov"
        )
    }

    @Test func compactStartTimeTextFormatsTimedAllDayAndOvernightEvents() {
        let nov21 = date(calendar, 2026, 11, 21)
        let gb = Locale(identifier: "en_GB")
        let us = Locale(identifier: "en_US")
        func formatted(_ date: Date, locale: Locale) -> String {
            date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
        }

        let timed = event(date(calendar, 2026, 11, 21, 14, 0), date(calendar, 2026, 11, 21, 15, 0), title: "Sync")
        #expect(DayAgendaLogic.compactStartTimeText(for: timed, on: nov21, calendar: calendar, locale: gb) == formatted(timed.start, locale: gb))
        #expect(DayAgendaLogic.compactStartTimeText(for: timed, on: nov21, calendar: calendar, locale: us) == formatted(timed.start, locale: us))

        let allDaySingle = event(nov21, date(calendar, 2026, 11, 22), allDay: true, title: "Holiday")
        let allDayMulti = event(nov21, date(calendar, 2026, 11, 25), allDay: true, title: "Offsite")
        #expect(DayAgendaLogic.compactStartTimeText(for: allDaySingle, on: nov21, calendar: calendar, locale: gb) == String(localized: "All-day"))
        #expect(DayAgendaLogic.compactStartTimeText(for: allDayMulti, on: nov21, calendar: calendar, locale: gb) == String(localized: "All-day"))

        let exactDayTimed = event(nov21, EventLayout.nextDay(after: nov21, calendar: calendar), title: "Full Day")
        #expect(DayAgendaLogic.compactStartTimeText(for: exactDayTimed, on: nov21, calendar: calendar, locale: gb) == String(localized: "All-day"))

        let spanning = event(date(calendar, 2026, 11, 20, 18, 0), date(calendar, 2026, 11, 22, 9, 0), title: "Retreat")
        #expect(DayAgendaLogic.compactStartTimeText(for: spanning, on: nov21, calendar: calendar, locale: gb) == String(localized: "All-day"))

        let overnightEndingMidday = event(date(calendar, 2026, 11, 20, 22, 0), date(calendar, 2026, 11, 21, 9, 30), title: "Overnight")
        let expectedUntil = String(localized: "Until \(formatted(overnightEndingMidday.end, locale: gb))")
        #expect(DayAgendaLogic.compactStartTimeText(for: overnightEndingMidday, on: nov21, calendar: calendar, locale: gb) == expectedUntil)
    }

    @Test func upcomingVenueTextResolvesLocationProviderFallbackAndTitleDeduplication() throws {
        let now = date(calendar, 2026, 11, 20, 10)
        func makeEvent(title: String = "Planning", location: String?, meetingURL: URL? = nil) -> CalendarEvent {
            let base = event(now, now.addingTimeInterval(3600), title: title)
            return CalendarEvent(
                calendarItemIdentifier: base.calendarItemIdentifier,
                calendarID: base.calendarID,
                calendarTitle: base.calendarTitle,
                title: title,
                start: base.start,
                end: base.end,
                isAllDay: false,
                location: location,
                color: base.color,
                meetingURL: meetingURL
            )
        }

        #expect(DayAgendaLogic.upcomingVenueText(for: makeEvent(location: "Dishoom Soho")) == "Dishoom Soho")
        #expect(
            DayAgendaLogic.upcomingVenueText(for: makeEvent(location: "https://meet.google.com/abc-defg-hij"))
                == "Google Meet"
        )
        #expect(DayAgendaLogic.upcomingVenueText(for: makeEvent(location: "http://zoom.us/j/123456789")) == nil)

        let zoomURL = try #require(URL(string: "https://us02web.zoom.us/j/123456789"))
        let teamsURL = try #require(URL(string: "https://teams.microsoft.com/l/meetup-join/abc"))
        let webexURL = try #require(URL(string: "https://acme.webex.com/meet/room"))
        let facetimeURL = try #require(URL(string: "https://facetime.apple.com/join#v=1"))
        let meetURL = try #require(URL(string: "https://meet.google.com/abc-defg-hij"))

        #expect(DayAgendaLogic.upcomingVenueText(for: makeEvent(location: nil, meetingURL: zoomURL)) == "Zoom")
        #expect(DayAgendaLogic.upcomingVenueText(for: makeEvent(location: nil, meetingURL: teamsURL)) == "Teams")
        #expect(DayAgendaLogic.upcomingVenueText(for: makeEvent(location: nil, meetingURL: webexURL)) == "Webex")
        #expect(DayAgendaLogic.upcomingVenueText(for: makeEvent(location: nil, meetingURL: facetimeURL)) == "FaceTime")
        #expect(DayAgendaLogic.upcomingVenueText(for: makeEvent(location: nil, meetingURL: meetURL)) == "Google Meet")

        // Case-insensitive title deduplication suppresses both location and provider fallback labels.
        #expect(DayAgendaLogic.upcomingVenueText(for: makeEvent(title: "Gym", location: "gym")) == nil)
        #expect(DayAgendaLogic.upcomingVenueText(for: makeEvent(title: "zoom", location: nil, meetingURL: zoomURL)) == nil)
        #expect(DayAgendaLogic.upcomingVenueText(for: makeEvent(title: "Google Meet", location: nil, meetingURL: meetURL)) == nil)
        #expect(DayAgendaLogic.upcomingVenueText(for: makeEvent(location: "   ")) == nil)
    }

    @Test func statePopulatesUpcomingDaysOnlyWhenUpcomingWeekApplies() throws {
        let now = date(calendar, 2026, 11, 20, 10)
        let today = date(calendar, 2026, 11, 20)
        let tomorrow = date(calendar, 2026, 11, 21)
        var todayEvents = DayEvents()
        todayEvents.append(meeting(14), cap: EventLayout.maxEventsPerDay)
        var tomorrowEvents = DayEvents()
        tomorrowEvents.append(
            event(date(calendar, 2026, 11, 21, 9), date(calendar, 2026, 11, 21, 10), title: "Dentist"),
            cap: EventLayout.maxEventsPerDay
        )
        let selection = DaySelection(day: today, today: today, now: now, calendar: calendar, events: todayEvents, width: 294)
        let eventsByDay = [today: todayEvents, tomorrow: tomorrowEvents]
        let locale = Locale(identifier: "en_GB")

        let selectedOnly = try #require(DayAgendaLogic.state(
            for: selection, agendaRange: .selectedDay, eventsByDay: eventsByDay, locale: locale
        ))
        #expect(selectedOnly.upcomingDays.isEmpty)

        let withLookahead = try #require(DayAgendaLogic.state(
            for: selection, agendaRange: .upcomingWeek, eventsByDay: eventsByDay, locale: locale
        ))
        #expect(withLookahead.upcomingDays.count == 1)
        #expect(withLookahead.upcomingDays[0].day == tomorrow)
        #expect(withLookahead.upcomingDays[0].title.hasPrefix("Tomorrow Saturday 21 November"))
        #expect(withLookahead.upcomingDays[0].events.map(\.title) == ["Dentist"])
    }

    // MARK: - The test calendars, through the app's own pipeline

    @Test func aTwelveEventDayListsEightInlineAndFourMore() throws {
        let day = date(calendar, 2026, 11, 20)
        let events = (0..<12).map { i in
            let start = date(calendar, 2026, 11, 20, 8 + i)
            return CalendarEvent(
                EventRecord(
                    calendarItemIdentifier: "e-\(i)",
                    title: i == 0 ? nil : "Event \(i)",
                    location: nil, start: start, end: start.addingTimeInterval(1800),
                    isAllDay: false, isCanceled: false, isDeclinedByCurrentUser: false
                ),
                calendarID: "work", calendarTitle: "Work", color: CGColor(gray: 0, alpha: 1)
            )!
        }
        let dayEvents = EventLayout.group(events, dayStarts: [day], end: EventLayout.nextDay(after: day, calendar: calendar))[day]!
        let selection = DaySelection(day: day, today: date(calendar, 2026, 11, 19), now: date(calendar, 2026, 11, 19, 12), calendar: calendar, events: dayEvents, width: 294)
        let state = try #require(DayAgendaLogic.state(for: selection))
        #expect(state.inlineUpcoming.count == DayAgendaLogic.maxInlineEvents)
        #expect(state.overflowUpcoming.count == 4)
        #expect((state.past + state.inlineUpcoming + state.overflowUpcoming).contains { $0.title == String(localized: "Untitled") })
    }

    @Test func agendaTextHoldsNoReorderingOrControlCharacters() throws {
        let day = date(calendar, 2026, 11, 20)
        let hostileRecord = EventRecord(
            calendarItemIdentifier: "hostile",
            title: "Plan\u{202E}ning\nRoom\u{0007}",
            location: "Hall\u{2066} A\nFloor 2",
            start: date(calendar, 2026, 11, 20, 10),
            end: date(calendar, 2026, 11, 20, 11),
            isAllDay: false, isCanceled: false, isDeclinedByCurrentUser: false
        )
        let item = try #require(CalendarEvent(
            hostileRecord,
            calendarID: "cal",
            calendarTitle: DisplayText.line("Cal\u{202D}endar\n1"),
            color: CGColor(gray: 0, alpha: 1)
        ))
        var dayEvents = DayEvents()
        dayEvents.append(item, cap: EventLayout.maxEventsPerDay)
        let state = try #require(DayAgendaLogic.state(for: DaySelection(
            day: day, today: date(calendar, 2026, 11, 19), now: date(calendar, 2026, 11, 19, 12),
            calendar: calendar, events: dayEvents, width: 294
        )))
        let reordering = Set((0x202A...0x202E).map { Unicode.Scalar($0)! } + (0x2066...0x2069).map { Unicode.Scalar($0)! })
        let texts = [state.headerTitle, item.title] + DayAgendaLogic.subtitleLines(for: item, on: day, calendar: calendar, namesCalendar: true)
        #expect(!texts.contains { text in
            text.unicodeScalars.contains { reordering.contains($0) || $0.properties.generalCategory == .control }
        })
    }

    @Test func compactLocationTextCleansURLsPhysicalVenuesAndTitleDuplicates() {
        let now = date(calendar, 2026, 11, 20, 10)
        func makeEvent(title: String = "Planning", location: String?) -> CalendarEvent {
            let base = event(now, now.addingTimeInterval(3600), title: title)
            return CalendarEvent(
                calendarItemIdentifier: base.calendarItemIdentifier,
                calendarID: base.calendarID,
                calendarTitle: base.calendarTitle,
                title: title,
                start: base.start,
                end: base.end,
                isAllDay: false,
                location: location,
                color: base.color
            )
        }

        #expect(DayAgendaLogic.compactLocationText(for: makeEvent(location: "Borough Market")) == "Borough Market")
        #expect(DayAgendaLogic.compactLocationText(for: makeEvent(location: "https://meet.google.com/abc-defg-hij")) == "Google Meet")
        #expect(DayAgendaLogic.compactLocationText(for: makeEvent(location: "https://us02web.zoom.us/j/123456789")) == "Zoom")
        #expect(DayAgendaLogic.compactLocationText(for: makeEvent(location: "https://example.com/unknown-room")) == nil)
        #expect(DayAgendaLogic.compactLocationText(for: makeEvent(location: "Room 4B https://zoom.us/j/123")) == "Room 4B")
        #expect(DayAgendaLogic.compactLocationText(for: makeEvent(title: "Gym", location: "gym")) == nil)
        #expect(DayAgendaLogic.compactLocationText(for: makeEvent(location: nil)) == nil)
        #expect(DayAgendaLogic.compactLocationText(for: makeEvent(location: "   ")) == nil)
    }
}
