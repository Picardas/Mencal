import CoreGraphics
import Foundation

/// One event occurrence: plain values, safe to read off the main thread.
/// Text is already made safe to display (see `DisplayText`).
nonisolated struct CalendarEvent: Equatable, Sendable {
    let calendarItemIdentifier: String
    let calendarID: String
    let calendarTitle: String
    let title: String
    let start: Date
    /// Never before `start`.
    let end: Date
    let isAllDay: Bool
    let location: String?
    let color: CGColor
    let participation: ParticipationStatus
    let meetingURL: URL?

    init(
        calendarItemIdentifier: String,
        calendarID: String,
        calendarTitle: String,
        title: String,
        start: Date,
        end: Date,
        isAllDay: Bool,
        location: String?,
        color: CGColor,
        participation: ParticipationStatus = .unknown,
        meetingURL: URL? = nil
    ) {
        self.calendarItemIdentifier = calendarItemIdentifier
        self.calendarID = calendarID
        self.calendarTitle = calendarTitle
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.location = location
        self.color = color
        self.participation = participation
        self.meetingURL = meetingURL
    }

    /// All-day events, plus timed events lasting a calendar day or more
    /// ("24 hours", even across a daylight-saving change). A dinner that
    /// runs past midnight doesn't count.
    func isAllDayOrMultiDay(in calendar: Calendar) -> Bool {
        guard !isAllDay else { return true }
        guard let sameTimeNextDay = calendar.date(byAdding: .day, value: 1, to: start) else { return false }
        return end >= sameTimeNextDay
    }

    /// Whether a timed event is currently in progress at `now` (`start <= now < end`).
    /// All-day events are whole-day markers and are never considered in progress.
    func isInProgress(at now: Date) -> Bool {
        !isAllDay && start <= now && now < end
    }

    /// Badge title for unconfirmed participation (`Tentative` or `Pending`), or `nil`.
    var participationBadgeTitle: String? {
        switch participation {
        case .tentative: String(localized: "Tentative")
        case .pending: String(localized: "Pending")
        case .accepted, .unknown: nil
        }
    }
}

nonisolated extension CalendarEvent {
    /// Canceled events and invitations the user declined, which Calendar.app hides by default.
    static func isHiddenLikeCalendarApp(isCanceled: Bool, isDeclinedByCurrentUser: Bool) -> Bool {
        isCanceled || isDeclinedByCurrentUser
    }

    /// The event as Mencal shows it, or nil if Calendar.app would hide it. Text is made safe to
    /// display, a missing or blank title becomes "Untitled", and the end is never before the start.
    init?(_ record: EventRecord, calendarID: String, calendarTitle: String, color: CGColor) {
        guard !Self.isHiddenLikeCalendarApp(
            isCanceled: record.isCanceled, isDeclinedByCurrentUser: record.isDeclinedByCurrentUser
        ) else { return nil }
        let title = DisplayText.line(record.title ?? "")
        let location = DisplayText.line(record.location ?? "")
        let meetingURL = MeetingLink.extract(url: record.url, location: record.location, notes: record.notes)
        self.init(
            calendarItemIdentifier: record.calendarItemIdentifier,
            calendarID: calendarID,
            calendarTitle: calendarTitle,
            title: DisplayText.isVisible(title) ? title : String(localized: "Untitled"),
            start: record.start,
            // A feed can carry an end before its start.
            end: max(record.end, record.start),
            isAllDay: record.isAllDay,
            location: DisplayText.isVisible(location) ? location : nil,
            color: color,
            participation: record.participation,
            meetingURL: meetingURL
        )
    }
}
