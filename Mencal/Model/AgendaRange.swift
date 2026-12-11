import Foundation

/// How much ahead of the selected day the agenda shows in the dropdown panel.
nonisolated enum AgendaRangeMode: String, CaseIterable, Identifiable, Sendable {
    case selectedDay
    case upcomingWeek

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .selectedDay: "Selected day"
        case .upcomingWeek: "Upcoming week (automatic)"
        }
    }
}

nonisolated extension PrefKey {
    /// Whether the agenda shows only the selected day or also looks ahead up to 7 days
    /// when the selected day has few upcoming events (`AgendaRangeMode`).
    static let agendaRange = "calendar.agendaRange"
}

nonisolated extension PrefDefault {
    static let agendaRange = AgendaRangeMode.selectedDay
}

/// Automatic upcoming-week lookahead for quiet days: pulls up to 7 days after
/// `selectedDay` when viewing today with at most 2 upcoming events,
/// capping the combined inline count at 8 distinct events.
enum AgendaRange {
    nonisolated static let maxLookaheadDays = 7
    nonisolated static let maxTriggerUpcomingEvents = 2
    nonisolated static let maxTotalUpcomingEvents = 8

    nonisolated struct UpcomingDayGroup: Equatable, Sendable, Identifiable {
        let day: Date
        let title: String
        let events: [CalendarEvent]

        var id: Date { day }
    }

    /// One event occurrence, however many days it overlaps or reads it came from. A repeating
    /// event's occurrences share their identifier but not their start, so each stays distinct.
    nonisolated private struct OccurrenceKey: Hashable, Sendable {
        let calendarID: String
        let calendarItemIdentifier: String
        let start: Date

        init(_ event: CalendarEvent) {
            calendarID = event.calendarID
            calendarItemIdentifier = event.calendarItemIdentifier
            start = event.start
        }
    }

    /// Whether lookahead activates for `mode`, `selectedDay`, `today`, and the selected day's
    /// upcoming event count.
    nonisolated static func shouldLookAhead(
        mode: AgendaRangeMode,
        selectedDay: Date,
        today: Date,
        selectedUpcomingCount: Int
    ) -> Bool {
        mode == .upcomingWeek && selectedDay == today && selectedUpcomingCount <= maxTriggerUpcomingEvents
    }

    /// The `count` consecutive day starts immediately after `selectedDay`.
    static func windowDays(
        after selectedDay: Date,
        count: Int = maxLookaheadDays,
        calendar: Calendar
    ) -> [Date] {
        guard count > 0 else { return [] }
        var days: [Date] = []
        days.reserveCapacity(count)
        var day = calendar.startOfDay(for: selectedDay)
        for _ in 0..<count {
            day = EventLayout.nextDay(after: day, calendar: calendar)
            days.append(day)
        }
        return days
    }

    /// The half-open interval of days in `windowDays` not already covered by `covered`
    /// (`[covered.start, covered.end)`), or `nil` when all lookahead days are covered.
    static func missingInterval(
        for windowDays: [Date],
        coveredBy covered: DateInterval?,
        calendar: Calendar
    ) -> DateInterval? {
        let missing: [Date]
        if let covered {
            // DateInterval.contains(_:) is closed at `end`, whereas EventFetchPlan's grid
            // interval is half-open [start, end), so bounds are checked explicitly.
            missing = windowDays.filter { $0 < covered.start || $0 >= covered.end }
        } else {
            missing = windowDays
        }
        guard let first = missing.first, let last = missing.last else { return nil }
        let end = EventLayout.nextDay(after: last, calendar: calendar)
        return DateInterval(start: first, end: end)
    }

    /// Expands the inline Upcoming section when switching to `.upcomingWeek`, leaving the
    /// persisted state unchanged for `.selectedDay`.
    nonisolated static func syncUpcomingExpanded(for agendaRange: AgendaRangeMode, defaults: UserDefaults) {
        if agendaRange == .upcomingWeek {
            defaults.set(true, forKey: PrefKey.upcomingExpanded)
        }
    }

    /// Groups non-empty days after `selectedDay`, returning `[]` unless
    /// `mode == .upcomingWeek && selectedDay == today && selectedUpcomingCount <= 2`.
    /// Each occurrence is listed once: not at all if `eventsByDay[selectedDay]` already has it,
    /// otherwise under its first lookahead day, so a multi-day event isn't repeated on every day
    /// it overlaps. Capped so `selectedUpcomingCount` plus grouped events is at most
    /// `maxTotalEvents` (8).
    static func upcomingGroups(
        mode: AgendaRangeMode,
        selectedDay: Date,
        today: Date,
        selectedUpcomingCount: Int,
        eventsByDay: [Date: DayEvents],
        calendar: Calendar,
        maxDays: Int = maxLookaheadDays,
        maxTotalEvents: Int = maxTotalUpcomingEvents,
        locale: Locale? = nil
    ) -> [UpcomingDayGroup] {
        upcomingGroups(
            mode: mode,
            selectedDay: selectedDay,
            today: today,
            selectedUpcomingCount: selectedUpcomingCount,
            eventsForDay: { eventsByDay[$0] },
            calendar: calendar,
            maxDays: maxDays,
            maxTotalEvents: maxTotalEvents,
            locale: locale
        )
    }

    static func upcomingGroups(
        mode: AgendaRangeMode,
        selectedDay: Date,
        today: Date,
        selectedUpcomingCount: Int,
        eventsForDay: (Date) -> DayEvents?,
        calendar: Calendar,
        maxDays: Int = maxLookaheadDays,
        maxTotalEvents: Int = maxTotalUpcomingEvents,
        locale: Locale? = nil
    ) -> [UpcomingDayGroup] {
        guard shouldLookAhead(
            mode: mode,
            selectedDay: selectedDay,
            today: today,
            selectedUpcomingCount: selectedUpcomingCount
        ) else {
            return []
        }

        var remaining = max(maxTotalEvents - max(selectedUpcomingCount, 0), 0)
        guard remaining > 0 else { return [] }

        var seen = Set((eventsForDay(selectedDay)?.events ?? []).map(OccurrenceKey.init))
        var groups: [UpcomingDayGroup] = []
        for day in windowDays(after: selectedDay, count: maxDays, calendar: calendar) {
            guard let dayEvents = eventsForDay(day) else { continue }
            let taken = Array(dayEvents.events.filter { !seen.contains(OccurrenceKey($0)) }.prefix(remaining))
            // Empty when every event here was already listed.
            guard !taken.isEmpty else { continue }
            seen.formUnion(taken.map(OccurrenceKey.init))
            let title = DayAgendaLogic.dayHeaderTitle(
                for: day,
                today: today,
                calendar: calendar,
                locale: locale
            )
            groups.append(UpcomingDayGroup(day: day, title: title, events: taken))
            remaining -= taken.count
            if remaining == 0 { break }
        }
        return groups
    }
}

/// Pure state machine tracking lookahead event fetches across key changes, cache hits,
/// cancellations, and late async completions.
nonisolated struct LookaheadFetchState<Key: Equatable & Sendable> {
    enum Action: Equatable, Sendable {
        case none
        case cancelOnly
        case startFetch(Key)
    }

    private(set) var committedKey: Key?
    private(set) var pendingKey: Key?
    private(set) var events: [Date: DayEvents] = [:]

    /// Reconciles the fetch state against `desired` and an optional synchronous `cached` lookup.
    /// Clears stale `events` immediately on key change or `nil` desired, and avoids cancelling
    /// when an in-flight fetch for `desired` is already pending.
    mutating func reconcile(desired: Key?, cached: [Date: DayEvents]? = nil) -> Action {
        guard let desired else {
            let hadPending = pendingKey != nil
            committedKey = nil
            pendingKey = nil
            events = [:]
            return hadPending ? .cancelOnly : .none
        }

        if committedKey == desired || pendingKey == desired {
            return .none
        }

        let hadPending = pendingKey != nil
        committedKey = nil
        pendingKey = nil
        events = [:]

        if let cached {
            committedKey = desired
            events = cached
            return hadPending ? .cancelOnly : .none
        }

        pendingKey = desired
        return .startFetch(desired)
    }

    /// Commits async `events` only if `key` matches the currently pending fetch.
    mutating func finish(key: Key, events: [Date: DayEvents]) -> Bool {
        guard pendingKey == key else { return false }
        pendingKey = nil
        committedKey = key
        self.events = events
        return true
    }

    /// Clears all committed, pending, and cached lookahead state.
    mutating func reset() {
        committedKey = nil
        pendingKey = nil
        events = [:]
    }
}
