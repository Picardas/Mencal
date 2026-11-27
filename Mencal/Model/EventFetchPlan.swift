import Foundation

/// What the calendar's shown events depend on: the grid, the selected day when navigation has left
/// it outside the grid, the calendar data's revision and the all-day filter.
nonisolated struct FetchKey: Equatable, Sendable {
    var grid: DateInterval
    /// The selected day, when navigation has left it outside the grid.
    var extraDay: Date?
    var revision: Int
    var showAllDayEvents: Bool
}

/// The calendar view's event decisions, kept free of the view so they can be tested: which events a
/// key needs, whether they're read now or in the background, whether a finished read is still
/// wanted, and how the selected day outside the grid joins the grid's days. The view keeps the state
/// and the read's `Task`.
///
/// MainActor, unlike Model's other pure types, because `EventLayout` and `DayEvents`, which it
/// groups with, are.
enum EventFetchPlan {
    /// How the events for a key are read.
    enum Read: Equatable {
        /// Already cached on `CalendarStore`: read synchronously without starting a task.
        case now
        /// Off the main thread, published when the read ends if its key is still current.
        case background
    }

    struct Decision: Equatable {
        var read: Read
        /// The selected day's events from the last read, kept when it's outside the grid and the
        /// data and filter haven't changed since.
        var keptExtraDay: DayEvents?
        /// The selected day's interval, to read when it's outside the grid and nothing was kept.
        var extraInterval: DateInterval?
    }

    /// The key for `displayedMonth`'s grid, with `selectedDay` as its extra day if it's outside it.
    static func key(
        displayedMonth: Date, selectedDay: Date, calendar: Calendar, revision: Int, showAllDayEvents: Bool
    ) -> FetchKey? {
        key(days: EventLayout.gridDays(for: displayedMonth, calendar: calendar), selectedDay: selectedDay,
            calendar: calendar, revision: revision, showAllDayEvents: showAllDayEvents)
    }

    /// The same, from the grid's days already worked out (`EventLayout.gridDays`), so a body that
    /// draws them works them out once.
    static func key(
        days: [Date], selectedDay: Date, calendar: Calendar, revision: Int, showAllDayEvents: Bool
    ) -> FetchKey? {
        guard let first = days.first, let last = days.last else { return nil }
        let end = EventLayout.nextDay(after: last, calendar: calendar)
        let isInGrid = selectedDay >= first && selectedDay < end
        return FetchKey(
            grid: DateInterval(start: first, end: end),
            extraDay: isInGrid ? nil : selectedDay,
            revision: revision,
            showAllDayEvents: showAllDayEvents
        )
    }

    /// How to show `key`'s events, given the key they were last read with (`loaded`, nil before the
    /// first read) and the events shown for a day (`eventsOn`). `isCached` asks the store whether an
    /// interval has been read; each lookup marks that interval most recently used, so the lookups are
    /// made as they always were: the grid first, then the extra day only if the grid was read.
    static func decide(
        key: FetchKey, loaded: FetchKey?, eventsOn: (Date) -> DayEvents?, isCached: (DateInterval) -> Bool,
        calendar: Calendar
    ) -> Decision {
        // A selected day outside the grid keeps the events already read for it, unless the data or
        // filter changed since.
        let isSameData = loaded?.revision == key.revision && loaded?.showAllDayEvents == key.showAllDayEvents
        let kept = key.extraDay.flatMap { isSameData ? eventsOn($0) : nil }
        let extraInterval = key.extraDay.flatMap { day in
            kept == nil ? DateInterval(start: day, end: EventLayout.nextDay(after: day, calendar: calendar)) : nil
        }
        let isRead = isCached(key.grid) && (extraInterval.map(isCached) ?? true)
        return Decision(read: isRead ? .now : .background, keptExtraDay: kept, extraInterval: extraInterval)
    }

    /// Whether a background read for `key` is still wanted: navigation or a change may have moved
    /// on while it ran.
    static func isCurrent(_ key: FetchKey, current: FetchKey?) -> Bool {
        key == current
    }

    /// The events by day for `key`: the grid's `gridDays`, then the extra day, from what was kept for
    /// it or else from `extraEvents`. All-day and multi-day events are left out unless the key shows
    /// them (the key's filter is the view's: the sync path builds the key just then, and the
    /// background path publishes only for the current key).
    static func buckets(
        key: FetchKey, grid: [CalendarEvent], gridDays: [Date], kept: DayEvents?, extraEvents: [CalendarEvent]?,
        calendar: Calendar
    ) -> [Date: DayEvents] {
        func shown(_ events: [CalendarEvent]) -> [CalendarEvent] {
            key.showAllDayEvents ? events : events.filter { !$0.isAllDayOrMultiDay(in: calendar) }
        }
        var buckets = EventLayout.group(shown(grid), dayStarts: gridDays, end: key.grid.end)
        if let extraDay = key.extraDay {
            if let kept {
                buckets[extraDay] = kept
            } else if let extraEvents {
                let next = EventLayout.nextDay(after: extraDay, calendar: calendar)
                buckets.merge(EventLayout.group(shown(extraEvents), dayStarts: [extraDay], end: next)) { $1 }
            }
        }
        return buckets
    }
}
