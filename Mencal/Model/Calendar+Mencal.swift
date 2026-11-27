import Foundation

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
