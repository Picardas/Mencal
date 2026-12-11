import CoreGraphics
import EventKit
import os

/// Every EventKit call Mencal makes, on one serial queue. The store is created there on first use
/// and never leaves it; only value copies (`CalendarInfo`, `CalendarEvent`) come back. It never
/// calls `save`, `remove` or `commit`.
actor EventReader: EventReading {
    private let queue = DispatchSerialQueue(
        label: "com.picardas.Mencal.EventReader", qos: .userInitiated, autoreleaseFrequency: .workItem
    )
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private static let log = Logger(category: "EventReader")

    /// Created on first use: the first opening, Settings, or the access request.
    private var store: EKEventStore?

    private var eventStore: EKEventStore {
        if let store { return store }
        let created = EKEventStore()
        store = created
        return created
    }

    /// Reading events needs "Full Access"; macOS has no read-only level.
    func requestFullAccess() async throws -> Bool {
        try await eventStore.requestFullAccessToEvents()
    }

    /// A store created before access was granted must be reset to see data. A store not created
    /// yet needs nothing; returns whether one existed.
    func resetIfCreated() -> Bool {
        let hadStore = store != nil
        store?.reset()
        return hadStore
    }

    /// All calendars, sorted by account, then title.
    func calendars() -> [CalendarInfo] {
        Self.sorted(eventStore.calendars(for: .event).map { calendar in
            CalendarInfo(
                id: calendar.calendarIdentifier,
                title: DisplayText.line(calendar.title),
                account: DisplayText.line(calendar.source?.title ?? ""),
                color: Self.color(of: calendar),
                identity: Self.identity(of: calendar)
            )
        })
    }

    static func sorted(_ calendars: [CalendarInfo]) -> [CalendarInfo] {
        calendars.sorted { a, b in
            let byAccount = a.account.localizedStandardCompare(b.account)
            if byAccount != .orderedSame { return byAccount == .orderedAscending }
            // Two accounts can share a name: keep each one's calendars together.
            if a.identity.sourceID != b.identity.sourceID { return a.identity.sourceID < b.identity.sourceID }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }

    /// Event occurrences overlapping `interval` in the calendars not hidden, in display order.
    /// Nil if the task was canceled before the read finished: a partial list must never be kept.
    func events(in interval: DateInterval, hidden: HiddenCalendars) -> [CalendarEvent]? {
        let store = eventStore
        let all = store.calendars(for: .event)
        // Resolved against every calendar there is now, so an orphan adopts only a unique match.
        let hiddenIDs = hidden.hiddenIDs(among: all.map(Self.identity(of:)))
        let calendars = all.filter { !hiddenIDs.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }
        let started = ContinuousClock.now
        // Per-calendar values once, not once per event; each event shares its calendar's strings.
        let details = Dictionary(
            calendars.map { calendar in
                (calendar.calendarIdentifier,
                 CalendarDetails(id: calendar.calendarIdentifier, title: DisplayText.line(calendar.title), color: Self.color(of: calendar)))
            },
            uniquingKeysWith: { first, _ in first }
        )
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: calendars)
        let read = Self.collect({ each in
            withoutActuallyEscaping(each) { each in
                store.enumerateEvents(matching: predicate) { event, stop in
                    if !each(event) { stop.pointee = true }
                }
            }
        }, transform: { event in
            // Each EKEvent (and its attendees) is released as soon as it's copied.
            autoreleasepool { Self.value(of: event, details: details) }
        })
        guard var events = read else { return nil }
        events.sort(by: CalendarStore.displayOrder)
        let ms = (ContinuousClock.now - started) / .milliseconds(1)
        Self.log.info("Read \(events.count, privacy: .public) events in \(ms, format: .fixed(precision: 1), privacy: .public) ms, main thread: \(Thread.isMainThread, privacy: .public)")
        return events
    }

    /// Collects values from a callback enumeration, stopping as soon as the task is canceled.
    /// A canceled read gives nil, never a partial list.
    nonisolated static func collect<Item, Value>(
        _ enumerate: (_ each: (Item) -> Bool) -> Void,
        transform: (Item) -> Value?
    ) -> [Value]? {
        var values: [Value] = []
        var isCancelled = false
        withoutActuallyEscaping(transform) { transform in
            enumerate { item in
                if Task.isCancelled {
                    isCancelled = true
                    return false
                }
                if let value = transform(item) { values.append(value) }
                return true
            }
        }
        return isCancelled ? nil : values
    }

    struct CalendarDetails {
        let id: String
        let title: String
        let color: CGColor
    }

    static func value(of event: EKEvent, details: [String: CalendarDetails]) -> CalendarEvent? {
        // EventKit's properties are implicitly unwrapped; skip items caught mid-sync rather than crash:
        // here one without a calendar, start, or end.
        guard let calendar = event.calendar,
              let details = details[calendar.calendarIdentifier],
              let start = event.startDate,
              let end = event.endDate
        else { return nil }
        let isCanceled = event.status == .canceled
        let participation = isCanceled
            ? (isDeclined: false, status: ParticipationStatus.unknown)
            : currentUserParticipation(event)
        guard let record = EventRecord(
            calendarItemIdentifier: event.calendarItemIdentifier,
            title: event.title,
            location: event.location,
            start: start,
            end: end,
            isAllDay: event.isAllDay,
            isCanceled: isCanceled,
            isDeclinedByCurrentUser: { participation.isDeclined },
            url: { event.url },
            notes: { event.hasNotes ? event.notes : nil },
            participation: { participation.status }
        ) else { return nil }
        return CalendarEvent(record, calendarID: details.id, calendarTitle: details.title, color: details.color)
    }

    /// Resolves whether the user declined the invitation and their participation status. Only the
    /// user's own response is read, and the guest list only as far as the user.
    private static func currentUserParticipation(_ event: EKEvent) -> (isDeclined: Bool, status: ParticipationStatus) {
        guard event.hasAttendees, let attendees = event.attendees else { return (false, .unknown) }
        return EventRecord.currentUserParticipation(attendees.lazy.map {
            Attendee(isCurrentUser: $0.isCurrentUser, response: response(to: $0.participantStatus))
        })
    }

    /// EventKit's participant status as Mencal's own.
    static func response(to status: EKParticipantStatus) -> AttendeeResponse {
        switch status {
        case .accepted: .accepted
        case .declined: .declined
        case .tentative: .tentative
        case .pending: .pending
        default: .other
        }
    }

    private static func identity(of calendar: EKCalendar) -> CalendarIdentity {
        CalendarIdentity(id: calendar.calendarIdentifier, sourceID: calendar.source?.sourceIdentifier ?? "",
                         account: calendar.source?.title ?? "", title: calendar.title)
    }

    nonisolated static let fallbackColor = CGColor(srgbRed: 0, green: 0.478, blue: 1, alpha: 1)

    nonisolated static func color(of calendar: EKCalendar) -> CGColor {
        calendar.cgColor ?? Self.fallbackColor
    }
}
