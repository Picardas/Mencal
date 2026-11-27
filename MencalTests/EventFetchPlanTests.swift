import Foundation
import Testing
@testable import Mencal

/// The calendar view's event decisions (EventFetchPlan), without the view: the view-level behavior
/// they produce is pinned by CalendarMenuViewTests.
@MainActor
@Suite struct EventFetchPlanTests {
    private let calendar = gregorian("Europe/London")

    /// February 2027's grid, with 14 February selected, or another day if given.
    private func key(selected: Date? = nil, month: Int = 2, revision: Int = 0, showAllDay: Bool = true) -> FetchKey {
        EventFetchPlan.key(
            displayedMonth: date(calendar, 2027, month, 1), selectedDay: selected ?? date(calendar, 2027, 2, 14),
            calendar: calendar, revision: revision, showAllDayEvents: showAllDay
        )!
    }

    private var february14: DateInterval { DateInterval(start: date(calendar, 2027, 2, 14), end: date(calendar, 2027, 2, 15)) }

    private func dayEvents(_ titles: String...) -> DayEvents {
        var day = DayEvents()
        for title in titles {
            day.append(event(date(calendar, 2027, 2, 14, 10), date(calendar, 2027, 2, 14, 11), title: title), cap: 100)
        }
        return day
    }

    /// Records each `isCached` lookup, answering from `cached`.
    private final class Lookups {
        var asked: [DateInterval] = []
        let cached: Set<DateInterval>
        init(_ cached: Set<DateInterval> = []) { self.cached = cached }
        func isCached(_ interval: DateInterval) -> Bool {
            asked.append(interval)
            return cached.contains(interval)
        }
    }

    private func decide(_ key: FetchKey, loaded: FetchKey?, kept: DayEvents? = nil, _ lookups: Lookups = Lookups()) -> EventFetchPlan.Decision {
        EventFetchPlan.decide(key: key, loaded: loaded, eventsOn: { _ in kept }, isCached: lookups.isCached, calendar: calendar)
    }

    // MARK: - The key

    @Test func theKeyIsTheMonthsSixWeeksAndTheSelectedDayOnlyWhenOutsideThem() {
        let february = key()
        #expect(february.grid.start == date(calendar, 2027, 2, 1))  // a Monday
        #expect(february.grid.end == date(calendar, 2027, 3, 15))
        #expect(february.extraDay == nil)
        let march = key(month: 3)
        #expect(march.extraDay == date(calendar, 2027, 2, 14))
    }

    // MARK: - Now or in the background

    @Test func aColdFirstLayoutReadsInTheBackground() {
        let decision = decide(key(), loaded: nil)
        #expect(decision == .init(read: .background, keptExtraDay: nil, extraInterval: nil))
    }

    @Test func aWarmFirstLayoutReadsNow() {
        let february = key()
        let decision = decide(february, loaded: nil, Lookups([february.grid]))
        #expect(decision == .init(read: .now, keptExtraDay: nil, extraInterval: nil))
    }

    @Test func aMonthAlreadyReadIsShownWithoutWaiting() {
        let march = key(month: 3)
        let lookups = Lookups([march.grid])
        let decision = decide(march, loaded: key(), kept: dayEvents("Meeting"), lookups)
        #expect(decision.read == .now)
    }

    @Test func aMonthNotYetReadIsReadInTheBackground() {
        let decision = decide(key(month: 4), loaded: key())
        #expect(decision.read == .background)
    }

    // MARK: - The selected day outside the grid

    @Test func aSelectedDayOutsideTheGridKeepsItsEventsWhenNothingChanged() {
        let lookups = Lookups()
        let meeting = dayEvents("Meeting")
        let decision = decide(key(month: 3), loaded: key(), kept: meeting, lookups)
        #expect(decision.keptExtraDay == meeting)
        #expect(decision.extraInterval == nil)
        // Only the grid is looked up.
        #expect(lookups.asked == [key(month: 3).grid])
    }

    @Test(arguments: [(1, true), (0, false)])
    func aSelectedDayOutsideTheGridIsReadAgainAfterAChange(revision: Int, showAllDay: Bool) {
        // Another revision, or the all-day filter changed: what was kept is stale.
        let march = key(month: 3, revision: revision, showAllDay: showAllDay)
        let decision = decide(march, loaded: key(), kept: dayEvents("Meeting"))
        #expect(decision.keptExtraDay == nil)
        #expect(decision.extraInterval == february14)
        #expect(decision.read == .background)
    }

    @Test func aDayOutsideTheGridWithNothingKeptIsReadToo() {
        // The day had no events, so nothing was kept for it.
        let decision = decide(key(month: 3), loaded: key(), kept: nil)
        #expect(decision.extraInterval == february14)
    }

    @Test func bothTheGridAndTheExtraDayMustBeReadToShowNow() {
        let march = key(month: 3, revision: 1)
        #expect(decide(march, loaded: key(), Lookups([march.grid])).read == .background)
        #expect(decide(march, loaded: key(), Lookups([february14])).read == .background)
        #expect(decide(march, loaded: key(), Lookups([march.grid, february14])).read == .now)
    }

    /// Each lookup marks an interval most recently used in the store's cache, so they're made as
    /// before the plan: the grid first, the extra day only if the grid was read, even on the first layout.
    @Test func theCacheIsAskedInTheSameOrderAsBefore() {
        let march = key(month: 3, revision: 1)
        let missed = Lookups()
        _ = decide(march, loaded: key(), missed)
        #expect(missed.asked == [march.grid])
        let hit = Lookups([march.grid])
        _ = decide(march, loaded: key(), hit)
        #expect(hit.asked == [march.grid, february14])
        let first = Lookups()
        _ = decide(key(), loaded: nil, first)
        #expect(first.asked == [key().grid])
    }

    // MARK: - A finished read

    @Test func aReadOvertakenByNavigationIsDropped() {
        let march = key(month: 3)
        #expect(EventFetchPlan.isCurrent(march, current: march))
        #expect(!EventFetchPlan.isCurrent(march, current: key(month: 4)))
        #expect(!EventFetchPlan.isCurrent(march, current: key(month: 3, revision: 1)))
        #expect(!EventFetchPlan.isCurrent(march, current: nil))
    }

    // MARK: - The days

    @Test func bucketsMergeTheExtraDay() {
        let march = key(month: 3)
        let days = EventLayout.gridDays(for: date(calendar, 2027, 3, 1), calendar: calendar)
        let inMarch = event(date(calendar, 2027, 3, 3, 9), date(calendar, 2027, 3, 3, 10), title: "March")
        let read = event(date(calendar, 2027, 2, 14, 12), date(calendar, 2027, 2, 14, 13), title: "Read")
        let titles: ([Date: DayEvents], Date) -> [String]? = { $0[$1]?.events.map(\.title) }

        // Kept wins over anything read.
        let kept = EventFetchPlan.buckets(key: march, grid: [inMarch], gridDays: days, kept: dayEvents("Kept"),
                                          extraEvents: [read], calendar: calendar)
        #expect(titles(kept, date(calendar, 2027, 3, 3)) == ["March"])
        #expect(titles(kept, february14.start) == ["Kept"])
        // Else what was read for it.
        let merged = EventFetchPlan.buckets(key: march, grid: [inMarch], gridDays: days, kept: nil,
                                            extraEvents: [read], calendar: calendar)
        #expect(titles(merged, february14.start) == ["Read"])
        // Neither: the day has no events.
        let neither = EventFetchPlan.buckets(key: march, grid: [inMarch], gridDays: days, kept: nil,
                                             extraEvents: nil, calendar: calendar)
        #expect(neither[february14.start] == nil)
    }

    @Test func allDayEventsAreLeftOutWhenHidden() {
        let days = EventLayout.gridDays(for: date(calendar, 2027, 2, 1), calendar: calendar)
        let allDay = event(date(calendar, 2027, 2, 14), date(calendar, 2027, 2, 15), allDay: true, title: "Holiday")
        let timed = event(date(calendar, 2027, 2, 14, 10), date(calendar, 2027, 2, 14, 11), title: "Meeting")
        let shown = EventFetchPlan.buckets(key: key(showAllDay: true), grid: [allDay, timed], gridDays: days,
                                           kept: nil, extraEvents: nil, calendar: calendar)
        #expect(shown[february14.start]?.events.map(\.title) == ["Holiday", "Meeting"])
        let hidden = EventFetchPlan.buckets(key: key(showAllDay: false), grid: [allDay, timed], gridDays: days,
                                            kept: nil, extraEvents: nil, calendar: calendar)
        #expect(hidden[february14.start]?.events.map(\.title) == ["Meeting"])
    }
}
