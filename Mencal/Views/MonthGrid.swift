import AppKit
import SwiftUI

/// A six-week month grid. Weekday symbols, numerals and week numbers come
/// from the region; the first weekday can be overridden in Settings, and week
/// numbers still follow the region's own weeks.
struct MonthGrid: View {
    let calendar: Calendar
    let month: Date
    /// The month's six weeks (`EventLayout.gridDays`), worked out once by the calendar view.
    let days: [Date]
    let today: Date
    @Binding var selectedDay: Date
    let eventsByDay: [Date: DayEvents]
    let showWeekNumbers: Bool
    let dimWeekends: Bool
    /// False while the month and year pickers cover the grid.
    let isInteractive: Bool

    @Namespace private var selectionNamespace
    /// The region's own calendar, whose weeks the week numbers follow.
    @Environment(\.regionCalendar) private var regionCalendar

    /// Fixed column widths, so the day columns are the same with or without
    /// week numbers (which add their own column) and the parent sizes to the
    /// grid, with even margins either side.
    static let dayColumnWidth: CGFloat = 38
    static let weekColumnWidth: CGFloat = 22
    /// The circle behind a day's number, and the dots under it for calendars with events.
    static let dayCircle: CGFloat = 26
    static let eventDot: CGFloat = 4

    static func width(showWeekNumbers: Bool) -> CGFloat {
        dayColumnWidth * 7 + (showWeekNumbers ? weekColumnWidth : 0)
    }

    /// A day's full date as VoiceOver reads it ("Friday, 20 November 2026"), with a format kept per
    /// calendar, time zone and locale rather than made for every cell at every redraw.
    static func spokenDate(_ day: Date, calendar: Calendar) -> String {
        let locale: Locale = if let calLocale = calendar.locale, !calLocale.identifier.isEmpty {
            calLocale
        } else {
            .autoupdatingCurrent
        }
        let key = SpokenDateKey(calendar: calendar, timeZoneID: calendar.timeZone.identifier, localeID: locale.identifier)
        if let style = spokenDateStyles[key] { return day.formatted(style) }
        // A few calendars at most; a change of region or language starts afresh.
        if spokenDateStyles.count >= 8 { spokenDateStyles.removeAll() }
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.wide).day().month(.wide).year()
        spokenDateStyles[key] = style
        return day.formatted(style)
    }

    private struct SpokenDateKey: Hashable {
        let calendar: Calendar
        let timeZoneID: String
        let localeID: String
    }

    private static var spokenDateStyles: [SpokenDateKey: Date.FormatStyle] = [:]

    var body: some View {
        let weeks = days.count / 7
        // Weekend days come from the region (e.g. Fri/Sat in some locales).
        let weekendColumns = (0..<7).map { days.indices.contains($0) && calendar.isDateInWeekend(days[$0]) }
        let dayNumberFormat = Date.VerbatimFormatStyle(
            format: "\(day: .defaultDigits)",
            locale: .autoupdatingCurrent,
            timeZone: calendar.timeZone,
            calendar: calendar
        )

        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                if showWeekNumbers {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                }
                ForEach(Array(EventLayout.columnWeekdays(calendar: calendar).enumerated()), id: \.offset) { column, weekday in
                    Text(calendar.veryShortStandaloneWeekdaySymbols[weekday - 1])
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(dimWeekends && weekendColumns[column]
                                         ? HierarchicalShapeStyle.secondary : .primary)
                        .frame(width: Self.dayColumnWidth)
                        .padding(.vertical, 4)
                        .accessibilityLabel(calendar.standaloneWeekdaySymbols[weekday - 1])
                }
            }

            ForEach(0..<weeks, id: \.self) { week in
                GridRow {
                    if showWeekNumbers {
                        let number = EventLayout.weekNumber(
                            ofRow: days[(week * 7)..<(week * 7 + 7)],
                            regionCalendar: regionCalendar
                        ) ?? 0
                        Text(number, format: .number)
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: Self.weekColumnWidth, alignment: .leading)
                            .accessibilityLabel(Text("Week \(number)"))
                    }
                    ForEach(0..<7, id: \.self) { column in
                        let day = days[week * 7 + column]
                        let dayEvents = eventsByDay[day]
                        DayCell(
                            day: day,
                            calendar: calendar,
                            dayNumberFormat: dayNumberFormat,
                            isInMonth: calendar.isDate(day, equalTo: month, toGranularity: .month),
                            isToday: day == today,
                            isSelected: day == selectedDay,
                            isDimmedWeekend: dimWeekends && weekendColumns[column],
                            dotColors: dayEvents?.dotColors(in: calendar) ?? [],
                            eventCount: dayEvents?.count ?? 0,
                            selectionNamespace: selectionNamespace,
                            allowsHover: isInteractive,
                            onSelect: selectDay
                        )
                    }
                }
            }
        }
    }

    private func selectDay(_ day: Date, reduceMotion: Bool) {
        withAnimation(CalendarMotion.selectionAnimation(reduceMotion: reduceMotion)) {
            selectedDay = day
        }
    }
}

private struct DayCell: View, Equatable {
    @Environment(\.dismissMenu) private var dismissMenu
    @Environment(\.openDay) private var openDay
    @Environment(\.newEventOnDay) private var newEventOnDay
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let day: Date
    let calendar: Calendar
    let dayNumberFormat: Date.VerbatimFormatStyle
    let isInMonth: Bool
    let isToday: Bool
    let isSelected: Bool
    let isDimmedWeekend: Bool
    let dotColors: [CGColor]
    let eventCount: Int
    let selectionNamespace: Namespace.ID
    let allowsHover: Bool
    let onSelect: (Date, Bool) -> Void

    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    static func == (lhs: DayCell, rhs: DayCell) -> Bool {
        lhs.day == rhs.day
            && lhs.isInMonth == rhs.isInMonth
            && lhs.isToday == rhs.isToday
            && lhs.isSelected == rhs.isSelected
            && lhs.isDimmedWeekend == rhs.isDimmedWeekend
            && lhs.eventCount == rhs.eventCount
            && lhs.allowsHover == rhs.allowsHover
            && lhs.selectionNamespace == rhs.selectionNamespace
            && lhs.dotColors == rhs.dotColors
            && lhs.dayNumberFormat == rhs.dayNumberFormat
            && lhs.calendar == rhs.calendar
    }

    var body: some View {
        Button {
            onSelect(day, reduceMotion)
        } label: {
            VStack(spacing: 2) {
                // Only the number, in the locale's digits (as Calendar.app shows it):
                // Japanese .day() would add 日, which doesn't fit the circle.
                Text(day, format: dayNumberFormat)
                    // The system's callout style (12 pt on macOS), not a fixed size.
                    .font(.callout.weight(isToday ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(foreground)
                    .frame(width: MonthGrid.dayCircle, height: MonthGrid.dayCircle)
                    .background {
                        CalendarCellMark(
                            shape: Circle(),
                            isCurrent: isToday,
                            isSelected: isSelected,
                            isHovering: isHovering && allowsHover,
                            // With Reduce Motion the selection fades between days instead of sliding.
                            namespace: reduceMotion ? nil : selectionNamespace
                        )
                    }
                    .overlay {
                        if isFocused {
                            Circle()
                                .strokeBorder(Color.accentColor, lineWidth: 2)
                        }
                    }

                HStack(spacing: 2) {
                    ForEach(Array(dotColors.enumerated()), id: \.offset) { _, color in
                        // Days outside the month: the calendar color at the system's tertiary
                        // level, as their numbers are, so both follow Increase Contrast together.
                        Circle()
                            .fill(isInMonth ? AnyShapeStyle(Color(cgColor: color)) : AnyShapeStyle(Color(cgColor: color).tertiary))
                            .frame(width: MonthGrid.eventDot, height: MonthGrid.eventDot)
                    }
                }
                .frame(height: MonthGrid.eventDot)
            }
            .frame(width: MonthGrid.dayColumnWidth)
            .padding(.vertical, 2)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .onHover { isHovering = $0 }
        // Hover isn't tracked while the pickers cover the grid; don't come
        // back to a stale highlight.
        .onChange(of: allowsHover) { isHovering = false }
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            let optionHeld: Bool
            if let event = NSApplication.shared.currentEvent, event.type == .leftMouseUp {
                optionHeld = event.modifierFlags.contains(.option)
            } else {
                optionHeld = NSEvent.modifierFlags.contains(.option)
            }
            dismissMenu()
            if optionHeld {
                newEventOnDay(day)
            } else {
                openDay(day)
            }
        })
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(eventCount == 0 ? Text(verbatim: "") : Text("\(eventCount) events"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var accessibilityLabel: Text {
        let date = MonthGrid.spokenDate(day, calendar: calendar)
        return isToday ? Text("Today, \(date)") : Text(verbatim: date)
    }

    private var foreground: AnyShapeStyle {
        CalendarCellMark<Circle>.foreground(isCurrent: isToday, isOutside: !isInMonth, isDimmedWeekend: isDimmedWeekend)
    }
}

/// The mark behind a day, month or year: the system's selected-content color for today (or this
/// month or year), a plain mark for the selection, as Calendar.app draws them, and a lighter one on
/// hover. With a namespace, the selection mark slides from cell to cell as the selection moves.
struct CalendarCellMark<S: Shape>: View {
    /// The text color on a mark: the system's color for text on the selected-content color for
    /// the current day, month or year (never a fixed white); the tertiary level outside the month
    /// or decade; the secondary level for dimmed weekends.
    static func foreground(isCurrent: Bool, isOutside: Bool, isDimmedWeekend: Bool = false) -> AnyShapeStyle {
        if isCurrent { return AnyShapeStyle(Color(nsColor: .alternateSelectedControlTextColor)) }
        if isOutside { return AnyShapeStyle(.tertiary) }
        if isDimmedWeekend { return AnyShapeStyle(.secondary) }
        return AnyShapeStyle(.primary)
    }

    let shape: S
    let isCurrent: Bool
    let isSelected: Bool
    let isHovering: Bool
    let namespace: Namespace.ID?

    var body: some View {
        if isCurrent {
            // The system's pair for alternateSelectedControlTextColor, so the text on it stays
            // legible with every accent color.
            shape.fill(Color(nsColor: .selectedContentBackgroundColor))
        } else if isSelected {
            // The system's fill levels, not fixed opacities: they strengthen with Increase
            // Contrast and follow the glass (Reduce Transparency, Liquid Glass).
            if let namespace {
                shape.fill(.fill).matchedGeometryEffect(id: "selection", in: namespace)
            } else {
                shape.fill(.fill)
            }
        } else if isHovering {
            shape.fill(.fill.secondary)
        }
    }
}
