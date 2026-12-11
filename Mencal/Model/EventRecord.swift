import CoreGraphics
import Foundation

/// The current user's participation response for an event, independent of EventKit.
nonisolated enum ParticipationStatus: Sendable, Equatable, Hashable {
    case accepted, tentative, pending, unknown
}

/// One event occurrence as a calendar source gives it, before Mencal's rules apply: raw text, raw
/// times and the two facts the hide rule needs. `EventReader` copies it out of EventKit; the tests
/// read it from the `.ics` fixtures. Turning it into a `CalendarEvent` (see
/// `CalendarEvent.init?(_:calendarID:calendarTitle:color:)`) is the same code for both.
nonisolated struct EventRecord: Sendable {
    let calendarItemIdentifier: String
    /// Nil when the event has none.
    let title: String?
    let location: String?
    let start: Date
    /// May be before `start`: a feed can carry that.
    let end: Date
    let isAllDay: Bool
    let isCanceled: Bool
    /// Whether the user's own response is "declined". `EventReader` doesn't read the attendees of
    /// a canceled event, which is hidden anyway, so this is false for one.
    let isDeclinedByCurrentUser: Bool
    let url: URL?
    let notes: String?
    let participation: ParticipationStatus

    init(
        calendarItemIdentifier: String,
        title: String?,
        location: String?,
        start: Date,
        end: Date,
        isAllDay: Bool,
        isCanceled: Bool,
        isDeclinedByCurrentUser: Bool,
        url: URL? = nil,
        notes: String? = nil,
        participation: ParticipationStatus = .unknown
    ) {
        self.calendarItemIdentifier = calendarItemIdentifier
        self.title = title
        self.location = location
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.isCanceled = isCanceled
        self.isDeclinedByCurrentUser = isDeclinedByCurrentUser
        self.url = url
        self.notes = notes
        self.participation = participation
    }
}

/// An invitee's response, as the hide rule needs it. `EventReader` maps EventKit's
/// `EKParticipantStatus` to it, so Model doesn't depend on EventKit.
nonisolated enum AttendeeResponse: Sendable, Equatable {
    case accepted, declined, tentative, pending, other
}

nonisolated struct Attendee: Sendable, Equatable {
    let isCurrentUser: Bool
    let response: AttendeeResponse
}

nonisolated extension EventRecord {
    /// From a source's raw values, or nil for an item caught mid-sync without a start or an end
    /// (EventKit's properties are implicitly unwrapped). `isDeclinedByCurrentUser`, `url`, `notes`,
    /// and `participation` are asked only when the event isn't canceled or declined: a hidden event
    /// never needs its attendees, URL, or notes read.
    init?(
        calendarItemIdentifier: String, title: String?, location: String?, start: Date?, end: Date?,
        isAllDay: Bool, isCanceled: Bool, isDeclinedByCurrentUser: () -> Bool,
        url: () -> URL? = { nil }, notes: () -> String? = { nil },
        participation: () -> ParticipationStatus = { .unknown }
    ) {
        guard let start, let end else { return nil }
        let declined = !isCanceled && isDeclinedByCurrentUser()
        let hidden = isCanceled || declined
        self.init(
            calendarItemIdentifier: calendarItemIdentifier, title: title, location: location, start: start, end: end,
            isAllDay: isAllDay, isCanceled: isCanceled, isDeclinedByCurrentUser: declined,
            url: hidden ? nil : url(),
            notes: hidden ? nil : notes(),
            participation: hidden ? .unknown : participation()
        )
    }

    /// Whether the user declined the invitation: only the user's own response counts. Stops at the
    /// user, so a long guest list is read only as far as needed.
    static func isDeclinedByCurrentUser(_ attendees: some Sequence<Attendee>) -> Bool {
        attendees.contains { $0.isCurrentUser && $0.response == .declined }
    }

    /// Resolves whether the current user declined and their `ParticipationStatus`. Stops at the user.
    static func currentUserParticipation(_ attendees: some Sequence<Attendee>) -> (isDeclined: Bool, status: ParticipationStatus) {
        guard let me = attendees.first(where: { $0.isCurrentUser }) else {
            return (false, .unknown)
        }
        switch me.response {
        case .accepted: return (false, .accepted)
        case .declined: return (true, .unknown)
        case .tentative: return (false, .tentative)
        case .pending: return (false, .pending)
        case .other: return (false, .unknown)
        }
    }
}

/// One calendar, as listed in Settings.
nonisolated struct CalendarInfo: Identifiable, Sendable {
    let id: String
    /// Safe to display (see `DisplayText`).
    let title: String
    let account: String
    let color: CGColor
    /// How a hidden calendar is found again when its `id` changes (see `HiddenCalendars`): the
    /// identifier, the account's identifier, and the raw account and title.
    let identity: CalendarIdentity

    init(id: String, title: String, account: String, color: CGColor, identity: CalendarIdentity) {
        self.id = id
        self.title = title
        self.account = account
        self.color = color
        self.identity = identity
    }

    /// For tests: the identity from the shown values, with `sourceID` as its account's identifier.
    init(id: String, title: String, account: String, color: CGColor, sourceID: String = "") {
        self.init(id: id, title: title, account: account, color: color,
                  identity: CalendarIdentity(id: id, sourceID: sourceID, account: account, title: title))
    }
}

/// What `CalendarStore` reads calendars and events through. The app's one conformer is
/// `EventReader`, an actor on its own serial queue that owns the EventKit store; tests inject
/// `FakeEventReader`, so they can read events without calendar access or EventKit.
///
/// Every call is asynchronous so EventKit work stays off the main thread.
nonisolated protocol EventReading: Sendable {
    /// All calendars, sorted by account, then title.
    func calendars() async -> [CalendarInfo]
    /// Event occurrences overlapping `interval` in the calendars not hidden, in display order;
    /// nil if the read was canceled.
    func events(in interval: DateInterval, hidden: HiddenCalendars) async -> [CalendarEvent]?
    /// Resets the store if one has been created, so it sees data granted since; true if it had.
    func resetIfCreated() async -> Bool
    /// Asks for "Full Access" to events: macOS has no read-only level.
    func requestFullAccess() async throws -> Bool
}

/// Events already read, by interval, until calendar data changes. A few months' grids: enough for
/// reopening and stepping back and forth, without holding a huge feed's events indefinitely.
/// The interval containing today is never evicted, since the next opening shows it.
nonisolated struct EventCache: Sendable {
    static let maxEntries = 4

    /// Most recently used last.
    private var entries: [(interval: DateInterval, events: [CalendarEvent])] = []

    var intervals: [DateInterval] { entries.map(\.interval) }

    /// The events read for exactly `interval`, if any; marks it as most recently used.
    mutating func events(in interval: DateInterval) -> [CalendarEvent]? {
        guard let index = entries.firstIndex(where: { $0.interval == interval }) else { return nil }
        let entry = entries.remove(at: index)
        entries.append(entry)
        return entry.events
    }

    /// Keeps `events` for `interval`, making room by dropping the least recently used interval that
    /// doesn't contain `now`.
    mutating func remember(_ events: [CalendarEvent], for interval: DateInterval, now: Date) {
        entries.removeAll { $0.interval == interval }
        if entries.count >= Self.maxEntries,
           let oldest = entries.firstIndex(where: { !$0.interval.contains(now) }) {
            entries.remove(at: oldest)
        }
        entries.append((interval, events))
    }

    /// Keeps only the intervals containing `now`: what the next opening shows.
    mutating func trim(keepingIntervalsContaining now: Date) {
        entries.removeAll { !$0.interval.contains(now) }
    }

    mutating func removeAll() {
        entries.removeAll()
    }
}
