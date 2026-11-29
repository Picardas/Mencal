import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import Mencal

/// The month grid's shared work: its days come from the calendar view, worked out once, and a
/// day's spoken date reads as it did before the format was kept.
@MainActor
@Suite struct MonthGridTests {
    /// The expression each cell evaluated before the format was kept.
    private func before(_ day: Date, _ calendar: Calendar) -> String {
        day.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.wide).day().month(.wide).year())
    }

    @Test func aDaysSpokenDateIsWhatItWas() {
        let london = gregorian("Europe/London")
        for day in [date(london, 2026, 11, 20), date(london, 2027, 2, 28), date(london, 2026, 3, 29)] {
            #expect(MonthGrid.spokenDate(day, calendar: london) == before(day, london))
            // Kept, then read again: the same.
            #expect(MonthGrid.spokenDate(day, calendar: london) == before(day, london))
        }
    }

    @Test func aSpokenDateInAnotherCalendarSystemIsWhatItWas() {
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        var hebrew = Calendar(identifier: .hebrew)
        hebrew.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
        let day = Date(timeIntervalSince1970: 1_795_348_800)
        #expect(MonthGrid.spokenDate(day, calendar: japanese) == before(day, japanese))
        #expect(MonthGrid.spokenDate(day, calendar: hebrew) == before(day, hebrew))
        // Each calendar keeps its own format.
        #expect(MonthGrid.spokenDate(day, calendar: japanese) != MonthGrid.spokenDate(day, calendar: hebrew))
    }

    @Test func theGridDaysArePassedThroughUnchanged() {
        let london = gregorian("Europe/London")
        for month in [date(london, 2026, 11, 1), date(london, 2027, 2, 1), date(london, 2027, 8, 1)] {
            let days = EventLayout.gridDays(for: month, calendar: london)
            let selected = date(london, 2026, 11, 20)
            #expect(EventFetchPlan.key(days: days, selectedDay: selected, calendar: london, revision: 3, showAllDayEvents: true)
                == EventFetchPlan.key(displayedMonth: month, selectedDay: selected, calendar: london, revision: 3, showAllDayEvents: true))
        }
    }

    @Test func monthGridUsesDotColorsPriorityAndHidesDotsWhenAllDayEventsAreFilteredOut() throws {
        let london = gregorian("Europe/London")
        let month = date(london, 2026, 11, 1)
        let days = EventLayout.gridDays(for: month, calendar: london)
        let mixedDay = date(london, 2026, 11, 20)
        let allDayOnlyDay = date(london, 2026, 11, 22)
        let emptyDay = date(london, 2026, 11, 23)

        let red = CGColor(red: 1, green: 0, blue: 0, alpha: 1)
        let blue = CGColor(red: 0, green: 0, blue: 1, alpha: 1)
        let orange = CGColor(red: 1, green: 0.5, blue: 0, alpha: 1)
        let yellow = CGColor(red: 1, green: 1, blue: 0, alpha: 1)

        func makeEvent(
            id: String,
            calendarID: String,
            color: CGColor,
            start: Date,
            end: Date,
            allDay: Bool = false
        ) -> CalendarEvent {
            CalendarEvent(
                calendarItemIdentifier: id,
                calendarID: calendarID,
                calendarTitle: calendarID,
                title: id,
                start: start,
                end: end,
                isAllDay: allDay,
                location: nil,
                color: color
            )
        }

        let events = [
            makeEvent(id: "all-day", calendarID: "cal-allday", color: yellow, start: mixedDay, end: mixedDay.addingTimeInterval(3600), allDay: true),
            makeEvent(id: "multi-day", calendarID: "cal-multi", color: orange, start: date(london, 2026, 11, 20, 8), end: date(london, 2026, 11, 21, 9)),
            makeEvent(id: "timed-1", calendarID: "cal-timed-1", color: red, start: date(london, 2026, 11, 20, 9), end: date(london, 2026, 11, 20, 10)),
            makeEvent(id: "timed-1b", calendarID: "cal-timed-1", color: red, start: date(london, 2026, 11, 20, 11), end: date(london, 2026, 11, 20, 12)),
            makeEvent(id: "timed-2", calendarID: "cal-timed-2", color: blue, start: date(london, 2026, 11, 20, 14), end: date(london, 2026, 11, 20, 15)),
            makeEvent(id: "only-allday", calendarID: "cal-allday", color: yellow, start: allDayOnlyDay, end: allDayOnlyDay.addingTimeInterval(3600), allDay: true),
        ]

        let showAllKey = try #require(EventFetchPlan.key(
            days: days, selectedDay: mixedDay, calendar: london, revision: 1, showAllDayEvents: true
        ))
        let showAllBuckets = EventFetchPlan.buckets(
            key: showAllKey, grid: events, gridDays: days, kept: nil, extraEvents: nil, calendar: london
        )
        let showAllGrid = MonthGrid(
            calendar: london,
            month: month,
            days: days,
            today: mixedDay,
            selectedDay: .constant(mixedDay),
            eventsByDay: showAllBuckets,
            showWeekNumbers: false,
            dimWeekends: true,
            isInteractive: true
        )
        // Up to 3 distinct colors: timed (< 24h) calendars first, then multi-day (>= 24h), pushing all-day past the limit.
        #expect(showAllGrid.dotColors(for: mixedDay) == [red, blue, orange])
        #expect(showAllGrid.dotColors(for: allDayOnlyDay) == [yellow])
        #expect(showAllGrid.dotColors(for: emptyDay).isEmpty)

        let hideAllDayKey = try #require(EventFetchPlan.key(
            days: days, selectedDay: mixedDay, calendar: london, revision: 1, showAllDayEvents: false
        ))
        let hideAllDayBuckets = EventFetchPlan.buckets(
            key: hideAllDayKey, grid: events, gridDays: days, kept: nil, extraEvents: nil, calendar: london
        )
        let hideAllDayGrid = MonthGrid(
            calendar: london,
            month: month,
            days: days,
            today: mixedDay,
            selectedDay: .constant(mixedDay),
            eventsByDay: hideAllDayBuckets,
            showWeekNumbers: false,
            dimWeekends: true,
            isInteractive: true
        )
        #expect(hideAllDayGrid.dotColors(for: mixedDay) == [red, blue])
        #expect(hideAllDayGrid.dotColors(for: allDayOnlyDay).isEmpty)
        #expect(hideAllDayGrid.dotColors(for: emptyDay).isEmpty)
    }

    @Test func calendarCellMarkForegroundFollowsSystemSemanticStyles() throws {
        @MainActor func render(_ style: AnyShapeStyle, appearance: NSAppearance.Name) throws -> Data {
            let window = NSWindow(
                contentRect: NSRect(x: -4000, y: -4000, width: 26, height: 26),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearance)
            window.contentViewController = NSHostingController(
                rootView: Text("20")
                    .font(.callout.bold())
                    .foregroundStyle(style)
                    .frame(width: MonthGrid.dayCircle, height: MonthGrid.dayCircle)
            )
            defer { window.close() }
            let view = try #require(window.contentView)
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            window.displayIfNeeded()
            let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            return try #require(rep.tiffRepresentation)
        }

        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let current = try render(CalendarCellMark<Circle>.foreground(isCurrent: true, isOutside: true, isDimmedWeekend: true), appearance: appearance)
            let expectedCurrent = try render(AnyShapeStyle(Color(nsColor: .alternateSelectedControlTextColor)), appearance: appearance)
            #expect(current == expectedCurrent)
            // The window is never ordered in: the renders must still differ, or the matches prove nothing.
            #expect(try render(AnyShapeStyle(.primary), appearance: appearance) != render(AnyShapeStyle(.tertiary), appearance: appearance))

            let outside = try render(CalendarCellMark<Circle>.foreground(isCurrent: false, isOutside: true, isDimmedWeekend: true), appearance: appearance)
            let expectedOutside = try render(AnyShapeStyle(.tertiary), appearance: appearance)
            #expect(outside == expectedOutside)

            let weekend = try render(CalendarCellMark<Circle>.foreground(isCurrent: false, isOutside: false, isDimmedWeekend: true), appearance: appearance)
            let expectedWeekend = try render(AnyShapeStyle(.secondary), appearance: appearance)
            #expect(weekend == expectedWeekend)

            let regular = try render(CalendarCellMark<Circle>.foreground(isCurrent: false, isOutside: false, isDimmedWeekend: false), appearance: appearance)
            let expectedRegular = try render(AnyShapeStyle(.primary), appearance: appearance)
            #expect(regular == expectedRegular)

            #expect(regular != weekend)
            #expect(weekend != outside)
            #expect(current != regular)
        }

        let lightRegular = try render(CalendarCellMark<Circle>.foreground(isCurrent: false, isOutside: false), appearance: .aqua)
        let darkRegular = try render(CalendarCellMark<Circle>.foreground(isCurrent: false, isOutside: false), appearance: .darkAqua)
        #expect(lightRegular != darkRegular)
    }
}
