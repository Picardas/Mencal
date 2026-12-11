import Foundation

/// The calendar's navigation rules, as pure functions of what `CalendarMenuView` shows, so they can
/// be tested without a view. The view keeps its own state and applies each result in its own
/// order (the direction first, outside the animation, then the change inside it), which is what
/// makes the push, the zoom and Today animate.
nonisolated enum CalendarNavigation {
    /// Which way a change moves through time: what comes next slides in from the trailing edge.
    enum Direction: Equatable, Sendable {
        case forward, backward
    }

    /// Where the calendar starts: today's month in the month grid, with today selected.
    struct Opening: Equatable, Sendable {
        let displayedMonth: Date
        let selectedDay: Date
        let pickerDate: Date
    }

    static func opening(now: Date, calendar: Calendar) -> Opening {
        Opening(displayedMonth: now, selectedDay: calendar.startOfDay(for: now), pickerDate: now)
    }

    /// Today is dimmed while the grid shows today's month with today selected.
    static func isShowingToday(
        zoom: CalendarZoom, displayedMonth: Date, selectedDay: Date, today: Date, calendar: Calendar
    ) -> Bool {
        zoom == .month
            && calendar.isDate(displayedMonth, equalTo: today, toGranularity: .month)
            && selectedDay == today
    }

    /// The header's title: the month, the year, or the decade.
    static func title(zoom: CalendarZoom, displayedMonth: Date, pickerDate: Date, calendar: Calendar) -> String {
        let locale = calendar.locale ?? .autoupdatingCurrent
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        switch zoom {
        case .month:
            return displayedMonth.formatted(style.month(.wide).year())
        case .year:
            return pickerDate.formatted(style.year())
        case .decade:
            // "2020 – 2029", in the region's own range format, from the decade's first year to its
            // last: fewer than ten where an era begins or ends ("Reiwa 1 – 9").
            let years = Periods.decadeYears(of: pickerDate, calendar: calendar)
            return (years[0]..<years[years.count - 1]).formatted(
                Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).year()
            )
        }
    }

    /// The pickers' buttons: a decade's years, or a year's months.
    static func periodItems(
        zoom: CalendarZoom, pickerDate: Date, displayedMonth: Date, today: Date, calendar: Calendar
    ) -> [Periods.Item] {
        zoom == .decade
            ? Periods.years(around: pickerDate, calendar: calendar, today: today, displayedMonth: displayedMonth)
            : Periods.months(of: pickerDate, calendar: calendar, today: today, displayedMonth: displayedMonth)
    }

    /// Changes with the shown year or decade, so stepping animates.
    static func periodID(zoom: CalendarZoom, pickerDate: Date, calendar: Calendar) -> String {
        zoom == .decade
            ? "decade \(Periods.decadeStart(of: pickerDate, calendar: calendar).timeIntervalSinceReferenceDate)"
            : "year \(Periods.yearStart(of: pickerDate, calendar: calendar).timeIntervalSinceReferenceDate)"
    }

    /// Clicking the title: month → year (from the shown month's year) → decade. Nil at the decade.
    static func zoomOut(
        from zoom: CalendarZoom, displayedMonth: Date, pickerDate: Date
    ) -> (zoom: CalendarZoom, pickerDate: Date)? {
        guard let next = zoom.zoomedOut else { return nil }
        return (next, zoom == .month ? displayedMonth : pickerDate)
    }

    /// What one step of the arrows (or a swipe, or a wheel click) changes.
    enum Step: Equatable, Sendable {
        /// The month grid shows another month.
        case month(Date, Direction)
        /// The pickers show another year or decade.
        case period(Date, Direction)
    }

    /// The arrows move by a month, a year or a decade.
    static func step(
        by offset: Int, zoom: CalendarZoom, displayedMonth: Date, pickerDate: Date, calendar: Calendar
    ) -> Step? {
        let direction: Direction = offset > 0 ? .forward : .backward
        switch zoom {
        case .month:
            guard let month = calendar.date(byAdding: .month, value: offset, to: displayedMonth) else { return nil }
            return .month(month, direction)
        case .year:
            return .period(Periods.year(offset, from: pickerDate, calendar: calendar), direction)
        case .decade:
            // A decade at a time, not ten years: a decade cut short by an era is never skipped.
            return .period(Periods.decade(offset, from: pickerDate, calendar: calendar), direction)
        }
    }

    /// What picking an item in the pickers does.
    enum Choice: Equatable, Sendable {
        /// A year: the pickers show its months.
        case year(Date)
        /// A month: the month grid opens on it.
        case month(Date, Direction)
    }

    static func choose(_ item: Periods.Item, zoom: CalendarZoom, displayedMonth: Date) -> Choice {
        zoom == .decade
            ? .year(item.date)
            : .month(item.date, item.date < displayedMonth ? .backward : .forward)
    }

    /// Whether a new day, arriving while the menu is open, moves the calendar to it: only when it
    /// was showing the old today (its month in the grid, with it selected). A browsed month, another
    /// selected day or the pickers stay where the user put them; the today mark moves on its own.
    static func followsNewDay(
        oldToday: Date, zoom: CalendarZoom, displayedMonth: Date, selectedDay: Date, calendar: Calendar
    ) -> Bool {
        isShowingToday(zoom: zoom, displayedMonth: displayedMonth, selectedDay: selectedDay, today: oldToday, calendar: calendar)
    }

    /// Going back to today: from which side, and whether it moves the grid (to another month, or
    /// out of the pickers) rather than only the selection.
    static func today(
        _ today: Date, zoom: CalendarZoom, displayedMonth: Date, calendar: Calendar
    ) -> (direction: Direction, changesGrid: Bool) {
        let isNewMonth = !calendar.isDate(displayedMonth, equalTo: today, toGranularity: .month)
        return (displayedMonth < today ? .forward : .backward, isNewMonth || zoom != .month)
    }
}

/// Mencal's calendar: the user's, with the first weekday from Settings.
extension Calendar {
    /// `base` (the user's calendar; tests pass their own region), with the first weekday
    /// overridden if set (1–7).
    static func mencal(firstWeekday: Int, base: Calendar = .autoupdatingCurrent) -> Calendar {
        var calendar = base
        if (1...7).contains(firstWeekday) {
            calendar.firstWeekday = firstWeekday
        }
        return calendar
    }
}

/// How far the calendar is zoomed out. Clicking the title steps out a level,
/// as in Windows' clock calendar: month → year (pick a month) → decade (pick
/// a year).
nonisolated enum CalendarZoom: Sendable {
    case month, year, decade

    var zoomedOut: CalendarZoom? {
        switch self {
        case .month: .year
        case .year: .decade
        case .decade: nil
        }
    }
}
