import CoreGraphics
import Foundation

/// One day's events, capped so a huge feed can't make the menu lay out
/// thousands of rows. All-day and timed events are capped separately, so a
/// flood of all-day spam can't push real meetings out. `count` is the full
/// number.
struct DayEvents: Equatable {
    private(set) var allDay: [CalendarEvent] = []
    private(set) var timed: [CalendarEvent] = []
    private(set) var count = 0

    /// In display order: all-day first.
    var events: [CalendarEvent] { allDay + timed }

    mutating func append(_ event: CalendarEvent, cap: Int) {
        count += 1
        if event.isAllDay {
            if allDay.count < cap { allDay.append(event) }
        } else if timed.count < cap {
            timed.append(event)
        }
    }

    /// Up to `limit` distinct calendar colors for month-grid dots: calendars with timed (< 24h)
    /// events come first, while calendars with only multi-day (≥ 24h) or all-day events come last
    /// so they have the lowest priority.
    func dotColors(in calendar: Calendar, limit: Int = 3) -> [CGColor] {
        guard limit > 0 else { return [] }
        var seen = Set<String>()
        var colors: [CGColor] = []
        var deferred: [CalendarEvent] = []
        for event in timed {
            if event.isAllDayOrMultiDay(in: calendar) {
                if deferred.count < limit,
                   !seen.contains(event.calendarID),
                   !deferred.contains(where: { $0.calendarID == event.calendarID }) {
                    deferred.append(event)
                }
            } else if seen.insert(event.calendarID).inserted {
                colors.append(event.color)
                if colors.count == limit { return colors }
            }
        }
        for event in deferred where seen.insert(event.calendarID).inserted {
            colors.append(event.color)
            if colors.count == limit { return colors }
        }
        for event in allDay where seen.insert(event.calendarID).inserted {
            colors.append(event.color)
            if colors.count == limit { break }
        }
        return colors
    }
}

/// The calendar's date logic, kept free of views so it can be tested.
enum EventLayout {
    /// Events kept per day, of each kind; the rest are a click away in
    /// Calendar.app.
    static let maxEventsPerDay = 100

    /// The 42 days shown for `month`, each at the start of its day.
    static func gridDays(for month: Date, calendar: Calendar) -> [Date] {
        guard let monthStart = calendar.dateInterval(of: .month, for: month)?.start,
              let gridStart = calendar.dateInterval(of: .weekOfYear, for: monthStart)?.start
        else { return [] }
        var days: [Date] = []
        var day = calendar.startOfDay(for: gridStart)
        for _ in 0..<42 {
            days.append(day)
            day = nextDay(after: day, calendar: calendar)
        }
        return days
    }

    /// The grid's columns' weekdays (1–7), starting from the calendar's first weekday.
    static func columnWeekdays(calendar: Calendar) -> [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
    }

    /// The week number shown beside a grid row: the region's official week
    /// number of the row's region-start day (the day the region begins its
    /// weeks on). Every row of 7 days contains exactly one such day, so this
    /// matches Calendar.app even when "Week starts on" is overridden.
    static func weekNumber(ofRow row: some Collection<Date>, regionCalendar: Calendar) -> Int? {
        guard let anchor = row.first(where: {
            regionCalendar.component(.weekday, from: $0) == regionCalendar.firstWeekday
        }) ?? row.first else { return nil }
        return regionCalendar.component(.weekOfYear, from: anchor)
    }

    /// The start of the day after `day` (a start of day). A day's interval
    /// ends at the next day's start, even where midnight is skipped for
    /// daylight saving.
    nonisolated static func nextDay(after day: Date, calendar: Calendar) -> Date {
        if let end = calendar.dateInterval(of: .day, for: day)?.end,
           end > day, end.timeIntervalSince(day) <= 26 * 60 * 60 {
            return end
        }
        // Foundation gets some calendars' days wrong (the Indic lunisolar
        // calendars report 720-hour days around some month changes). A day
        // is the same in every calendar, so ask the Gregorian one.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian.dateInterval(of: .day, for: day)?.end ?? day.addingTimeInterval(24 * 60 * 60)
    }

    /// Groups `events` into the days they overlap. `dayStarts` must be
    /// consecutive day starts; the last day ends at `end`. Each event's first
    /// and last day are found by binary search rather than by stepping
    /// through the calendar, which is what made huge feeds slow.
    static func group(_ events: [CalendarEvent], dayStarts: [Date], end: Date, cap: Int = maxEventsPerDay) -> [Date: DayEvents] {
        guard let firstStart = dayStarts.first else { return [:] }
        var days = [DayEvents](repeating: DayEvents(), count: dayStarts.count)
        for event in events where event.start < end && (event.end > firstStart || event.start >= firstStart) {
            let first = max(0, countOf(dayStarts) { $0 <= max(event.start, firstStart) } - 1)
            // A zero-length event still belongs to its start day.
            let last = max(first, countOf(dayStarts) { $0 < event.end } - 1)
            for index in first...last {
                days[index].append(event, cap: cap)
            }
        }
        var result: [Date: DayEvents] = [:]
        for (day, dayEvents) in zip(dayStarts, days) where dayEvents.count > 0 {
            result[day] = dayEvents
        }
        return result
    }

    /// How many leading elements of the sorted `dates` satisfy `predicate`.
    private static func countOf(_ dates: [Date], where predicate: (Date) -> Bool) -> Int {
        var low = 0
        var high = dates.count
        while low < high {
            let mid = (low + high) / 2
            if predicate(dates[mid]) { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// Whole days from `from` to `to`, by calendar day rather than elapsed
    /// time, so a 23-hour day (skipped midnight) still counts as one. Counted
    /// between the days' noons: midnight can be skipped or repeated, some
    /// zones change their UTC offset at midnight, and days counted (unlike
    /// positions within an era) carry on across an era change.
    static func dayOffset(from: Date, to: Date, calendar: Calendar) -> Int {
        func noon(_ date: Date) -> Date {
            calendar.date(bySettingHour: 12, minute: 0, second: 0, of: calendar.startOfDay(for: date)) ?? date
        }
        return calendar.dateComponents([.day], from: noon(from), to: noon(to)).day ?? 0
    }

    /// The lines under an event's title: its time, then its location if it
    /// has one. With `namesCalendar` (Differentiate Without Color is on), the
    /// calendar's name joins the time line, so the bar's color isn't the only
    /// way to tell calendars apart.
    static func subtitleLines(time: String, location: String?, calendarTitle: String, namesCalendar: Bool) -> [String] {
        let first = namesCalendar && !calendarTitle.isEmpty
            ? String(localized: "event.subtitle.timeAndCalendar", defaultValue: "\(time) · \(calendarTitle)", comment: "An event's time, then its calendar's name")
            : time
        return [first, location].compactMap { $0 }.filter { !$0.isEmpty }
    }

    /// `"All-day · 16–22 Nov"` when `event` spans more than one calendar day, or `"All-day"` when
    /// it covers a single day.
    private static func multiDayAllDayText(
        for event: CalendarEvent,
        calendar: Calendar,
        locale: Locale
    ) -> String {
        let startDay = calendar.startOfDay(for: event.start)
        // EventKit ends all-day events at 23:59:59 on their last day, and a timed event ending at
        // midnight ends on the previous day.
        let lastDay = calendar.startOfDay(for: event.end.addingTimeInterval(-1))
        guard lastDay > startDay else { return String(localized: "All-day") }
        let range = (startDay..<lastDay).formatted(
            Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .day().month(.abbreviated)
        )
        return String(localized: "All-day · \(range)")
    }

    /// The time line under an event's title, for the given day. Times use the
    /// calendar's time zone; `locale` is a parameter so tests can pin it.
    static func timeText(
        for event: CalendarEvent,
        on day: Date,
        calendar: Calendar,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let dayEnd = nextDay(after: day, calendar: calendar)
        let zone = calendar.timeZone
        let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: zone)

        if event.isAllDay {
            return multiDayAllDayText(for: event, calendar: calendar, locale: locale)
        }

        switch (event.start < day, event.end > dayEnd) {
        case (true, true):
            return multiDayAllDayText(for: event, calendar: calendar, locale: locale)
        case (true, false):
            // Started on an earlier day and fills this one up to midnight.
            if event.end == dayEnd { return String(localized: "All-day") }
            return String(localized: "Until \(event.end.formatted(time))")
        case (false, true):
            let ends = event.end.formatted(
                Date.FormatStyle(locale: locale, calendar: calendar, timeZone: zone)
                    .day().month(.abbreviated).hour().minute()
            )
            return String(localized: "\(event.start.formatted(time)) – \(ends)")
        case (false, false):
            if event.start == event.end { return event.start.formatted(time) }
            // A timed event filling exactly this day.
            if event.start == day && event.end == dayEnd { return String(localized: "All-day") }
            // Ending exactly at midnight spans two dates, which the interval
            // style would spell out in full; show just the times.
            if event.end == dayEnd {
                return String(localized: "\(event.start.formatted(time)) – \(event.end.formatted(time))")
            }
            return (event.start..<event.end).formatted(
                Date.IntervalFormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: zone)
            )
        }
    }
}
