import Foundation
import Testing
@testable import Mencal

/// When the menu rebuilds the selected day's items (DaySelection.showsSameItems): only when
/// something they show changed, so a sync that changed nothing visible keeps the highlight, an open
/// submenu and the rows under the pointer.
@MainActor
@Suite struct DaySelectionTests {
    private let calendar = gregorian("Europe/London")
    private var day: Date { date(calendar, 2027, 2, 14) }
    private let meeting: CalendarEvent = {
        let calendar = gregorian("Europe/London")
        return event(date(calendar, 2027, 2, 14, 10), date(calendar, 2027, 2, 14, 11), title: "Meeting", itemID: "meeting")
    }()

    private func events(_ list: CalendarEvent...) -> DayEvents {
        var day = DayEvents()
        list.forEach { day.append($0, cap: 100) }
        return day
    }

    private func selection(
        day: Date? = nil, today: Date? = nil, now: Date? = nil, calendar: Calendar? = nil,
        events: DayEvents? = nil, width: CGFloat = 294,
        upcomingDays: [AgendaRange.UpcomingDayGroup] = []
    ) -> DaySelection {
        DaySelection(day: day ?? self.day, today: today ?? self.day, now: now ?? date(self.calendar, 2027, 2, 14, 9),
                     calendar: calendar ?? self.calendar, events: events ?? self.events(meeting), width: width,
                     upcomingDays: upcomingDays)
    }

    @Test func theSameSelectionShowsTheSameItems() {
        #expect(selection().showsSameItems(as: selection()))
        // A later time that finishes nothing more: the same rows.
        #expect(selection(now: date(calendar, 2027, 2, 14, 9, 30)).showsSameItems(as: selection()))
    }

    @Test func anotherDayRebuilds() {
        #expect(!selection(day: date(calendar, 2027, 2, 15)).showsSameItems(as: selection()))
    }

    @Test func anotherTodayRebuilds() {
        #expect(!selection(today: date(calendar, 2027, 2, 13)).showsSameItems(as: selection()))
    }

    @Test func anotherWidthRebuilds() {
        #expect(!selection(width: 316).showsSameItems(as: selection()))
    }

    @Test func anotherCalendarRebuilds() {
        var sundayFirst = calendar
        sundayFirst.firstWeekday = 1
        #expect(!selection(calendar: sundayFirst).showsSameItems(as: selection()))
    }

    @Test func otherEventsRebuild() {
        let lunch = event(date(calendar, 2027, 2, 14, 12), date(calendar, 2027, 2, 14, 13), title: "Lunch", itemID: "lunch")
        #expect(!selection(events: events(meeting, lunch)).showsSameItems(as: selection()))
        #expect(!selection(events: events()).showsSameItems(as: selection()))
    }

    @Test func anEventFinishingRebuilds() {
        // Today, once the meeting has ended, it moves under "earlier events".
        let after = selection(now: date(calendar, 2027, 2, 14, 11, 30))
        #expect(after.split.past.count == 1)
        #expect(!after.showsSameItems(as: selection()))
    }

    @Test func anEventStartingNowRebuilds() {
        // Crossing the event's start toggles the live "Now" badge on today's agenda.
        let beforeStart = selection(now: date(calendar, 2027, 2, 14, 9, 59))
        let duringEvent = selection(now: date(calendar, 2027, 2, 14, 10, 0))
        #expect(!duringEvent.showsSameItems(as: beforeStart))
    }

    @Test func changingUpcomingWeekGroupsRebuilds() {
        let tomorrow = date(calendar, 2027, 2, 15)
        let tomorrowEvent = event(
            date(calendar, 2027, 2, 15, 10),
            date(calendar, 2027, 2, 15, 11),
            title: "Tomorrow Sync",
            itemID: "sync"
        )
        let group = AgendaRange.UpcomingDayGroup(day: tomorrow, title: "Tomorrow Monday 15 February", events: [tomorrowEvent])
        #expect(!selection(upcomingDays: [group]).showsSameItems(as: selection()))
    }
}
