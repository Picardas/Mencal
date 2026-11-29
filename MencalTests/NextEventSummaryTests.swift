import Foundation
import Testing
@testable import Mencal

@MainActor
@Suite struct NextEventSummaryTests {
    private let calendar = gregorian("Europe/London")

    @Test func emptyEventsReturnsNil() {
        let now = date(calendar, 2026, 11, 20, 10, 0)
        #expect(NextEventSummary.summarize(events: [], now: now, calendar: calendar) == nil)
    }

    @Test func ignoresAllDayFinishedAndTomorrowEvents() {
        let now = date(calendar, 2026, 11, 20, 10, 0)
        let todayStart = date(calendar, 2026, 11, 20, 0, 0)
        let tomorrowStart = date(calendar, 2026, 11, 21, 0, 0)

        let events = [
            event(todayStart, tomorrowStart, allDay: true, title: "Holiday"),
            event(date(calendar, 2026, 11, 20, 9, 0), now, title: "Ended Just Now"),
            event(date(calendar, 2026, 11, 20, 8, 0), date(calendar, 2026, 11, 20, 9, 0), title: "Earlier"),
            event(tomorrowStart, date(calendar, 2026, 11, 21, 1, 0), title: "Midnight Tomorrow"),
            event(date(calendar, 2026, 11, 21, 9, 0), date(calendar, 2026, 11, 21, 10, 0), title: "Tomorrow"),
        ]
        #expect(NextEventSummary.summarize(events: events, now: now, calendar: calendar) == nil)
    }

    @Test func includesLateNightTodayEventThatEndsTomorrow() {
        let now = date(calendar, 2026, 11, 20, 23, 0)
        let late = event(
            date(calendar, 2026, 11, 20, 23, 30),
            date(calendar, 2026, 11, 21, 0, 30),
            title: "Late Sync"
        )
        let summary = NextEventSummary.summarize(events: [late], now: now, calendar: calendar)
        #expect(summary?.event == late)
        #expect(summary?.isInProgress == false)
        #expect(summary?.minutesUntilStart == 30)
        #expect(summary?.label == "Late Sync · in 30m")
    }

    @Test func includesOvernightEventInProgress() {
        let now = date(calendar, 2026, 11, 20, 0, 30)
        let overnight = event(
            date(calendar, 2026, 11, 19, 23, 0),
            date(calendar, 2026, 11, 20, 1, 0),
            title: "Deploy"
        )
        let summary = NextEventSummary.summarize(events: [overnight], now: now, calendar: calendar)
        #expect(summary?.event == overnight)
        #expect(summary?.isInProgress == true)
        #expect(summary?.minutesUntilStart == 0)
        #expect(summary?.label == "Deploy · Now")
    }

    @Test func upcomingWithinFifteenMinutesTakesPriorityOverInProgress() {
        let now = date(calendar, 2026, 11, 20, 10, 0)
        let inProgress = event(
            date(calendar, 2026, 11, 20, 9, 30),
            date(calendar, 2026, 11, 20, 11, 0),
            title: "Workshop"
        )
        let inFifteen = event(
            date(calendar, 2026, 11, 20, 10, 15),
            date(calendar, 2026, 11, 20, 10, 45),
            title: "Standup"
        )
        let summary = NextEventSummary.summarize(events: [inProgress, inFifteen], now: now, calendar: calendar)
        #expect(summary?.event == inFifteen)
        #expect(summary?.isInProgress == false)
        #expect(summary?.minutesUntilStart == 15)
        #expect(summary?.label == "Standup · in 15m")
    }

    @Test func inProgressWinsWhenNextUpcomingIsMoreThanFifteenMinutesAway() {
        let now = date(calendar, 2026, 11, 20, 10, 0)
        let inProgress = event(
            date(calendar, 2026, 11, 20, 9, 30),
            date(calendar, 2026, 11, 20, 11, 0),
            title: "Workshop"
        )
        let inSixteen = event(
            date(calendar, 2026, 11, 20, 10, 16),
            date(calendar, 2026, 11, 20, 10, 45),
            title: "Standup"
        )
        let summary = NextEventSummary.summarize(events: [inProgress, inSixteen], now: now, calendar: calendar)
        #expect(summary?.event == inProgress)
        #expect(summary?.isInProgress == true)
        #expect(summary?.minutesUntilStart == 0)
        #expect(summary?.label == "Workshop · Now")
    }

    @Test func eventStartingExactlyNowIsInProgress() {
        let now = date(calendar, 2026, 11, 20, 10, 0)
        let startingNow = event(now, date(calendar, 2026, 11, 20, 10, 30), title: "Sync")
        let summary = NextEventSummary.summarize(events: [startingNow], now: now, calendar: calendar)
        #expect(summary?.isInProgress == true)
        #expect(summary?.minutesUntilStart == 0)
        #expect(summary?.label == "Sync · Now")
    }

    @Test func picksEarliestUpcomingEvenWhenUnsorted() {
        let now = date(calendar, 2026, 11, 20, 10, 0)
        let later = event(date(calendar, 2026, 11, 20, 14, 0), date(calendar, 2026, 11, 20, 15, 0), title: "Later")
        let sooner = event(date(calendar, 2026, 11, 20, 10, 45), date(calendar, 2026, 11, 20, 11, 15), title: "Sooner")
        let summary = NextEventSummary.summarize(events: [later, sooner], now: now, calendar: calendar)
        #expect(summary?.event == sooner)
        #expect(summary?.minutesUntilStart == 45)
        #expect(summary?.label == "Sooner · in 45m")
    }

    @Test func formatsMinutesHoursAndHoursMinutes() {
        let now = date(calendar, 2026, 11, 20, 10, 0)

        let subMinute = event(now.addingTimeInterval(20), now.addingTimeInterval(1800), title: "Call")
        #expect(NextEventSummary.summarize(events: [subMinute], now: now, calendar: calendar)?.label == "Call · in 1m")

        let fiftyNine = event(date(calendar, 2026, 11, 20, 10, 59), date(calendar, 2026, 11, 20, 11, 30), title: "Call")
        #expect(NextEventSummary.summarize(events: [fiftyNine], now: now, calendar: calendar)?.label == "Call · in 59m")

        let twoHours = event(date(calendar, 2026, 11, 20, 12, 0), date(calendar, 2026, 11, 20, 13, 0), title: "Lunch")
        #expect(NextEventSummary.summarize(events: [twoHours], now: now, calendar: calendar)?.label == "Lunch · in 2h")

        let hoursAndMinutes = event(date(calendar, 2026, 11, 20, 12, 25), date(calendar, 2026, 11, 20, 13, 0), title: "Review")
        #expect(NextEventSummary.summarize(events: [hoursAndMinutes], now: now, calendar: calendar)?.label == "Review · in 2h 25m")
    }

    @Test func shortensLongAndUnsafeTitles() {
        let now = date(calendar, 2026, 11, 20, 10, 0)
        let long = event(
            date(calendar, 2026, 11, 20, 10, 10),
            date(calendar, 2026, 11, 20, 11, 0),
            title: "Quarterly\nArchitecture\u{202E} Review"
        )
        let summary = NextEventSummary.summarize(events: [long], now: now, calendar: calendar, maxTitleLength: 10)
        #expect(summary?.label == "Quarterly… · in 10m")
    }

    @Test func breaksTiesDeterministicallyUsingDisplayOrder() {
        let now = date(calendar, 2026, 11, 20, 10, 0)
        let start = date(calendar, 2026, 11, 20, 10, 10)
        let alphaShort = event(start, date(calendar, 2026, 11, 20, 10, 30), title: "Alpha", itemID: "1")
        let betaShort = event(start, date(calendar, 2026, 11, 20, 10, 30), title: "Beta", itemID: "2")
        let alphaLong = event(start, date(calendar, 2026, 11, 20, 11, 0), title: "Alpha Long", itemID: "3")

        // Shorter end wins first, then title order, regardless of array order.
        let forward = NextEventSummary.summarize(events: [alphaShort, betaShort, alphaLong], now: now, calendar: calendar)
        let reversed = NextEventSummary.summarize(events: [alphaLong, betaShort, alphaShort], now: now, calendar: calendar)
        #expect(forward?.event == alphaShort)
        #expect(reversed?.event == alphaShort)
    }

    @Test func fifteenMinutePriorityBoundaryAt14m59sAnd15m01s() {
        let now = date(calendar, 2026, 11, 20, 10, 0)
        let inProgress = event(
            date(calendar, 2026, 11, 20, 9, 30),
            date(calendar, 2026, 11, 20, 11, 0),
            title: "Workshop"
        )

        let at14m59s = event(now.addingTimeInterval(14 * 60 + 59), now.addingTimeInterval(3_600), title: "Standup")
        let insidePriority = NextEventSummary.summarize(events: [inProgress, at14m59s], now: now, calendar: calendar)
        #expect(insidePriority?.event == at14m59s)
        #expect(insidePriority?.isInProgress == false)
        #expect(insidePriority?.minutesUntilStart == 15)
        #expect(insidePriority?.label == "Standup · in 15m")

        let at15m01s = event(now.addingTimeInterval(15 * 60 + 1), now.addingTimeInterval(3_600), title: "Standup")
        let outsidePriority = NextEventSummary.summarize(events: [inProgress, at15m01s], now: now, calendar: calendar)
        #expect(outsidePriority?.event == inProgress)
        #expect(outsidePriority?.isInProgress == true)
        #expect(outsidePriority?.label == "Workshop · Now")

        let soloAt15m01s = NextEventSummary.summarize(events: [at15m01s], now: now, calendar: calendar)
        #expect(soloAt15m01s?.minutesUntilStart == 16)
        #expect(soloAt15m01s?.label == "Standup · in 16m")
    }

    @Test func handlesSpringForwardAndFallBackDSTTransitions() {
        // Europe/London springs forward at 01:00 -> 02:00 on 2026-03-29 (23-hour day).
        let springNow = date(calendar, 2026, 3, 29, 0, 30)
        let springTarget = date(calendar, 2026, 3, 29, 2, 30)
        let springEvent = event(springTarget, springTarget.addingTimeInterval(1_800), title: "Spring")
        let springSummary = NextEventSummary.summarize(events: [springEvent], now: springNow, calendar: calendar)
        #expect(springSummary?.minutesUntilStart == 60)
        #expect(springSummary?.label == "Spring · in 1h")

        // Europe/London falls back at 02:00 -> 01:00 on 2026-10-25 (25-hour day).
        let fallNow = date(calendar, 2026, 10, 25, 0, 30)
        let fallTarget = date(calendar, 2026, 10, 25, 2, 30)
        let fallEvent = event(fallTarget, fallTarget.addingTimeInterval(1_800), title: "Fall")
        let fallSummary = NextEventSummary.summarize(events: [fallEvent], now: fallNow, calendar: calendar)
        #expect(fallSummary?.minutesUntilStart == 180)
        #expect(fallSummary?.label == "Fall · in 3h")

        // 23:30 on the 25-hour day is still today; 00:00 the next day is excluded.
        let lateEvening = date(calendar, 2026, 10, 25, 23, 30)
        let lateEvent = event(lateEvening, lateEvening.addingTimeInterval(1_800), title: "Late")
        let nextMidnight = date(calendar, 2026, 10, 26, 0, 0)
        let tomorrowEvent = event(nextMidnight, nextMidnight.addingTimeInterval(1_800), title: "Next")
        #expect(
            NextEventSummary.summarize(events: [lateEvent], now: date(calendar, 2026, 10, 25, 23, 0), calendar: calendar)?.event
                == lateEvent
        )
        #expect(
            NextEventSummary.summarize(events: [tomorrowEvent], now: date(calendar, 2026, 10, 25, 23, 0), calendar: calendar)
                == nil
        )
    }

    @Test func respectsExactAndOverflowTitleLengthBoundaries() {
        let now = date(calendar, 2026, 11, 20, 10, 0)
        let start = date(calendar, 2026, 11, 20, 10, 10)
        let end = date(calendar, 2026, 11, 20, 10, 40)

        let exact20 = String(repeating: "a", count: NextEventSummary.defaultMaxTitleLength)
        let exactSummary = NextEventSummary.summarize(events: [event(start, end, title: exact20)], now: now, calendar: calendar)
        #expect(exactSummary?.label == "\(exact20) · in 10m")

        let over21 = exact20 + "b"
        let truncatedSummary = NextEventSummary.summarize(events: [event(start, end, title: over21)], now: now, calendar: calendar)
        #expect(truncatedSummary?.label == "\(exact20)… · in 10m")

        let blankSummary = NextEventSummary.summarize(events: [event(start, end, title: "   ")], now: now, calendar: calendar)
        #expect(blankSummary?.label == " · in 10m")
    }

    // MARK: - Multi-day events

    /// A hotel stay from Monday 15:00 to Thursday 11:00.
    private func hotel(in calendar: Calendar) -> CalendarEvent {
        event(date(calendar, 2026, 11, 23, 15, 0), date(calendar, 2026, 11, 26, 11, 0), title: "Hotel")
    }

    @Test func aMultiDayTimedEventInProgressDoesNotHideTodaysNextEvent() {
        let now = date(calendar, 2026, 11, 24, 10, 0)
        let meeting = event(date(calendar, 2026, 11, 24, 14, 0), date(calendar, 2026, 11, 24, 15, 0), title: "Meeting")
        let summary = NextEventSummary.summarize(events: [hotel(in: calendar), meeting], now: now, calendar: calendar)
        #expect(summary?.event == meeting)
        #expect(summary?.isInProgress == false)
        #expect(summary?.minutesUntilStart == 240)
        #expect(summary?.label == "Meeting · in 4h")
    }

    @Test func aMultiDayTimedEventAloneFallsBackToNoSummary() {
        let stay = hotel(in: calendar)
        for now in [
            date(calendar, 2026, 11, 23, 13, 0), // before it starts
            date(calendar, 2026, 11, 24, 10, 0), // a middle day
            date(calendar, 2026, 11, 26, 10, 30), // the last day, before it ends
        ] {
            #expect(NextEventSummary.summarize(events: [stay], now: now, calendar: calendar) == nil)
        }
    }

    @Test func aShortEventInProgressStillWinsDuringAMultiDayEvent() {
        let now = date(calendar, 2026, 11, 24, 10, 0)
        let workshop = event(date(calendar, 2026, 11, 24, 9, 30), date(calendar, 2026, 11, 24, 11, 0), title: "Workshop")
        let summary = NextEventSummary.summarize(events: [hotel(in: calendar), workshop], now: now, calendar: calendar)
        #expect(summary?.event == workshop)
        #expect(summary?.label == "Workshop · Now")
    }

    @Test func anEventLastingExactlyOneCalendarDayIsSkippedButOneMinuteShorterIsShown() {
        let now = date(calendar, 2026, 11, 20, 10, 0)
        let start = date(calendar, 2026, 11, 20, 9, 0)
        let wholeDay = event(start, date(calendar, 2026, 11, 21, 9, 0), title: "Shift")
        #expect(NextEventSummary.summarize(events: [wholeDay], now: now, calendar: calendar) == nil)

        let almost = event(start, date(calendar, 2026, 11, 21, 8, 59), title: "Shift")
        #expect(NextEventSummary.summarize(events: [almost], now: now, calendar: calendar)?.label == "Shift · Now")
    }

    @Test func multiDayClassificationFollowsTheWallClockAcrossDaylightSavingChanges() {
        // Spring forward on 2026-03-29: 23 hours elapsed, but a whole calendar day.
        let spring = event(date(calendar, 2026, 3, 28, 12, 0), date(calendar, 2026, 3, 29, 12, 0), title: "Spring")
        #expect(NextEventSummary.summarize(events: [spring], now: date(calendar, 2026, 3, 29, 10, 0), calendar: calendar) == nil)

        // Fall back on 2026-10-25: 24.5 hours elapsed, but short of 12:00 the next day.
        let fall = event(date(calendar, 2026, 10, 24, 12, 0), date(calendar, 2026, 10, 25, 11, 30), title: "Fall")
        let fallSummary = NextEventSummary.summarize(events: [fall], now: date(calendar, 2026, 10, 25, 10, 0), calendar: calendar)
        #expect(fallSummary?.label == "Fall · Now")
    }

    @Test func skipsMultiDayEventsInATimeZoneEastOfUTC() {
        let tokyo = gregorian("Asia/Tokyo")
        let now = date(tokyo, 2026, 11, 24, 10, 0)
        let meeting = event(date(tokyo, 2026, 11, 24, 14, 0), date(tokyo, 2026, 11, 24, 15, 0), title: "Meeting")
        let summary = NextEventSummary.summarize(events: [hotel(in: tokyo), meeting], now: now, calendar: tokyo)
        #expect(summary?.event == meeting)
        #expect(summary?.label == "Meeting · in 4h")
    }
}
