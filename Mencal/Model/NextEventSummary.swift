import Foundation

/// A concise summary of today's next (or current) timed event for the menu bar.
nonisolated struct NextEventSummary: Equatable, Sendable {
    static let defaultMaxTitleLength = 20
    static let upcomingPriorityMinutes = 15

    let event: CalendarEvent
    let isInProgress: Bool
    let minutesUntilStart: Int
    let label: String

    /// Picks today's most relevant timed event at `now` and formats its countdown label.
    ///
    /// Ignores all-day and multi-day events (timed events lasting a calendar day or more, see
    /// `CalendarEvent.isAllDayOrMultiDay(in:)`), finished events (`end <= now`), and events
    /// starting tomorrow or later. An upcoming event starting within 15 minutes takes priority
    /// over an in-progress event.
    static func summarize(
        events: [CalendarEvent],
        now: Date,
        calendar: Calendar = .autoupdatingCurrent,
        maxTitleLength: Int = defaultMaxTitleLength
    ) -> NextEventSummary? {
        let tomorrowStart = nextDayStart(after: calendar.startOfDay(for: now), calendar: calendar)
        let candidates = events
            .filter { !$0.isAllDayOrMultiDay(in: calendar) && $0.end > now && $0.start < tomorrowStart }
            .sorted(by: CalendarStore.displayOrder)

        let inProgress = candidates.first { $0.start <= now }
        let upcoming = candidates.first { $0.start > now }

        let chosen: CalendarEvent
        let isInProgress: Bool
        let minutesUntilStart: Int

        if let upcoming {
            let minutes = max(1, Int(ceil(upcoming.start.timeIntervalSince(now) / 60)))
            if minutes <= upcomingPriorityMinutes || inProgress == nil {
                chosen = upcoming
                isInProgress = false
                minutesUntilStart = minutes
            } else if let inProgress {
                chosen = inProgress
                isInProgress = true
                minutesUntilStart = 0
            } else {
                return nil
            }
        } else if let inProgress {
            chosen = inProgress
            isInProgress = true
            minutesUntilStart = 0
        } else {
            return nil
        }

        let shortTitle = DisplayText.line(chosen.title, limit: maxTitleLength)
        let label = formatLabel(
            shortTitle: shortTitle,
            isInProgress: isInProgress,
            minutesUntilStart: minutesUntilStart
        )
        return NextEventSummary(
            event: chosen,
            isInProgress: isInProgress,
            minutesUntilStart: minutesUntilStart,
            label: label
        )
    }

    private static func formatLabel(
        shortTitle: String,
        isInProgress: Bool,
        minutesUntilStart: Int
    ) -> String {
        if isInProgress {
            return String(
                localized: "menubar.nextEvent.now",
                defaultValue: "\(shortTitle) · Now",
                comment: "Menu bar label for an in-progress event: event title followed by Now"
            )
        }
        if minutesUntilStart < 60 {
            let minutes = minutesUntilStart
            return String(
                localized: "menubar.nextEvent.inMinutes",
                defaultValue: "\(shortTitle) · in \(minutes)m",
                comment: "Menu bar label for an upcoming event in minutes: event title and countdown"
            )
        }
        let hours = minutesUntilStart / 60
        let rem = minutesUntilStart % 60
        if rem == 0 {
            return String(
                localized: "menubar.nextEvent.inHours",
                defaultValue: "\(shortTitle) · in \(hours)h",
                comment: "Menu bar label for an upcoming event in whole hours: event title and countdown"
            )
        }
        return String(
            localized: "menubar.nextEvent.inHoursMinutes",
            defaultValue: "\(shortTitle) · in \(hours)h \(rem)m",
            comment: "Menu bar label for an upcoming event in hours and minutes: event title and countdown"
        )
    }

    private static func nextDayStart(after day: Date, calendar: Calendar) -> Date {
        if let end = calendar.dateInterval(of: .day, for: day)?.end,
           end > day, end.timeIntervalSince(day) <= 26 * 60 * 60 {
            return end
        }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian.dateInterval(of: .day, for: day)?.end ?? day.addingTimeInterval(24 * 60 * 60)
    }
}
