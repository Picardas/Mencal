import CoreGraphics
import Foundation

/// Pure presentation logic for the selected day's agenda panel: date header,
/// past/upcoming split, inline cap, overflow and beyond-cap counts, and
/// subtitle lines.
///
/// MainActor for functions reading `DaySelection` or calling `EventLayout`,
/// because those types use the target's default MainActor isolation. Pure
/// value types and label helpers are `nonisolated`.
enum DayAgendaLogic {
    /// Upcoming events listed inline before collapsing the rest under "N more events".
    nonisolated static let maxInlineEvents = 8

    nonisolated enum EmptyMessage: Equatable, Sendable {
        case noEvents
        case noMoreEventsToday
    }

    nonisolated struct AgendaState: Equatable, Sendable {
        let headerTitle: String
        let past: [CalendarEvent]
        let inlineUpcoming: [CalendarEvent]
        let overflowUpcoming: [CalendarEvent]
        /// Events past `EventLayout.maxEventsPerDay` that were never read; only the calendar app has them.
        let beyondCap: Int
        let emptyMessage: EmptyMessage?
        let upcomingDays: [AgendaRange.UpcomingDayGroup]

        init(
            headerTitle: String,
            past: [CalendarEvent],
            inlineUpcoming: [CalendarEvent],
            overflowUpcoming: [CalendarEvent],
            beyondCap: Int,
            emptyMessage: EmptyMessage?,
            upcomingDays: [AgendaRange.UpcomingDayGroup] = []
        ) {
            self.headerTitle = headerTitle
            self.past = past
            self.inlineUpcoming = inlineUpcoming
            self.overflowUpcoming = overflowUpcoming
            self.beyondCap = beyondCap
            self.emptyMessage = emptyMessage
            self.upcomingDays = upcomingDays
        }
    }

    /// Builds the agenda state for `selection`, or `nil` when calendar access isn't granted.
    static func state(
        for selection: DaySelection,
        limit: Int = maxInlineEvents,
        agendaRange: AgendaRangeMode = .selectedDay,
        eventsByDay: [Date: DayEvents] = [:],
        locale: Locale? = nil
    ) -> AgendaState? {
        guard let dayEvents = selection.events else { return nil }
        let split = selection.split
        let beyondCap = max(dayEvents.count - dayEvents.events.count, 0)
        let clampedLimit = max(limit, 0)
        let inlineUpcoming = Array(split.upcoming.prefix(clampedLimit))
        let overflowUpcoming = Array(split.upcoming.dropFirst(min(clampedLimit, split.upcoming.count)))

        // Past the cap there are more events, which start later than every kept one (the earliest
        // are kept), so the day isn't over: the link to the calendar app stands alone, with no empty row.
        let emptyMessage: EmptyMessage?
        if split.upcoming.isEmpty, beyondCap == 0 {
            emptyMessage = dayEvents.events.isEmpty ? .noEvents : .noMoreEventsToday
        } else {
            emptyMessage = nil
        }

        let upcomingDays = AgendaRange.upcomingGroups(
            mode: agendaRange,
            selectedDay: selection.day,
            today: selection.today,
            selectedUpcomingCount: split.upcoming.count + beyondCap,
            eventsByDay: eventsByDay,
            calendar: selection.calendar,
            locale: locale
        )

        return AgendaState(
            headerTitle: headerTitle(for: selection, locale: locale),
            past: split.past,
            inlineUpcoming: inlineUpcoming,
            overflowUpcoming: overflowUpcoming,
            beyondCap: beyondCap,
            emptyMessage: emptyMessage,
            upcomingDays: upcomingDays
        )
    }

    /// "Today Friday 20 November", or just the date beyond tomorrow, with
    /// the year when it isn't this year. `locale` is for tests; nil uses the
    /// user's locale with the shared formatter.
    static func dayHeaderTitle(
        for day: Date,
        today: Date,
        calendar: Calendar,
        locale: Locale? = nil
    ) -> String {
        dayHeaderParts(for: day, today: today, calendar: calendar, locale: locale).full
    }

    /// "Today Friday 20 November", or just the date beyond tomorrow, with
    /// the year when it isn't this year. `locale` is for tests; nil uses the
    /// user's locale with the shared formatter.
    static func headerTitle(for selection: DaySelection, locale: Locale? = nil) -> String {
        dayHeaderTitle(for: selection.day, today: selection.today, calendar: selection.calendar, locale: locale)
    }

    /// Returns the full header title and the subrange that should receive primary emphasis
    /// (the relative word such as `"Today"` when `day` is within ±1 day, or the whole title).
    static func dayHeaderParts(
        for day: Date,
        today: Date,
        calendar: Calendar,
        locale: Locale? = nil
    ) -> (full: String, emphasizedRange: Range<String.Index>?) {
        var style = Date.FormatStyle(locale: locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.wide).day().month(.wide)
        if !calendar.isDate(day, equalTo: today, toGranularity: .year) {
            style = style.year()
        }
        let date = day.formatted(style)
        let offset = EventLayout.dayOffset(from: today, to: day, calendar: calendar)
        guard abs(offset) <= 1 else {
            return (date, date.startIndex..<date.endIndex)
        }
        let formatter = locale.map(makeRelativeFormatter) ?? relativeFormatter
        let relative = formatter.localizedString(from: DateComponents(day: offset))
        let full = String(
            localized: "menu.header.relativeDate",
            defaultValue: "\(relative) \(date)",
            comment: "Relative day name (Today, Tomorrow, Yesterday), then the formatted date"
        )
        return (full, full.range(of: relative))
    }

    /// Returns the compact sentence-case day heading for upcoming lookahead groups
    /// (e.g. `"Tomorrow 10 Dec"`, `"Sunday 22 Nov"`, `"Monday, 4 Jan 2027"`) and the
    /// subrange receiving primary emphasis (the relative word or weekday name).
    static func compactUpcomingDayParts(
        for day: Date,
        today: Date,
        calendar: Calendar,
        locale: Locale? = nil
    ) -> (full: String, emphasizedRange: Range<String.Index>?) {
        let resolvedLocale = locale ?? .autoupdatingCurrent
        let sameYear = calendar.isDate(day, equalTo: today, toGranularity: .year)
        let offset = EventLayout.dayOffset(from: today, to: day, calendar: calendar)

        func emphasizedRange(of prefix: String, in full: String) -> Range<String.Index> {
            full.range(of: prefix)
                ?? full.range(of: prefix, options: [.caseInsensitive, .diacriticInsensitive])
                ?? (full.startIndex..<full.endIndex)
        }

        if offset == 1 {
            var style = Date.FormatStyle(locale: resolvedLocale, calendar: calendar, timeZone: calendar.timeZone)
                .day().month(.abbreviated)
            if !sameYear {
                style = style.year()
            }
            let date = day.formatted(style)
            let formatter = locale.map(makeRelativeFormatter) ?? relativeFormatter
            let relative = formatter.localizedString(from: DateComponents(day: offset))
            let full = String(
                localized: "menu.header.relativeDate",
                defaultValue: "\(relative) \(date)",
                comment: "Relative day name (Today, Tomorrow, Yesterday), then the formatted date"
            )
            return (full, emphasizedRange(of: relative, in: full))
        }

        var style = Date.FormatStyle(locale: resolvedLocale, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.wide).day().month(.abbreviated)
        if !sameYear {
            style = style.year()
        }
        let attributed = day.formatted(style.attributedStyle)
        let full = String(attributed.characters)
        for run in attributed.runs where run.dateField == .weekday {
            let lowerOffset = attributed.characters.distance(from: attributed.startIndex, to: run.range.lowerBound)
            let upperOffset = attributed.characters.distance(from: attributed.startIndex, to: run.range.upperBound)
            let range = full.index(full.startIndex, offsetBy: lowerOffset)..<full.index(full.startIndex, offsetBy: upperOffset)
            return (full, range)
        }
        return (full, full.startIndex..<full.endIndex)
    }

    /// Compact right-aligned start time for future events (`"10:00"`, `"All-day"`, or `"Until 09:30"`).
    static func compactStartTimeText(
        for event: CalendarEvent,
        on day: Date,
        calendar: Calendar,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        if event.isAllDay {
            return String(localized: "All-day")
        }
        let dayEnd = EventLayout.nextDay(after: day, calendar: calendar)
        if event.start < day && event.end >= dayEnd {
            return String(localized: "All-day")
        }
        let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        if event.start < day {
            return String(localized: "Until \(event.end.formatted(time))")
        }
        if event.start == day && event.end == dayEnd {
            return String(localized: "All-day")
        }
        return event.start.formatted(time)
    }

    /// Concise venue label for an upcoming-day row: uses `compactLocationText(for:)`, falling
    /// back to a recognized `MeetingLink.venueLabel(for:)` from `meetingURL`, and suppressing
    /// duplicates matching `event.title` case-insensitively.
    nonisolated static func upcomingVenueText(for event: CalendarEvent) -> String? {
        let venue = compactLocationText(for: event)
            ?? event.meetingURL.flatMap(MeetingLink.venueLabel(for:))
        guard let venue,
              !venue.isEmpty,
              venue.localizedCaseInsensitiveCompare(event.title) != .orderedSame
        else { return nil }
        return venue
    }

    nonisolated static func upcomingDetail(count: Int) -> String {
        String(localized: " · \(count) this week")
    }

    /// Concise single-line venue for compact upcoming rows: drops raw unknown URLs,
    /// shortens recognized meeting links to provider names (e.g. `"Google Meet"`), and
    /// omits locations identical to the event's title.
    nonisolated static func compactLocationText(for event: CalendarEvent) -> String? {
        guard let raw = event.location?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else { return nil }

        let urlPrefixes = ["http://", "https://", "zoommtg://", "facetime://", "facetime-audio://"]
        let nonURLTokens = raw.split(whereSeparator: \.isWhitespace).filter { token in
            var trimmed = token
            while let first = trimmed.first, first == "(" || first == "[" || first == "<" {
                trimmed = trimmed.dropFirst()
            }
            return !urlPrefixes.contains { MeetingLink.hasASCIIPrefix(trimmed, lowercasePrefix: $0) }
        }

        if !nonURLTokens.isEmpty {
            let venue = nonURLTokens.joined(separator: " ")
            if venue.localizedCaseInsensitiveCompare(event.title) == .orderedSame {
                return nil
            }
            return venue
        }

        if let extracted = MeetingLink.extract(from: raw),
           let label = MeetingLink.venueLabel(for: extracted) {
            return label
        }
        if let rawURL = URL(string: raw),
           let valid = MeetingLink.validated(rawURL),
           let label = MeetingLink.venueLabel(for: valid) {
            return label
        }
        return nil
    }

    /// The subtitle lines under an event's title: time (with calendar name when
    /// Differentiate Without Color is enabled), then location if present.
    static func subtitleLines(
        for event: CalendarEvent,
        on day: Date,
        calendar: Calendar,
        namesCalendar: Bool,
        locale: Locale = .autoupdatingCurrent
    ) -> [String] {
        let time = EventLayout.timeText(for: event, on: day, calendar: calendar, locale: locale)
        return EventLayout.subtitleLines(
            time: time,
            location: event.location,
            calendarTitle: event.calendarTitle,
            namesCalendar: namesCalendar
        )
    }

    nonisolated static func earlierLabel(count: Int) -> String {
        String(localized: "\(count) earlier events")
    }

    nonisolated static func moreLabel(count: Int) -> String {
        String(localized: "\(count) more events")
    }

    nonisolated static func moreEarlierLabel(count: Int) -> String {
        String(localized: "\(count) more earlier events")
    }

    /// Splits today's finished events for an expanded earlier section with room for `inlineLimit`
    /// rows: the most recent stay inline (just above the upcoming rows), the earliest overflow.
    nonisolated static func earlierRows(
        _ past: [CalendarEvent],
        inlineLimit: Int
    ) -> (overflow: [CalendarEvent], inline: [CalendarEvent]) {
        let inlineCount = min(max(inlineLimit, 0), past.count)
        return (Array(past.dropLast(inlineCount)), Array(past.suffix(inlineCount)))
    }

    /// The most rows, `0...count`, for which `fits` holds, by binary search; `fits` must hold for
    /// every count below one it holds for. Zero when nothing fits.
    nonisolated static func largestFittingCount(upTo count: Int, fits: (Int) -> Bool) -> Int {
        var low = 0
        var high = max(count, 0)
        while low < high {
            let mid = (low + high + 1) / 2
            if fits(mid) {
                low = mid
            } else {
                high = mid - 1
            }
        }
        return low
    }

    nonisolated static func emptyMessageText(_ message: EmptyMessage) -> String {
        switch message {
        case .noEvents: String(localized: "No events")
        case .noMoreEventsToday: String(localized: "No more events today")
        }
    }

    private static let relativeFormatter = makeRelativeFormatter(.autoupdatingCurrent)

    private static func makeRelativeFormatter(_ locale: Locale) -> RelativeDateTimeFormatter {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.dateTimeStyle = .named
        formatter.formattingContext = .beginningOfSentence
        return formatter
    }
}

/// The selected day and its events, which StatusItemController shows as
/// menu items below the calendar.
struct DaySelection {
    let day: Date
    let today: Date
    let now: Date
    let calendar: Calendar
    /// Nil when calendar access isn't granted.
    let events: DayEvents?
    /// The calendar view's width, which event titles are shortened to fit.
    let width: CGFloat
    /// Lookahead upcoming day groups when `agendaRange == .upcomingWeek`.
    let upcomingDays: [AgendaRange.UpcomingDayGroup]
    /// Today's finished events are "earlier"; other days show everything as
    /// upcoming.
    let split: (past: [CalendarEvent], upcoming: [CalendarEvent])

    init(
        day: Date,
        today: Date,
        now: Date,
        calendar: Calendar,
        events: DayEvents?,
        width: CGFloat,
        upcomingDays: [AgendaRange.UpcomingDayGroup] = []
    ) {
        self.day = day
        self.today = today
        self.now = now
        self.calendar = calendar
        self.events = events
        self.width = width
        self.upcomingDays = upcomingDays
        let all = events?.events ?? []
        if day == today {
            var past: [CalendarEvent] = []
            var upcoming: [CalendarEvent] = []
            for event in all {
                if event.end <= now {
                    past.append(event)
                } else {
                    upcoming.append(event)
                }
            }
            self.split = (past, upcoming)
        } else {
            self.split = ([], all)
        }
    }

    /// Whether this shows the same menu items as `other`, so the
    /// menu needn't rebuild them (and reset the highlight, close an open
    /// submenu or shift rows under the pointer) after a sync that changed
    /// nothing visible here.
    func showsSameItems(as other: DaySelection) -> Bool {
        day == other.day && today == other.today && width == other.width
            && calendar == other.calendar && events == other.events
            && split.past.count == other.split.past.count
            && (day != today || split.upcoming.elementsEqual(other.split.upcoming) {
                $0.isInProgress(at: now) == $1.isInProgress(at: other.now)
            })
            && upcomingDays == other.upcomingDays
    }
}
