import Foundation
import Testing
@testable import Mencal

@Suite struct EventCacheTests {
    private let calendar = gregorian("Europe/London")

    /// The interval of `month` in 2026.
    private func month(_ month: Int) -> DateInterval {
        DateInterval(start: date(calendar, 2026, month, 1), end: date(calendar, 2026, month + 1, 1))
    }

    private func events(_ month: Int) -> [CalendarEvent] {
        [event(date(calendar, 2026, month, 2, 9), date(calendar, 2026, month, 2, 10), title: "In \(month)", itemID: "event \(month)")]
    }

    @Test func eventsReadForAnIntervalComeBack() {
        var cache = EventCache()
        cache.remember(events(11), for: month(11), now: date(calendar, 2026, 11, 22))
        #expect(cache.events(in: month(11)) == events(11))
        #expect(cache.events(in: month(12)) == nil)
    }

    @Test func theLeastRecentlyUsedIntervalGoesFirstButNeverToday() {
        let today = date(calendar, 2026, 11, 22)
        var cache = EventCache()
        for number in [11, 1, 2, 3] { cache.remember(events(number), for: month(number), now: today) }
        // November (today's) is the oldest, so January goes instead.
        cache.remember(events(4), for: month(4), now: today)
        #expect(cache.intervals == [month(11), month(2), month(3), month(4)])
        // Using February makes March the least recently used.
        _ = cache.events(in: month(2))
        cache.remember(events(5), for: month(5), now: today)
        #expect(cache.intervals == [month(11), month(4), month(2), month(5)])
    }

    @Test func rememberingAnIntervalAgainReplacesIt() {
        let today = date(calendar, 2026, 11, 22)
        var cache = EventCache()
        cache.remember([], for: month(11), now: today)
        cache.remember(events(11), for: month(11), now: today)
        #expect(cache.intervals == [month(11)])
        #expect(cache.events(in: month(11)) == events(11))
    }

    @Test func trimmingKeepsOnlyTodaysInterval() {
        let today = date(calendar, 2026, 11, 22)
        var cache = EventCache()
        for number in [10, 11, 12] { cache.remember(events(number), for: month(number), now: today) }
        cache.trim(keepingIntervalsContaining: today)
        #expect(cache.intervals == [month(11)])
    }
}
