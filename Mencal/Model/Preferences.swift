import Foundation

/// UserDefaults keys, as "<area>.<name>", grouped by area.
nonisolated enum PrefKey {
    // MARK: - Menu bar

    /// How the weekday shows in the menu bar (`WeekdayStyle`).
    static let weekdayStyle = "menuBar.weekdayStyle"
    /// Whether the menu bar shows the day of the month.
    static let showDay = "menuBar.showDay"
    /// How the month shows in the menu bar (`MonthStyle`).
    static let monthStyle = "menuBar.monthStyle"
    /// Whether the menu bar shows the year.
    static let showYear = "menuBar.showYear"
    /// Whether the menu bar uses `customFormat` instead of the parts above.
    static let useCustomFormat = "menuBar.useCustomFormat"
    /// A Unicode date pattern, e.g. "EEE d MMM".
    static let customFormat = "menuBar.customFormat"

    // MARK: - Calendar

    /// Whether the grid shows week numbers.
    static let showWeekNumbers = "calendar.showWeekNumbers"
    /// 0 follows the region; 1–7 is Sunday–Saturday.
    static let firstWeekday = "calendar.firstWeekday"
    /// Whether weekend days are drawn dimmer.
    static let dimWeekends = "calendar.dimWeekends"
    /// Whether all-day and multi-day events are listed.
    static let showAllDayEvents = "calendar.showAllDayEvents"
    /// Whether keyboard navigation captures arrow keys inside the calendar panel.
    static let calendarKeyboardNavigation = "calendar.keyboardNavigation"
    /// Whether the inline "Upcoming" week section inside the menu is expanded.
    static let upcomingExpanded = "calendar.upcomingExpanded"
    /// Hidden calendars, one record each: identifier, salted name hashes, and when last seen
    /// (`HiddenCalendars`).
    static let hiddenCalendars = "calendar.hiddenCalendars"
    /// Per-user random salt for hashing hidden calendar names (`HiddenCalendars`).
    static let hiddenCalendarsSalt = "calendar.hiddenCalendarsSalt"
    /// Legacy 1.1.2 hidden calendars by identifier; read and removed on migration.
    static let hiddenCalendarIDs = "calendar.hiddenCalendarIDs"
    /// Legacy 1.1.2 hidden calendars by account and title; read and removed on migration.
    static let hiddenCalendarNames = "calendar.hiddenCalendarNames"

    // MARK: - General

    /// The chosen calendar app's bundle ID; empty follows the Mac's default.
    static let calendarApp = "general.calendarApp"
    /// Turns off the menu's 16 pt glass corner on macOS 27 (falls back to AppKit's 12 pt).
    static let disableGlassCorner = "menu.disableGlassCorner"
    /// Turns off the menu's gray row highlight on macOS 27 (falls back to AppKit's accent highlight).
    static let disableGrayHighlight = "menu.disableGrayHighlight"
    /// Turns off status-bar corner-flip alignment on macOS 27 (falls back to AppKit's screen-edge clamp).
    static let disableCornerAlignment = "menu.disableCornerAlignment"
}

/// Each setting's default, declared once: registered at launch and used by every `@AppStorage`
/// that reads it.
nonisolated enum PrefDefault {
    static let weekdayStyle = WeekdayStyle.short
    static let showDay = true
    static let monthStyle = MonthStyle.short
    static let showYear = false
    static let useCustomFormat = false
    static let customFormat = "EEE d MMM"

    static let showWeekNumbers = false
    static let firstWeekday = 0
    static let dimWeekends = true
    static let showAllDayEvents = true
    static let calendarKeyboardNavigation = false
    static let upcomingExpanded = true

    static let calendarApp = ""
    static let disableGlassCorner = false
    static let disableGrayHighlight = false
    static let disableCornerAlignment = false

    /// For `UserDefaults.register(defaults:)`.
    static var registration: [String: Any] {
        [
            PrefKey.displayMode: displayMode.rawValue,
            PrefKey.weekdayStyle: weekdayStyle.rawValue, PrefKey.showDay: showDay,
            PrefKey.monthStyle: monthStyle.rawValue, PrefKey.showYear: showYear,
            PrefKey.useCustomFormat: useCustomFormat, PrefKey.customFormat: customFormat,
            PrefKey.showWeekNumbers: showWeekNumbers, PrefKey.firstWeekday: firstWeekday,
            PrefKey.dimWeekends: dimWeekends, PrefKey.showAllDayEvents: showAllDayEvents,
            PrefKey.agendaRange: agendaRange.rawValue,
            PrefKey.calendarKeyboardNavigation: calendarKeyboardNavigation,
            PrefKey.upcomingExpanded: upcomingExpanded,
            PrefKey.calendarApp: calendarApp,
            PrefKey.disableGlassCorner: disableGlassCorner,
            PrefKey.disableGrayHighlight: disableGrayHighlight,
            PrefKey.disableCornerAlignment: disableCornerAlignment,
        ]
    }
}
