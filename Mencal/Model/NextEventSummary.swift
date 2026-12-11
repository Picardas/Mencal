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
        let tomorrowStart = EventLayout.nextDay(after: calendar.startOfDay(for: now), calendar: calendar)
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
}

/// Decides whether the menu bar's minute-resolution timer should run.
nonisolated enum MenuBarTickPolicy {
    /// Minute ticks run only while the screen is unlocked and awake, and either the menu bar
    /// shows an active next-event countdown or the menu is currently tracking.
    static func shouldTickMinutes(
        displayMode: MenuBarDisplayMode,
        hasNextEvent: Bool = true,
        isMenuTracking: Bool,
        isScreenLocked: Bool,
        isAsleep: Bool = false
    ) -> Bool {
        !isScreenLocked && !isAsleep && ((displayMode == .nextEvent && hasNextEvent) || isMenuTracking)
    }
}

/// Tracks the menu bar's next-event read: one read per (today, revision) key, never repeated once
/// it finished, but retried if it was canceled before finishing.
nonisolated struct NextEventLoadState: Equatable, Sendable {
    struct Key: Equatable, Sendable {
        let interval: DateInterval
        let revision: Int
    }

    private(set) var pendingKey: Key?
    private(set) var lastAttemptedKey: Key?

    /// Whether to start a read for `key`; when true, records it as pending and attempted.
    mutating func begin(_ key: Key) -> Bool {
        guard pendingKey != key, lastAttemptedKey != key else { return false }
        pendingKey = key
        lastAttemptedKey = key
        return true
    }

    /// The read for `key` finished: it stays attempted. Ignored unless `key` is pending.
    mutating func finish(_ key: Key) {
        guard pendingKey == key else { return }
        pendingKey = nil
    }

    /// Cancels the in-flight read, if any. A canceled read never ran, so it doesn't count as an
    /// attempt and the same key may be read again.
    mutating func cancel() {
        if let pendingKey, pendingKey == lastAttemptedKey {
            lastAttemptedKey = nil
        }
        pendingKey = nil
    }

    /// Calendar data, access, or the lock state changed, or a cached read answered: any key may
    /// be read again.
    mutating func reset() {
        lastAttemptedKey = nil
    }
}
