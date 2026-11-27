import Foundation

/// The months of a year and the years of a decade, as the pickers show them, in any calendar
/// system (eras, 13-month years). Pure date logic, for `PeriodGrid` to draw.
nonisolated enum Periods {
    /// One month or year in a picker.
    struct Item: Identifiable, Sendable {
        /// The position in the grid.
        let id: Int
        /// The start of the month or year.
        let date: Date
        let title: String
        /// Contains today: shown in the accent color, like today's date.
        let isCurrent: Bool
        /// The month or year the calendar is on.
        let isSelected: Bool
        /// Just outside the decade, like the grid's days outside the month.
        let isDimmed: Bool
        let accessibilityLabel: String
    }

    // MARK: - Years

    /// `date`'s year, cut at an era change: Foundation's year intervals ignore eras, so in the
    /// Japanese calendar 2019 is Heisei 31 (to 30 April) and then Reiwa 1, two years of the pickers.
    /// Other calendars' eras don't begin mid-year, so their years are Foundation's.
    ///
    /// Only era starts are used: they're right (Heisei 8 January 1989, Reiwa 1 May 2019), but on
    /// macOS 27.2 Foundation ends Heisei's interval on 8 January 2019, thirty years after its start.
    /// So a year ends where the era of its last moment begins, if that's within it.
    static func yearInterval(of date: Date, calendar: Calendar) -> DateInterval {
        guard let year = calendar.dateInterval(of: .year, for: date) else { return DateInterval(start: date, duration: 0) }
        let start = max(year.start, calendar.dateInterval(of: .era, for: date)?.start ?? year.start)
        let lastEra = calendar.dateInterval(of: .era, for: year.end.addingTimeInterval(-1))?.start ?? year.start
        return DateInterval(start: start, end: lastEra > start ? lastEra : max(start, year.end))
    }

    /// The start of `date`'s year (see `yearInterval(of:calendar:)`).
    static func yearStart(of date: Date, calendar: Calendar) -> Date {
        yearInterval(of: date, calendar: calendar).start
    }

    /// The year `offset` years from `date`'s, stepping from one year's start to the next so no
    /// year is skipped, even across an era change.
    static func year(_ offset: Int, from date: Date, calendar: Calendar) -> Date {
        var year = yearStart(of: date, calendar: calendar)
        for _ in 0..<abs(offset) {
            let next = offset > 0
                ? yearInterval(of: year, calendar: calendar).end
                : yearStart(of: year.addingTimeInterval(-1), calendar: calendar)
            guard next != year else { break }
            year = next
        }
        return year
    }

    /// The first year of `date`'s decade: the closest year at or before it whose number ends in 0,
    /// or its era's first year, whichever comes first, so a decade never spans two eras (Reiwa 1–9,
    /// then 10–19).
    static func decadeStart(of date: Date, calendar: Calendar) -> Date {
        var year = yearStart(of: date, calendar: calendar)
        for _ in 0..<9 where calendar.component(.year, from: year) % 10 != 0 {
            let previous = self.year(-1, from: year, calendar: calendar)
            guard previous != year, isSameEra(previous, year, calendar: calendar) else { break }
            year = previous
        }
        return year
    }

    /// The years of `date`'s decade, in order: ten, or fewer where an era begins or ends.
    static func decadeYears(of date: Date, calendar: Calendar) -> [Date] {
        var years = [decadeStart(of: date, calendar: calendar)]
        while years.count < 10 {
            let next = year(1, from: years[years.count - 1], calendar: calendar)
            guard next != years[years.count - 1], isSameEra(next, years[0], calendar: calendar),
                  calendar.component(.year, from: next) % 10 != 0
            else { break }
            years.append(next)
        }
        return years
    }

    /// A year `offset` decades from `date`'s, with the same last digit where that decade has one
    /// (else its last year): ten years on in most calendars, but never skipping a decade cut short
    /// by an era (Heisei 30–31, between Heisei 20–29 and Reiwa 1–9).
    static func decade(_ offset: Int, from date: Date, calendar: Calendar) -> Date {
        let digit = calendar.component(.year, from: yearStart(of: date, calendar: calendar)) % 10
        var years = decadeYears(of: date, calendar: calendar)
        for _ in 0..<abs(offset) {
            let edge = offset > 0 ? year(1, from: years[years.count - 1], calendar: calendar)
                                  : year(-1, from: years[0], calendar: calendar)
            let next = decadeYears(of: edge, calendar: calendar)
            guard next != years else { break }
            years = next
        }
        return years.first { calendar.component(.year, from: $0) % 10 == digit } ?? years[years.count - 1]
    }

    private static func isSameEra(_ a: Date, _ b: Date, calendar: Calendar) -> Bool {
        calendar.component(.era, from: a) == calendar.component(.era, from: b)
    }

    /// The decade containing `date`, with the year either side of it.
    static func years(
        around date: Date, calendar: Calendar, today: Date, displayedMonth: Date
    ) -> [Item] {
        let decade = decadeYears(of: date, calendar: calendar)
        let shown = [year(-1, from: decade[0], calendar: calendar)] + decade
            + [year(1, from: decade[decade.count - 1], calendar: calendar)]
        let style = Date.FormatStyle(locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone).year()
        return shown.enumerated().map { index, start in
            let title = start.formatted(style)
            return Item(
                id: index,
                date: start,
                title: title,
                isCurrent: yearInterval(of: start, calendar: calendar).contains(today),
                isSelected: yearInterval(of: start, calendar: calendar).contains(displayedMonth),
                isDimmed: index == 0 || index == shown.count - 1,
                accessibilityLabel: title
            )
        }
    }

    // MARK: - Months

    /// The months of `date`'s year, short names from the region. Most years
    /// have 12; some calendars' have 13, and a year cut short by a new era
    /// has fewer.
    static func months(
        of date: Date, calendar: Calendar, today: Date, displayedMonth: Date
    ) -> [Item] {
        // From the year's start (an era's first day, perhaps mid-month) to its end, one month at a
        // time: a year cut by an era has only its own months.
        let year = yearInterval(of: date, calendar: calendar)
        var starts: [Date] = []
        var month = year.start
        while month < year.end, starts.count < 14 {
            starts.append(month)
            guard let next = calendar.dateInterval(of: .month, for: month)?.end, next > month else { break }
            month = next
        }
        // A month on its own gets the stand-alone form ("LLL"), as a heading would.
        let style = Date.FormatStyle(locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone)
        let shortName = style.month(.abbreviated)
        let fullName = style.month(.wide).year()
        return starts.enumerated().map { index, month in
            Item(
                id: index,
                date: month,
                title: month.formatted(shortName),
                isCurrent: calendar.isDate(month, equalTo: today, toGranularity: .month),
                isSelected: calendar.isDate(month, equalTo: displayedMonth, toGranularity: .month),
                isDimmed: false,
                accessibilityLabel: month.formatted(fullName)
            )
        }
    }
}
