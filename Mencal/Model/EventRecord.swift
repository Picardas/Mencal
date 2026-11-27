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
